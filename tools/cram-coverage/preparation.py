#!/usr/bin/env python3
"""Check that *all* starts outside test sandboxes can be traced to building man pages."""

import re
import sys
from collections import Counter
from pathlib import Path

from cram_trace import events, trace


def check(arm):
    with (arm / "starts.tsv").open() as f:
        collected = {k: int(n) for k, n in (l.split() for l in f)}
    test, _ = trace(arm)
    unassigned = {k: n for k, n in collected.items() if k not in test}
    docs = Counter()
    for kind, ev in events(arm / "work/_build/trace.csexp.old"):
        if kind != b"process" or not ev.get(b"prog", b"").endswith(b"main.exe"):
            continue
        m = re.search(
            rb"/\.sandbox/([0-9a-f]{32})/default/doc$", ev.get(b"dir", b"")
        )
        if m:
            docs[m[1].decode()] += 1
    if docs != unassigned:
        raise ValueError(f"{arm.name}: unexpected unassigned launches")
    print(
        arm.name,
        sum(collected.values()),
        sum(docs.values()),
        sum(unassigned.values()),
        0,
        sep="\t",
    )


if __name__ == "__main__":
    print("arm\tstarts\tprep_doc\tunassigned\tunexplained")
    for path in sys.argv[1:]:
        check(Path(path))
