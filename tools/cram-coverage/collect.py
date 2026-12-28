#!/usr/bin/env python3
"""Run the ordinary outer Dune with one disposable tree per arm."""

import argparse
import ctypes as c
import re
import secrets
import struct
import subprocess as sp
import time
import zlib
from contextlib import contextmanager
from pathlib import Path

if not __debug__:
    raise SystemExit("Coverage validation requires Python assertions")

libc = c.CDLL(None, use_errno=True)
libc.shmat.restype = c.c_void_p


def attach(id):
    p = libc.shmat(id, None, 0)
    if p == -1 or p == c.c_void_p(-1).value:
        raise OSError(c.get_errno(), "shmat")
    return p


def symbols(exe):
    sym = {
        row[2]: int(row[0], 16)
        for ln in sp.check_output(["nm", exe], text=True).splitlines()
        if len(row := ln.split()) == 3
        and row[2] in ("dc_start", "dc_first", "dc_last", "dc_stop")
    }
    assert (
        sym["dc_first"] - sym["dc_start"] == 4096
        and sym["dc_last"] > sym["dc_first"]
    )
    assert sym["dc_stop"] % 4096 == sym["dc_start"] % 4096 == 0
    return sym


# Layout shared with attach.c. The first page precedes the hit bytes.
SLOTS = 8192
HEADER = struct.Struct("<QQ")
SLOT = struct.Struct("<Q32siI")


@contextmanager
def directory():
    # IPC_PRIVATE, IPC_CREAT and permissions for the current user only.
    size = HEADER.size + SLOTS * SLOT.size
    segment = libc.shmget(0, size, 0o1600)
    if segment < 0:
        raise OSError(c.get_errno(), "shmget")
    try:
        p = attach(segment)
        try:
            yield segment, p
        finally:
            # Clean up even when conversion or writing the data failed.
            for _, _, child, _ in slots(p):
                if child > 0:
                    libc.shmctl(child - 1, 0, None)
            libc.shmdt(c.c_void_p(p))
    finally:
        libc.shmctl(segment, 0, None)


def slots(p):
    data = c.string_at(p + HEADER.size, SLOTS * SLOT.size)
    return SLOT.iter_unpack(data)


def save_hits(out, p, count):
    maps = out / "hits"
    maps.mkdir()
    errors = c.c_uint64.from_address(p + 8).value
    starts = {}
    for prefix, raw_key, child, n in slots(p):
        if not prefix:
            continue
        if child <= 0 or not n:
            errors += 1
            continue
        key = raw_key.decode("ascii")
        if not re.fullmatch(r"[0-9a-f]{32}|-{32}", key) or key in starts:
            raise ValueError("invalid or duplicate sandbox key")
        addr = attach(child - 1)
        try:
            data = c.string_at(addr + 4096, count)
        finally:
            libc.shmdt(c.c_void_p(addr))
        assert max(data) <= 1
        (maps / (key + ".z")).write_bytes(zlib.compress(data, 1))
        starts[key] = n
    (out / "starts.tsv").write_text(
        "".join(f"{k}\t{n}\n" for k, n in starts.items())
    )
    (out / "errors").write_text(str(errors))
    print("maps", len(starts), "starts", sum(starts.values()), "errors", errors)
    if errors:
        raise RuntimeError("coverage collection failed")


@contextmanager
def bind(exe, out):
    forced = Path("/proc/sys/kernel/shm_rmid_forced")
    if forced.exists() and forced.read_text().strip() == "1":
        raise RuntimeError("coverage needs persistent System V shared memory")
    sym = symbols(exe)
    raw = exe.read_bytes()
    marker = b"DCMAP:XXXXXXXXXX:XXXXXXXXXXXXXXXX"
    assert raw.count(marker) == 1
    with directory() as (segment, p):
        cookie = secrets.randbits(64)
        c.c_uint64.from_address(p).value = cookie
        target = out / "subject.exe"
        target.write_bytes(
            raw.replace(marker, f"DCMAP:{segment:010d}:{cookie:016x}".encode())
        )
        target.chmod(0o755)
        yield target
        save_hits(out, p, sym["dc_last"] - sym["dc_first"])


def validate_output(src, out):
    if out.is_relative_to(src):
        raise ValueError("coverage output must be outside the source tree")
    if not re.fullmatch(r"[/A-Za-z0-9_.+-]+", str(out)):
        raise ValueError(
            "use a simple output path without spaces or Dune syntax"
        )


def run(args, subject):
    root = args.out / "work"
    sp.run(
        [
            "rsync",
            "-a",
            "--exclude=/_build",
            "--exclude=/_boot",
            "--exclude=/.git",
            "--exclude=/.jj",
            "--exclude=__pycache__",
            "--exclude=/_opam",
            "--exclude=/boot/pps.ml",
            str(args.src) + "/",
            root,
        ],
        check=True,
    )
    # Install only the subject as 'dune'. Helpers, plugin and runner use plain libraries.
    (
        root / "bin/dune"
    ).write_text(f'''(rule (target main.exe) (action (copy "{subject}" %{{target}})))
(install (section bin) (package dune) (files (main.exe as dune)))
(deprecated_library_name (old_public_name dune.configurator) (new_public_name dune-configurator))
''')
    with (root / "dune-file").open("a") as f:
        f.write("\n(cram (applies_to :whole_subtree) (alias coverage-cram))\n")

    def cmd(name, targets, command="build"):
        start = time.monotonic()
        with (args.out / (name + ".log")).open("wb") as log:
            proc = sp.run(
                [
                    args.runner,
                    command,
                    "--cache=disabled",
                    "-j",
                    str(args.jobs),
                    *targets,
                ],
                check=False,
                cwd=root,
                stdout=log,
                stderr=sp.STDOUT,
            )
        (args.out / (name + ".status")).write_text(str(proc.returncode))
        print(
            name,
            proc.returncode,
            round(time.monotonic() - start, 1),
            flush=True,
        )
        return proc.returncode

    if cmd("prepare", ["dune.install"]):
        raise RuntimeError("preparation failed")
    installed = root / "_build/install/default/bin/dune"
    if installed.read_bytes() != subject.read_bytes():
        raise RuntimeError("wrong executable")
    if args.test:
        return cmd("suite", args.test, "runtest")
    return cmd("suite", args.targets or ["@coverage-cram"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for p in ["src", "runner", "exe", "out"]:
        parser.add_argument(p, type=lambda x: Path(x).resolve())
    parser.add_argument("--jobs", type=int, default=8)
    parser.add_argument("--measured", action="store_true")
    parser.add_argument("--test", action="append", help="one Cram path to run")
    parser.add_argument("targets", nargs="*")
    a = parser.parse_args()
    if a.test and a.targets:
        parser.error("choose --test or build targets")
    validate_output(a.src, a.out)
    a.out.mkdir(parents=True, exist_ok=False)
    if a.measured:
        with bind(a.exe, a.out) as subject:
            code = run(a, subject)
    else:
        code = run(a, a.exe)
    raise SystemExit(code)
