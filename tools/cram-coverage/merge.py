#!/usr/bin/env python3
"""Compare fresh control / measured pairs. Union only identical successful results."""

import argparse
import base64
import collections
import hashlib
import json
import re
import sys
import zlib
from pathlib import Path

import numpy as np

import preparation
from cram_trace import trace
from results import census
from sites import mapped, sites, summarize, write_tsv
from source_manifest import verify_source


def read_tsv(p):
    return dict(line.split("\t", 1) for line in p.read_text().splitlines())


def verify(arm, rows):
    starts, ends = trace(arm)
    selected = set(rows)
    complete = {k for k, r in rows.items() if r["status"] != "incomplete"}
    assert len(starts) == len(set(starts.values())), "duplicate process"
    assert set(starts.values()) <= selected, "unknown process"
    assert set(ends) == complete and all(n == 1 for n in ends.values()), (
        "trace vs output disagreement"
    )
    assert complete <= set(starts.values()), "missing start"
    keys = {name: key for key, name in starts.items()}
    for name, r in rows.items():
        if r["key"] and keys.get(name) != r["key"]:
            raise ValueError("wrong sandbox " + name)
        r["key"] = keys.get(name)
        if name not in keys:
            r["status"] = "not started"
    return {"starts": len(starts), "complete": len(complete)}


def subject(arm, measured):
    elf = (arm / "work/_build/install/default/bin/dune").read_bytes()
    if measured:
        elf, n = re.subn(
            rb"DCMAP:[0-9]{10}:[a-f0-9]{16}",
            b"DCMAP:XXXXXXXXXX:XXXXXXXXXXXXXXXX",
            elf,
        )
        if n != 1:
            raise ValueError("wrong measured executable")
    return hashlib.sha256(elf).hexdigest()


def reviewed_exclusions(path, source, verdicts):
    approved = set()
    if path:
        for line in path.read_text().splitlines():
            name, sha, reason, note = line.split("\t", 3)
            if not note or reason not in (
                "no attributed start",
                "outside reference",
            ):
                raise ValueError("invalid review " + name)
            if name not in verdicts:
                continue
            state = verdicts[name]
            if state[:3] != ["pass", "pass", "yes"] or state[-1] != reason:
                continue
            script = source / name
            if script.is_dir():
                script = script / "run.t"
            if hashlib.sha256(script.read_bytes()).hexdigest() != sha:
                raise ValueError("stale exclusion " + name)
            approved.add(name)
    return approved


