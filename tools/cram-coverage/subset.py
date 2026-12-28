#!/usr/bin/env python3
"""Derive native line and site coverage for a subset of the accepted tests."""

import argparse
import re
from pathlib import Path

import numpy as np

if not __debug__:
    raise SystemExit("Coverage validation requires Python assertions")

p = argparse.ArgumentParser(description=__doc__)
p.add_argument(
    "data", type=Path, help="directory containing test-sites.npz and lines.tsv"
)
p.add_argument("output", type=Path, help="new output TSV")
p.add_argument(
    "--test", default=".", help="regular expression matched against test paths"
)
p.add_argument("--shard", action="append", help="one or more exact job names")
a = p.parse_args()
rows = [r.split("\t") for r in (a.data / "lines.tsv").read_text().splitlines()]
with np.load(a.data / "test-sites.npz", allow_pickle=False) as data:
    selected = [
        i
        for i, (test, job) in enumerate(
            zip(data["tests"], data["shards"], strict=True)
        )
        if re.search(a.test, test) and (not a.shard or job in a.shard)
    ]
    if not selected:
        p.error("No included tests match")
    matrix = data["packed"]
    bits = np.bitwise_or.reduce(matrix[selected], axis=0)
    ids = data["site_to_line"]
    hits = np.unpackbits(bits, bitorder="little", count=len(ids))
    total = np.bincount(ids, minlength=len(rows) + 1)[: len(rows)]
    reached = np.bincount(ids[hits.astype(bool)], minlength=len(rows) + 1)[
        : len(rows)
    ]
    assert len(total) == len(rows) and all(
        int(r[2]) == n for r, n in zip(rows, total, strict=True)
    )
    if len(selected) == len(matrix):
        assert all(int(r[3]) == n for r, n in zip(rows, reached, strict=True))
with a.output.open("x") as f:
    for (name, line, sites, _), n in zip(rows, reached, strict=True):
        print(name, line, sites, n, sep="\t", file=f)
print(
    f"{len(selected):,} tests, {np.count_nonzero(reached):,}/{len(rows):,} lines, {reached.sum():,}/{total.sum():,} sites"
)
