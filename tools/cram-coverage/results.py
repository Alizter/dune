"""Read the subset of OCaml Marshal written by Dune CRAM-RESULTv3 (No_sharing).
Keep the exit codes, script commands and actual sanitized bytes. Drop only
the per-action build_path_prefix_map field, which contains fresh temp names.
"""

import hashlib
import io
import re
import struct

DIGEST = re.compile(rb"/\.sandbox/([0-9a-f]{32})/")


def decode(path):
    f = io.BytesIO(path.read_bytes())
    if f.read(19) != b"DUNE-CRAM-RESULTv3:":
        raise ValueError(f"{path}: expected DUNE-CRAM-RESULTv3")
    magic, size, sharing, _, _ = struct.unpack(">5I", f.read(20))
    assert (
        magic == 0x8495A6BE
        and sharing == 0
        and size == len(f.getbuffer()) - f.tell()
    )

    def integer(n):
        return int.from_bytes(f.read(n), "big")

    def value():
        h = integer(1)
        if h >= 128:
            return (h & 15, [value() for _ in range((h >> 4) & 7)])
        if h >= 64:
            return h - 64
        if h >= 32:
            return f.read(h - 32)
        if h < 4:
            return int.from_bytes(f.read(1 << h), "big", signed=True)
        if h in (9, 10, 21):
            return f.read(integer({9: 1, 10: 4, 21: 8}[h]))
        raise ValueError((h, path))

    def items(lst):
        while lst != 0:
            tag, (element, lst) = lst
            assert tag == 0
            yield element

    result = []
    keys = []
    for tag, (cmd, meta, out) in items(value()):
        assert tag == 0
        if isinstance(meta, int):
            status = ["unreachable", "not run"][meta]
        elif meta[0] == 0:
            status, bppm = meta[1][0][1]
            match = DIGEST.search(bppm)
            if match:
                keys.append(match[1].decode())
        else:
            status = "timeout"
        result.append(
            (tuple(items(cmd)), status, None if out == 0 else out[1][0])
        )
    assert f.read() == b""
    return keys, result


def census(arm):
    root = arm / "work"
    build = root / "_build/default"
    staging = root / "_build/.promotion-staging"
    log = (arm / "suite.log").read_text(errors="replace")
    errors = set(re.findall(r'^File "([^"]+\.t)", line', log, re.MULTILINE))
    # Dune may produce the transcript and then fail while removing the sandbox.
    # In this case the alias diff never runs, so a missing correction proves nothing.
    failed_results = set(
        re.findall(r"^ +_build/default/(.+/cram\.out)$", log, re.MULTILINE)
    )
    rows = {}
    for sh in build.rglob(".cram.*.t/cram.sh"):
        case = sh.parent.relative_to(build)
        name = case.with_name(case.name.removeprefix(".cram."))
        script = name / "run.t" if (root / name).is_dir() else name
        assert (root / script).is_file(), script
        output = sh.with_name("cram.out")
        info = {"status": "incomplete", "key": None}
        if output.exists():
            keys, values = decode(output)
            info["key"] = keys[0] if keys else None
            info["commands"] = len(values)
            info["output"] = hashlib.sha256(repr(values).encode()).hexdigest()
            corrected = (staging / script).is_file() or (
                build / (str(script) + ".corrected")
            ).is_file()
            info["status"] = (
                "diff"
                if corrected or str(script) in errors or str(name) in errors
                else "pass"
            )
            if str(case / "cram.out") in failed_results:
                info["status"] = "action error"
        rows[str(name)] = info
    return rows