def merge(source, exe, output, reference, pairs, reviewed=None):
    output.mkdir(parents=True)
    points, excluded = mapped(source, sites(exe))
    (output / "unmapped.tsv").write_text(
        "".join(f"{k}\t{v}\n" for k, v in sorted(excluded.items()))
    )
    expected = {
        p: j
        for j, p in (l.split("\t") for l in reference.read_text().splitlines())
    }
    if len(expected) != len(reference.read_text().splitlines()):
        raise ValueError("duplicate case in reference")
    verdicts, segments = {}, {}
    evidence = {}
    measured_sha = hashlib.sha256(exe.read_bytes()).hexdigest()
    plain_sha = subject(pairs[0][0], False)
    if verify_source(source, exe, plain_sha) != {x[0] for x in points if x}:
        raise ValueError("mapped file list changed")
    for number, (a, b) in enumerate(pairs, 1):
        if (
            not (a / "suite.status").exists()
            or not (b / "suite.status").exists()
        ):
            raise ValueError("unfinished test run")
        if subject(a, False) != plain_sha or subject(b, True) != measured_sha:
            raise ValueError("different binary in pair")
        before, after = census(a), census(b)
        v1, v2 = verify(a, before), verify(b, after)
        starts = read_tsv(b / "starts.tsv")
        if int((b / "errors").read_text()) or "DUNE-COVERAGE:" in (
            b / "suite.log"
        ).read_text(errors="replace"):
            raise RuntimeError("attachment failure")
        keys = collections.Counter(row["key"] for row in after.values())
        preparation.check(b)
        evidence[f"{number}-{b.name}"] = {
            "control_trace": v1,
            "measured_trace": v2,
            "control_exit": int((a / "suite.status").read_text()),
            "measured_exit": int((b / "suite.status").read_text()),
            "unassigned_groups": sum(k not in keys for k in starts),
            "unassigned_starts": sum(
                int(v) for k, v in starts.items() if k not in keys
            ),
            "all_starts": sum(map(int, starts.values())),
            "control_cases": len(before),
            "measured_cases": len(after),
        }
        for name in sorted(before.keys() | after.keys()):
            if name in verdicts:
                raise RuntimeError("overlapping shards " + name)
            u, v = before.get(name, {}), after.get(name, {})
            us, vs = u.get("status", "absent"), v.get("status", "absent")
            rel = (
                Path(name) / "run.t" if (source / name).is_dir() else Path(name)
            )
            for arm, r in [(a, u), (b, v)]:
                if (
                    r
                    and (arm / "work" / rel).read_bytes()
                    != (source / rel).read_bytes()
                ):
                    raise ValueError("test source changed " + name)
            key = v.get("key")
            n = int(starts.get(key, 0))
            same = bool(u.get("output")) and u["output"] == v.get("output")
            if name not in expected:
                outcome = "outside reference"
            elif us != "pass" or vs != "pass":
                outcome = "excluded"
            elif not same:
                outcome = "changed output"
            elif not key or not n:
                outcome = "no attributed start"
            elif keys[key] != 1:
                outcome = "ambiguous key"
            else:
                outcome = "included"
                segments[name] = b / "hits" / (key + ".z")
            verdicts[name] = [
                us,
                vs,
                "yes"
                if same
                else ("no" if u.get("output") and v.get("output") else "-"),
                n,
                outcome,
            ]
    all_names = sorted(set(verdicts) | set(expected))
    with (output / "tests.tsv").open("w") as f:
        f.write(
            "job\ttest\tcontrol\tmeasured\tidentical_output\tsubject_starts\tcoverage\n"
        )
        for t in all_names:
            print(
                expected.get(t, "extra"),
                t,
                *verdicts.get(t, ["absent", "absent", "-", 0, "not selected"]),
                file=f,
                sep="\t",
            )
    if not segments:
        raise ValueError("no attributable pairs")
    names = sorted(segments)
    all_hits = np.zeros(len(points), dtype=np.uint8)
    line_ids = sorted({loc[:2] for loc in points if loc})
    line_no = {k: i for i, k in enumerate(line_ids)}
    index = np.array(
        [line_no[loc[:2]] if loc else len(line_ids) for loc in points],
        dtype=np.int32,
    )
    # Compute per-line membership in batches of eight tests, then intern equal test sets.
    mask = np.zeros((len(line_ids) + 1, (len(names) + 7) // 8), dtype=np.uint8)
    matrix = np.zeros((len(names), (len(points) + 7) // 8), dtype=np.uint8)
    for i, name in enumerate(names):
        data = np.frombuffer(
            zlib.decompress(segments[name].read_bytes()), dtype=np.uint8
        )
        assert len(data) == len(points) and data.max() == 1
        matrix[i] = np.packbits(data, bitorder="little")
        all_hits |= data
        mask[index[np.flatnonzero(data)], i // 8] |= 1 << (i % 8)
    lines = summarize(points, all_hits.tolist())
    write_tsv(lines, output / "lines.tsv")
    np.savez_compressed(
        output / "test-sites.npz",
        tests=np.asarray(names),
        shards=np.asarray([expected[t] for t in names]),
        site_to_line=index,
        packed=matrix,
    )
    jobs = sorted(set(expected.values()))
    job_lines = np.zeros((len(jobs), len(line_ids) + 1), dtype=bool)
    for j, job in enumerate(jobs):
        members = [i for i, t in enumerate(names) if expected[t] == job]
        if members:
            selected = np.bitwise_or.reduce(matrix[members], axis=0)
            job_lines[
                j,
                index[
                    np.flatnonzero(
                        np.unpackbits(
                            selected, bitorder="little", count=len(points)
                        )
                    )
                ],
            ] = True
    seen_by = job_lines[:, :-1].sum(axis=0)
    assert np.count_nonzero(seen_by) == sum(h > 0 for n, h in lines.values())
    with (output / "shards.tsv").open("w") as f:
        print(
            "job",
            "reference",
            "selected",
            "included",
            "hit_lines",
            "exclusive_hit_lines",
            file=f,
            sep="\t",
        )
        for j, job in enumerate(jobs):
            tests = {t for t, k in expected.items() if k == job}
            n = len(tests & segments.keys())
            reached = job_lines[j, :-1]
            print(
                job,
                len(tests),
                len(tests & verdicts.keys()),
                n,
                reached.sum() if n else "-",
                (reached & (seen_by == 1)).sum() if n else "-",
                file=f,
                sep="\t",
            )
    lookup = {}
    masks = {}
    counts = collections.Counter()
    for (name, line), i in line_no.items():
        bits = mask[i].tobytes()
        n = int.from_bytes(bits, "little").bit_count()
        counts[n] += 1
        assert bool(n) == bool(lines[(name, line)][1])
        if n:
            lookup.setdefault(name, {})[str(line)] = masks.setdefault(
                bits, len(masks)
            )
    (output / "index.json").write_text(
        json.dumps(
            {
                "names": names,
                "sets": [base64.b64encode(m).decode() for m in masks],
                "lines": lookup,
            },
            separators=(",", ":"),
        )
    )
    (output / "test-counts.tsv").write_text(
        "tests\tlines\n"
        + "".join(f"{k}\t{v}\n" for k, v in sorted(counts.items()))
    )
    groups = collections.defaultdict(lambda: [0, 0, 0, 0])
    for (path, line), (sites_n, hits) in lines.items():
        for group in ["all", path.split("/")[0], path.rsplit("/", 1)[0] + "/"]:
            row = groups[group]
            row[0] += 1
            row[1] += int(hits > 0)
            row[2] += sites_n
            row[3] += hits
    (output / "directories.tsv").write_text(
        "scope\tlines\thit\tsites\thit_sites\n"
        + "".join(
            k + "\t" + "\t".join(map(str, v)) + "\n"
            for k, v in sorted(groups.items())
        )
    )
    counts = collections.Counter((x[0], x[1]) for x in verdicts.values())
    different = [n for n, (u, v, *_) in verdicts.items() if u != v]
    approved = reviewed_exclusions(reviewed, source, verdicts)
    summary = {
        "mapped_lines": len(lines),
        "hit_lines": sum(h > 0 for n, h in lines.values()),
        "partial_lines": sum(0 < h < n for n, h in lines.values()),
        "mapped_sites": groups["all"][2],
        "hit_sites": groups["all"][3],
        "reference": len(expected),
        "reviewed_exclusions": sorted(approved),
        "reference_selected": len(expected.keys() & verdicts.keys()),
        "reference_included": len(expected.keys() & segments.keys()),
        "unselected": len(expected.keys() - verdicts.keys()),
        "extra": len(verdicts.keys() - expected.keys()),
        "selected": len(verdicts),
        "outcomes": {k + "/" + v: n for (k, v), n in counts.items()},
        "control_pass": sum(x[0] == "pass" for x in verdicts.values()),
        "measured_pass": sum(x[1] == "pass" for x in verdicts.values()),
        "both_pass_identical": sum(
            x[0] == x[1] == "pass" and x[2] == "yes" for x in verdicts.values()
        ),
        "coverage": dict(collections.Counter(x[-1] for x in verdicts.values())),
        "included_starts": sum(verdicts[name][3] for name in names),
        "different_outcomes": different,
        "runs": evidence,
        "plain_exe_sha256": plain_sha,
        "measured_exe_sha256": measured_sha,
    }
    (output / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary, indent=2))
    if (
        not set(expected) <= set(verdicts)
        or any(
            run["measured_exit"] or run["control_exit"]
            for run in evidence.values()
        )
        or set(segments) | approved != set(verdicts)
    ):
        print(
            "PARTIAL. Inspect tests.tsv and summary.json before using results.",
            file=sys.stderr,
        )
        return 2
    return 0


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    for name in ["source", "exe", "output", "reference"]:
        p.add_argument(name, type=Path)
    p.add_argument("--pair", nargs=2, action="append", required=True, type=Path)
    p.add_argument(
        "--reviewed",
        type=Path,
        help="optional hash-bound list of reviewed noncontributing tests",
    )
    args = p.parse_args()
    sys.exit(
        merge(
            args.source,
            args.exe,
            args.output,
            args.reference,
            args.pair,
            args.reviewed,
        )
    )
