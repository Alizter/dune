# Native coverage for Dune's Cram tests

Measure which OCaml lines in the native Dune CLI each Cram test reaches. The
collector runs the tests twice, first with an ordinary CLI and then with a
measured CLI. Both runs use the ordinary test runner. Only passing tests with
identical sanitized transcripts, matching command exit codes and an attributable
Dune invocation contribute to coverage.

This is an opt-in developer tool for Linux x86-64. It adds no dependencies
to a normal build or test run.

## Run a small comparison

From the repository root, use a development environment with the dependencies
for the chosen tests and an ordinary Dune built from the same revision.
The collector needs Python 3.11 or later, NumPy, Bash, rsync, a C compiler,
GNU binutils, 4 KiB pages and System V shared memory. It was tested with
OCaml 5.5.2. Check that `ocamlopt -config-var asm` prints `as`. The compiler
must look up the assembler on PATH.

Use a trusted checkout on a disposable worker. The runner executes the
checkout's tests as your user. Allow enough space for four copies of the
source and their build directories. Use simple paths without spaces. Keep
output outside the checkout. Each invocation needs a new directory.

```sh
kit=tools/cram-coverage
runner="$PWD/_build/install/default/bin/dune"
out=$(mktemp -d)
python3 "$kit/run.py" --runner "$runner" "$out/sample" \
  --test test/blackbox-tests/test-cases/core/dune-cache/empty-dir.t \
  --test test/blackbox-tests/test-cases/core/dune-cache/size.t
```

Open `$out/sample/coverage.html` offline. Follow a directory and a file,
then select the test count next to a line to see which tests reached it.
A line counts once even when several tests or processes execute it.
The report embeds source code. Keep logs, traces and working copies private.
They may contain environment variables and local paths.

## Choose the test population

- Repeat `--test` for individual files or Cram test directories. This uses
  `dune runtest` and checks the results against the requested paths.
- Use `--all` for the recursive Cram alias in the current environment.
  The control run defines the observed population. Disabled tests and
  missing specialist environments can make this smaller than the CI suite.
  The extra alias can also select tests that opt out of `runtest`.
- Use `--reference inventory.tsv` to compare that recursive run with an
  independent list of expected tests. For separate CI environments see below.

```sh
python3 "$kit/run.py" --runner "$runner" "$out/local" --all -j 8
```

The tool returns zero when the selected population passes all checks.
Exit 2 from the merger indicates a partial run. Inspect `data/tests.tsv`
and `data/summary.json` before using its report. A failed build, a broken
collection, an inconsistent trace or no usable pairs can prevent the report
from being generated. Check `plain/` and `measured/` for preparation and
suite logs. Never promote test output from a measured run.

## Reuse results

`data/lines.tsv` lists the source path, one-based line, mapped sites and
sites reached. `data/test-sites.npz` contains the packed site masks.
Derive the exact union for a subset without running tests again.

```sh
data="$out/sample/data"
python3 "$kit/subset.py" "$data" "$out/cache.tsv" --test '/dune-cache/'
python3 "$kit/report.py" "$PWD" "$out/cache.tsv" "$out/cache.html" \
  --title "Cache tests"
```

The complete index and audit apply only to the full merged table.
`shards.tsv` includes exclusive line counts within the accepted population.
`directories.tsv` groups coverage by path. `unmapped.tsv` lists omitted
locations. Use the same source revision, compiler and mapped lines for
comparisons. Do not sum percentages or merge site offsets across builds.

## Collect separate shards

Start with ordinary successful CI jobs on the same commit. Use their original
`_build/trace.csexp` artifacts to generate the expected population. Check the
job names, revision and exit statuses independently. Here is an example with
two jobs. Supply one `--job` and one `--pair` per shard for a wider run.

```sh
python3 "$kit/inventory.py" "$PWD" "$out/inventory.tsv" \
  --job rocq "$rocq_trace" --job rocq-native "$native_trace"
"$kit/build.sh" "$PWD" "$runner" "$out/subjects"
```

Use the same audited executables in every environment. Run each command
below in its corresponding dependency environment, in the same checkout.

```sh
"$kit/shard.sh" "$PWD" "$runner" "$out/subjects" "$out/runs" rocq
"$kit/shard.sh" "$PWD" "$runner" "$out/subjects" "$out/runs" rocq-native
```

Preserve both runs, including the current and previous trace files, even
when the suite reports a difference. Merge once, with disjoint test sets.

```sh
python3 "$kit/merge.py" "$PWD" "$out/subjects/measured.exe" "$out/data" \
  "$out/inventory.tsv" \
  --pair "$out/runs/rocq-plain" "$out/runs/rocq-measured" \
  --pair "$out/runs/rocq-native-plain" "$out/runs/rocq-native-measured"
python3 "$kit/report.py" "$PWD" "$out/data/lines.tsv" "$out/coverage.html" \
  --tests "$out/data/index.json" --audit "$out/data/tests.tsv"
```

The inventory is a headerless TSV of shard and repository-relative test
path. Directory tests end at the `.t` directory. The merger rejects overlaps.
Its optional `--reviewed` TSV lists test path, script SHA-256, reason
(`no attributed start` or `outside reference`) and a review note. Only tests
that passed identically can be acknowledged this way. They contribute no hits.

## How collection works

The build puts an assembler adapter on PATH only for the measured build.
At each nonempty OCaml debug location it inserts a byte store that preserves
registers and flags. The linker reserves page-aligned counters. At startup
the CLI maps these counters to shared memory keyed by the outer Cram sandbox.
Children can share a map, and a killed process leaves hits behind without
writing a file. The collector needs a shared IPC namespace with room for
one segment per active test group plus a directory segment. Segments stay
allocated until the end of a run. A hard kill of the collector can leak them.

The audit compares the per-line probe counts with the decoded DWARF ranges
of both binaries. The merger checks source and binary hashes, trace identities,
and process starts, including the man page build during preparation. The
denominator covers mapped OCaml implementations and lexers under `bin/`,
`src/` and `otherlibs/` linked into the CLI. It excludes unlinked libraries,
inline test runners, C stubs, vendored code and unmapped generated sources.

Timing, memory use, addresses and system calls can still change. Matching
transcripts establish observable parity at the Cram boundary only. A hit
does not establish branch coverage. This tool reads Dune's internal trace
and Cram result formats. Recheck it when those formats or the compiler change.

## Check the kit

```sh
python3 "$kit/test_coverage.py"
python3 "$kit/selftest.py"
```

The first command checks inventory and merge decisions on small fixtures.
The second compiles a native program and checks both branches, concurrent
processes, exec, SIGKILL, transcript equality and empty working directories.
