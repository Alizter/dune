#!/usr/bin/env bash
set -euo pipefail

db=$(realpath -m "$GITHUB_WORKSPACE/../dune-core-cache/db")
evidence="$RUNNER_TEMP/core-monitor-evidence"
case "$1" in
  prepare)
    test ! -e _boot
    test ! -e _build
    test ! -e "$HOME/.cache/dune/db"
    test -z "${DUNE_CACHE_ROOT:-}${DUNE_TRACE:-}${XDG_CACHE_HOME:-}"
    mkdir -p "$db" "$HOME/.cache/dune" "$HOME/.config/dune" _build "$evidence"
    ln -sT "$db" "$HOME/.cache/dune/db"
    echo "db=$db" >> "$GITHUB_OUTPUT"
    probe=$(mktemp "$db/probe.XXXXXX")
    ln "$probe" _build/.cache-hardlink-probe
    rm "$probe" _build/.cache-hardlink-probe
    printf '%s\n' '(lang dune 3.0)' '(cache enabled)' \
      '(cache-storage-mode hardlink)' > "$HOME/.config/dune/config"
    {
      printf 'source=%s cache=%s runner=%s image=%s\n' \
        "$(git rev-parse HEAD)" "$db" "$RUNNER_NAME" "$ImageVersion"
      sha256sum flake.lock flake.nix Makefile dune-project \
        .github/workflows/workflow.yml "$HOME/.config/dune/config"
      git ls-files -s -- . ':!otherlibs/dune-monitor' | sha256sum
      lscpu
    } | tee "$evidence/inputs.txt"
    git ls-files -s -- . ':!otherlibs/dune-monitor' > "$evidence/core-inputs.txt"
    ;;
  realise)
    nix develop -i -k HOME -s CI true .#core -c bash -c '
      for tool in ocamlc ocamlopt ocamlrun gcc ld make sh bash; do
        path=$(command -v "$tool")
        readlink -f "$path"
        sha256sum "$path"
      done
      ocamlc -config
      env | sort
    ' > "$evidence/toolchain.txt"
    echo "SETUP_END=$(date +%s%3N)" >> "$GITHUB_ENV"
    ;;
  test)
    test ! -e _boot
    test -z "$(find _build -mindepth 1 -print -quit)"
    start=$(date +%s%3N)
    nix develop -i -k HOME -s CI true .#core -c make test-core
    end=$(date +%s%3N)
    {
      sha256sum _boot/dune.exe _build/default/bin/main.exe
      stat -c '%d:%i %h %n' _build/default/bin/main.exe
      for binding in _build/_private/default/.binaries/*/dune; do
        test "$binding" -ef _build/default/bin/main.exe
        readlink "$binding"
        sha256sum "$binding"
      done
      _boot/dune.exe --version
      _build/default/bin/main.exe --version
    } | tee "$evidence/binaries.txt"
    cp _boot/build_info__Build_info_data.ml "$evidence/bootstrap-build-info.ml"
    jq -n --arg mode "$2" --arg source "$(git rev-parse HEAD)" \
      --arg key "$CACHE_KEY" --arg ref "$GITHUB_REF" \
      --arg workflow "$GITHUB_SHA" --arg image "$ImageVersion" \
      --argjson test_ms "$((end - start))" \
      --argjson setup_ms "$((SETUP_END - SETUP_START))" \
      --argjson restore_window_ms "$((start - SETUP_END))" \
      --argjson total_ms "$((end - SETUP_START))" \
      '{mode:$mode,source:$source,key:$key,ref:$ref,workflow:$workflow,
        image:$image,test_ms:$test_ms,setup_ms:$setup_ms,
        restore_window_ms:$restore_window_ms,total_ms:$total_ms}' \
      | tee "$evidence/metrics.json" | tee -a "$GITHUB_STEP_SUMMARY"
    ;;
  trim)
    du -sb "$db"
    start=$(date +%s%3N)
    nix develop -i -k HOME .#core -c ./dune.exe cache trim --size=0B
    echo "trim_ms=$(($(date +%s%3N) - start))" | tee "$evidence/trim.txt"
    du -sb "$db" | tee -a "$evidence/trim.txt"
    du -sm "$db" | tee -a "$evidence/trim.txt"
    printf 'linked_files=' | tee -a "$evidence/trim.txt"
    find "$db/files" -type f -links +1 | wc -l | tee -a "$evidence/trim.txt"
    test -n "$(find "$db/files" -type f -links +1 -print -quit)"
    test "$(du -sm "$db" | cut -f1)" -le 2500
    ;;
  *) exit 2 ;;
esac
