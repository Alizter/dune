"""Read only test identities from the local Dune trace. Never export its environment."""

import collections
import mmap
import re
from pathlib import Path


def events(path):
    with (
        path.open("rb") as f,
        mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data,
    ):
        pos = 0

        def read(keep):
            nonlocal pos
            if data[pos] == 40:
                pos += 1
                seq = [] if keep else None
                while data[pos] != 41:
                    val = read(keep)
                    if keep:
                        seq.append(val)
                pos += 1
                return seq
            colon = data.find(b":", pos, pos + 15)
            if colon < pos:
                raise ValueError(("unexpected Csexp token", pos))
            start = colon + 1
            pos = start + int(data[pos:colon])
            if keep:
                return data[start:pos]

        while pos < len(data):
            keep = data[pos : pos + 17].startswith(
                (b"(4:cram4:cram", b"(7:process5:start")
            )
            ev = read(keep)
            if ev:
                fields = {
                    e[0]: e[1]
                    for e in ev[3:]
                    if isinstance(e, list)
                    and len(e) == 2
                    and isinstance(e[0], bytes)
                }
                if b"digest" not in fields:
                    yield ev[0], fields


def trace(arm):
    starts, ends = {}, collections.Counter()
    for kind, a in events(arm / "work/_build/trace.csexp"):
        if kind == b"cram":
            test = a[b"test"].decode().removeprefix("_build/default/")
            if test.endswith(".t/run.t"):
                test = test[:-6]
            ends[test] += 1
        elif a.get(b"categories") == [b"cram"]:
            key = re.search(rb"/\.sandbox/([a-f0-9]{32})/", a.get(b"dir", b""))
            if not key:
                continue
            name = a[b"name"].decode()
            if not name.endswith(".t"):
                name += "/run.t"
            digest = key[1].decode()
            if digest in starts:
                raise ValueError("duplicate cram process " + digest)
            starts[digest] = name
    return starts, ends


if __name__ == "__main__":
    import sys

    from results import census

    for name in sys.argv[1:]:
        root = Path(name)
        paths = census(root)
        start, end = trace(root)
        done = {k for k, r in paths.items() if r["status"] != "incomplete"}
        print(
            name,
            "selected",
            len(paths),
            "started",
            len(start),
            "done",
            len(done),
            "trace complete",
            sum(end.values()),
        )
        print("unstarted", len(set(paths) - set(start.values())))
        print(
            "unknown",
            len(set(start.values()) - set(paths)),
            list(set(start.values()) - set(paths))[:4],
        )
        print(
            "mismatched output",
            len(set(end) ^ done),
            "duplicates",
            sum(end.values()) - len(end),
        )
        print(
            "disagree on sandbox",
            sum(start.get(r["key"]) != k for k, r in paths.items() if r["key"]),
        )
