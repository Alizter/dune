"""Bind the two executables to the original checked-in .ml and .mll contents."""

import hashlib
import json
import sys
from pathlib import Path

from sites import mapped, sites


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(src, build):
    measured = build / "measured.exe"
    pts, _ = mapped(src, sites(measured))
    files = {
        path: digest(src / path) for path in sorted({x[0] for x in pts if x})
    }
    for tree in (build / "plain", build / "measured"):
        for path, expected in files.items():
            if digest(tree / path) != expected:
                raise ValueError("different source for " + path)
    for path in (build / "plain.exe", measured):
        files[path.name] = digest(path)
    (build / "sources.json").write_text(json.dumps(files, indent=2) + "\n")


def verify_source(src, exe, plain_sha):
    files = json.loads((exe.parent / "sources.json").read_text())
    if files.pop("plain.exe") != plain_sha or files.pop(
        "measured.exe"
    ) != digest(exe):
        raise ValueError("binary mismatch")
    for path, expected in files.items():
        if digest(src / path) != expected:
            raise ValueError("stale source " + path)
    return set(files)


if __name__ == "__main__":
    manifest(Path(sys.argv[1]), Path(sys.argv[2]))
