#!/usr/bin/env bash
# Run inside the relevant dependency environment. OUT must be new and outside SRC.
set -euo pipefail
kit=$(cd "$(dirname "$0")" && pwd)
src=$(realpath "$1")
runner=$(realpath "$2")
build=$(realpath "$3")
out=$(realpath -m "$4")
shard=$5
cases=test/blackbox-tests/test-cases
case "$shard" in
  core) dirs=(doc example tools otherlibs/{configurator,dune-build-info,dune-rpc-lwt,dune-site} "$cases/core");;
  dune-monitor) dirs=(otherlibs/dune-monitor);;
  rocq) dirs=("$cases/rocq"); export DUNE_ROCQ_TEST=enable; unset DUNE_ROCQ_NATIVE_TEST;;
  rocq-native) dirs=("$cases/rocq/rocq-native"); export DUNE_ROCQ_TEST=enable DUNE_ROCQ_NATIVE_TEST=enable;;
  js) dirs=("$cases/jsoo");;
  wasm) dirs=("$cases/wasmoo"); export DUNE_WASM_TEST=enable;;
  oxcaml|melange|utop|mdx|cinaps|menhir|ctypes|odoc|opam) dirs=("$cases/$shard");;
  *) echo "unknown shard $shard" >&2; exit 2;;
esac
targets=()
for dir in "${dirs[@]}"; do targets+=("@$dir/coverage-cram"); done
rc=0
for arm in plain measured; do
  flags=(--jobs "${JOBS:-8}")
  if [[ $arm == measured ]]; then flags+=(--measured); fi
  python3 "$kit/collect.py" "${flags[@]}" "$src" "$runner" "$build/$arm.exe" "$out/$shard-$arm" "${targets[@]}" || rc=1
  test -f "$out/$shard-$arm/suite.status"
done
exit "$rc"
