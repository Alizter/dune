"""Compare the manifest to the unmodified executable's GNU decoded line table."""

import re
import subprocess as sp
import sys
from collections import Counter
from pathlib import Path

from sites import mapped, sites


def dwarf(exe):
    p = sp.Popen(
        ["readelf", "-W", "--debug-dump=decodedline", exe],
        stdout=sp.PIPE,
        text=True,
        errors="replace",
    )
    path = None
    counts = Counter()
    prior = None
    for ln in p.stdout:
        h = re.fullmatch(r"(?:CU: )?([^\s]+):(?:\[\+\+\])?\n", ln)
        if h:
            path = h[1].removeprefix("./")
        else:
            line = ln.split()
            if len(line) < 3 or not line[2].startswith("0x"):
                continue
            address = int(line[2], 16)
            if prior and address > prior[0]:
                counts[prior[1:]] += 1
            prior = None
            if (
                path
                and path.startswith(("src/", "bin/", "otherlibs/"))
                and path.endswith((".ml", ".mll"))
                and line[1].isdigit()
                and line[0] == path.split("/")[-1]
            ):
                prior = (address, path, int(line[1]))
    assert p.wait() == 0
    return counts


if __name__ == "__main__":
    src, plain, measured = map(Path, sys.argv[1:])
    pts, unmapped = mapped(src, sites(measured))
    probes = Counter(a[:2] for a in pts if a)
    print("Probed", sum(probes.values()), len(probes))
    ok = bool(probes)
    for exe in [plain, measured]:
        d = dwarf(exe)
        d = Counter({k: n for k, n in d.items() if (src / k[0]).is_file()})
        print(exe, sum(d.values()), len(d))
        for tag, x, y in [("DWARF only", d, probes), ("Probe only", probes, d)]:
            print(
                tag,
                "lines",
                len(x.keys() - y.keys()),
                "site excess",
                sum((x - y).values()),
                "examples",
                list(x.keys() - y.keys())[:5],
            )
        print(
            "Examples of differences",
            (d - probes).most_common(4),
            (probes - d).most_common(4),
        )
        ok = ok and d == probes
    if not ok:
        raise SystemExit("Line table mismatch")
