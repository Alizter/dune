#!/usr/bin/env python3
"""Measure Dune's native CLI in paired, isolated Cram runs."""

import argparse
import os
import subprocess
import sys
from pathlib import Path

from collect import validate_output
from inventory import inventory
from merge import merge

KIT = Path(__file__).resolve().parent
SOURCE = KIT.parents[1]


def selected_tests(paths):
    names = []
    for path in paths:
        script = (SOURCE / path).resolve(strict=True)
        if script.name == "run.t" and script.parent.suffix == ".t":
            script = script.parent
        if not script.is_relative_to(SOURCE) or script.suffix != ".t":
            raise ValueError(
                f"expected a repository-relative Cram test: {path}"
            )
        if not (script / "run.t" if script.is_dir() else script).is_file():
            raise ValueError(f"missing Cram script: {path}")
        names.append(str(script.relative_to(SOURCE)))
    return sorted(set(names))


def collect(runner, build, out, tests, jobs):
    # Keep both transcripts on a test failure. A collector failure is fatal.
    for arm in ("plain", "measured"):
        dest = out / arm
        print(f"Running {arm} tests in {dest}", flush=True)
        cmd = [
            sys.executable,
            KIT / "collect.py",
            SOURCE,
            runner,
            build / (arm + ".exe"),
            dest,
            "--jobs",
            str(jobs),
        ]
        if arm == "measured":
            cmd.append("--measured")
        for name in tests:
            cmd.extend(["--test", name])
        proc = subprocess.run(cmd, check=False)
        status = dest / "suite.status"
        if not status.exists() or proc.returncode != int(status.read_text()):
            raise RuntimeError(f"{arm} collection failed, see {dest}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "output", type=Path, help="new directory outside the checkout"
    )
    parser.add_argument(
        "--runner", type=Path, required=True, help="ordinary Dune executable"
    )
    parser.add_argument("-j", "--jobs", type=int, default=7)
    scope = parser.add_mutually_exclusive_group(required=True)
    scope.add_argument(
        "--test", action="append", help="Cram path from repo root, repeatable"
    )
    scope.add_argument(
        "--all", action="store_true", help="locally enabled Cram tests"
    )
    scope.add_argument(
        "--reference", type=Path, help="run all and check a CI inventory TSV"
    )
    args = parser.parse_args()
    out = args.output.resolve()
    runner = args.runner.resolve()
    if args.jobs < 1 or not runner.is_file() or not os.access(runner, os.X_OK):
        parser.error("expected a positive job count and an executable runner")
    if args.reference and not args.reference.is_file():
        parser.error("missing reference TSV")
    try:
        tests = selected_tests(args.test or [])
        validate_output(SOURCE, out)
        out.mkdir(mode=0o700, parents=True)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    build = out / "subjects"
    os.environ["JOBS"] = str(args.jobs)
    os.environ["PYTHONDONTWRITEBYTECODE"] = "1"
    subprocess.run([KIT / "build.sh", SOURCE, runner, build], check=True)
    collect(runner, build, out, tests, args.jobs)

    plain, measured = out / "plain", out / "measured"
    reference = args.reference
    if reference:
        note = "Compared with the supplied reference inventory."
    else:
        reference = out / "reference.tsv"
        if tests:
            rows = [("selected", t) for t in tests]
            note = "Selected Cram tests only."
        else:
            rows = inventory(
                SOURCE, [("local", plain / "work/_build/trace.csexp")]
            )
            note = "Local selection from the control run. CI inventory not checked."
        reference.write_text("".join(f"{job}\t{test}\n" for job, test in rows))

    data = out / "data"
    rc = merge(
        SOURCE, build / "measured.exe", data, reference, [(plain, measured)]
    )
    if rc:
        note = "Partial run. Inspect the test audit. " + note
    report = out / "coverage.html"
    subprocess.run(
        [
            sys.executable,
            KIT / "report.py",
            SOURCE,
            data / "lines.tsv",
            report,
            "--tests",
            data / "index.json",
            "--audit",
            data / "tests.tsv",
            "--note",
            note,
        ],
        check=True,
    )
    print(report)
    return rc


if __name__ == "__main__":
    sys.exit(main())
