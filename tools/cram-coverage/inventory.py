#!/usr/bin/env python3
"""Derive an independent test inventory from ordinary successful CI job traces."""

import argparse
from pathlib import Path

from cram_trace import events


def inventory(source, traces):
    rows = {}
    jobs = set()
    for job, filename in traces:
        if not job or job in jobs or any(c.isspace() for c in job):
            raise ValueError("invalid or duplicate job " + job)
        jobs.add(job)
        for kind, event in events(Path(filename)):
            if kind != b"cram":
                continue
            test = event[b"test"].decode().removeprefix("_build/default/")
            if test.endswith(".t/run.t"):
                test = test[:-6]
            path = source / test
            script = path / "run.t" if path.is_dir() else path
            if (
                not test.endswith(".t")
                or Path(test).is_absolute()
                or not script.resolve().is_relative_to(source.resolve())
                or not script.is_file()
            ):
                raise ValueError("unknown test " + test)
            if test in rows:
                raise ValueError(
                    f"repeated case {test} in {job} and {rows[test]}"
                )
            rows[test] = job
    if set(rows.values()) != jobs:
        raise ValueError("job had no top-level cram completions")
    return sorted((job, name) for name, job in rows.items())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument(
        "--job",
        nargs=2,
        metavar=("NAME", "TRACE"),
        action="append",
        required=True,
    )
    args = parser.parse_args()
    records = inventory(args.source, args.job)
    with args.output.open("x") as out:
        for job, test in records:
            print(job, test, sep="\t", file=out)
    print(
        len(records),
        "cases in",
        len(args.job),
        "jobs. Verify revision, successful job exits and expected shard list separately.",
    )
