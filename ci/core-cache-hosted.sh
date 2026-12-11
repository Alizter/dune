#!/usr/bin/env bash
set -euo pipefail

db=$(realpath -m "$GITHUB_WORKSPACE/../dune-core-cache/db")
case "$1" in
  prepare)
    test ! -e _boot
    test ! -e _build
    test ! -e "$HOME/.cache/dune/db"
    test -z "${DUNE_CACHE_ROOT:-}${DUNE_TRACE:-}${XDG_CACHE_HOME:-}"
    mkdir -p "$db" "$HOME/.cache/dune" "$HOME/.config/dune" _build
    ln -sT "$db" "$HOME/.cache/dune/db"
    echo "db=$db" >> "$GITHUB_OUTPUT"
    probe=$(mktemp "$db/probe.XXXXXX")
    ln "$probe" _build/.cache-hardlink-probe
    rm "$probe" _build/.cache-hardlink-probe
    if [[ $2 != baseline ]]; then
      printf '%s\n' '(lang dune 3.0)' '(cache enabled)' \
        '(cache-storage-mode hardlink)' > "$HOME/.config/dune/config"
    fi
    printf 'source=%s cache=%s runner=%s\n' \
      "$(git rev-parse HEAD)" "$db" "$RUNNER_NAME"
    sha256sum flake.lock flake.nix .ocamlformat
    lscpu
    ;;
  test)
    test ! -e _boot
    start=$(date +%s%3N)
    echo "setup_ms=$((start - SETUP_START))"
    echo "restore_window_ms=$((start - ${RESTORE_START:-start}))"
    nix develop -i -k HOME -s CI true .#core -c make test-core
    end=$(date +%s%3N)
    jq -n --arg mode "$2" --arg source "$(git rev-parse HEAD)" \
      --arg key "$CACHE_KEY" --arg ref "$GITHUB_REF" \
      --argjson test_ms "$((end - start))" \
      --argjson setup_restore_ms "$((start - SETUP_START))" \
      --argjson restore_window_ms "$((start - ${RESTORE_START:-start}))" \
      --argjson total_ms "$((end - SETUP_START))" \
      '{mode:$mode,source:$source,key:$key,ref:$ref,test_ms:$test_ms,
        setup_restore_ms:$setup_restore_ms,restore_window_ms:$restore_window_ms,
        total_ms:$total_ms}' | tee /tmp/core-hosted-metrics.json \
      | tee -a "$GITHUB_STEP_SUMMARY"
    ;;
  trim)
    du -sb "$db"
    start=$(date +%s%3N)
    nix develop -i -k HOME .#core -c ./dune.exe cache trim --size=0B
    echo "trim_ms=$(($(date +%s%3N) - start))"
    du -sb "$db"
    du -sm "$db"
    printf 'linked_files='
    find "$db/files" -type f -links +1 | wc -l
    test -n "$(find "$db/files" -type f -links +1 -print -quit)"
    test "$(du -sm "$db" | cut -f1)" -le 2500
    ;;
  *) exit 2 ;;
esac
