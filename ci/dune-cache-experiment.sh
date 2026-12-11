#!/usr/bin/env bash
# Run inside the same Nix shell for both sides of the comparison.
set -euo pipefail

# Keep the default cache location (some cram tests check it), but on the
# workspace filesystem so Dune can hardlink between the cache and _build.
HOME="$(dirname "$PWD")/dune-cache-home"
export HOME
unset DUNE_CACHE_ROOT XDG_CACHE_HOME
db="$HOME/.cache/dune/db"

stats() {
  printf '%s: %s (%s files, %s multiply linked)\n' "$1" "$db" \
    "$(find "$db/files" -type f | wc -l)" \
    "$(find "$db/files" -type f -links +1 | wc -l)"
  du -sh "$db"
}

case "$1" in
  db-path) realpath "$db" ;;
  prepare)
    test ! -e _build
    printf 'Source: %s\n' "$(git rev-parse HEAD)"
    printf 'Setup: '
    sha256sum flake.nix flake.lock
    mkdir -p "$db/files"
    test -z "$(find "$db" -type f -print -quit)"
    probe=$(mktemp "$db/probe.XXXXXX")
    ln "$probe" "$PWD/.hardlink-probe"
    rm "$probe" "$PWD/.hardlink-probe"
    printf 'Cache: %s; workspace device: %s; cache device: %s\n' \
      "$db" "$(stat -c %d .)" "$(stat -c %d "$db")"
    ;;
  core|menhir|odoc)
    make _boot/dune.exe
    # Core includes a test of the default trace schema. Only the comparison
    # shards need the extra cache events to count hits and misses.
    if [[ $1 != core ]]; then export DUNE_TRACE=+cache; fi
    ./_boot/dune.exe build --cache=enabled --cache-storage-mode=hardlink \
      "@runtest-$1"
    ;;
  snapshot)
    stats 'Before trim'
    ./_boot/dune.exe cache trim --size=0B
    stats 'After trim'
    test -n "$(find "$db/files" -type f -links +1 -print -quit)" || {
      echo 'No linked build artifacts survived the trim; not saving.' >&2
      exit 1
    }
    ;;
  *) exit 2 ;;
esac
