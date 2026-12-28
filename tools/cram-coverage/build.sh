#!/usr/bin/env bash
# Build two native executables without modifying the source checkout.
set -euo pipefail
kit=$(cd "$(dirname "$0")" && pwd -P)
src=$(realpath "$1")
runner=$(realpath "$2")
out=$(realpath -m "$3")

if [[ "$out/" == "$src/"* ]]; then
  echo "Coverage output must be outside the source tree" >&2
  exit 1
fi
if [[ ! "$kit" =~ ^[/A-Za-z0-9_.+-]+$ ]]; then
  echo "Use a kit path without spaces, commas or Dune syntax" >&2
  exit 1
fi
if [[ $(uname -sm) != "Linux x86_64" || $(getconf PAGESIZE) != 4096 ]]; then
  echo "Requires Linux x86-64 with 4 KiB pages" >&2
  exit 1
fi
if [[ $(ocamlopt -config-var asm) != as ]]; then
  echo "Requires a compiler that finds GNU as on PATH" >&2
  exit 1
fi
mkdir -p "$(dirname "$out")"
mkdir "$out"
for arm in plain measured; do
  rsync -a --exclude=/_build --exclude=/_boot --exclude=/.git --exclude=/.jj \
    --exclude=/_opam --exclude=/boot/pps.ml --exclude=__pycache__ \
    "$src/" "$out/$arm/"
  (
    cd "$out/$arm"
    if [[ "$arm" == measured ]]; then
      cp "$kit/attach.c" bin/dc_attach.c
      sed -i "/^ (name main)$/a\ (foreign_stubs (language c) (names dc_attach))\n (link_flags :standard -cclib -Wl,-T,$kit/map.ld)" bin/dune
      export PATH="$kit/shim:$PATH"
    fi
    "$runner" build --cache=disabled -j "${JOBS:-7}" bin/main.exe
    cp _build/default/bin/main.exe "$out/$arm.exe"
  )
done
readelf -SW "$out/measured.exe" | grep dc_sites
python3 "$kit/source_manifest.py" "$src" "$out"
python3 "$kit/audit.py" "$src" "$out/plain.exe" "$out/measured.exe"
