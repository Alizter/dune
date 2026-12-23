#!/usr/bin/env bash
# Usage: ci/core-cache.sh setup
#        ci/core-cache.sh trim
#
# The Dune cache of the core tests, kept between runs by the nix-test job of
# .github/workflows/workflow.yml.in. Run from the repository root.
#
#   setup  Create the cache directory and enable the cache. Outputs db, key
#          and prefix, from PREFIX and REVISION.
#   trim   After the tests: drop what they did not use. Outputs save=true if
#          the result is worth saving. Run it in the .#core dev shell.
#
# Environment: HOME, GITHUB_OUTPUT; for setup also GITHUB_WORKSPACE, PREFIX
# and REVISION.

set -euo pipefail

case ${1-} in
  setup)
    db=$(realpath -m "$GITHUB_WORKSPACE/../dune-core-cache/db")
    mkdir -p "$db" "$HOME/.cache/dune" "$HOME/.config/dune" _build
    ln -sT "$db" "$HOME/.cache/dune/db"
    probe=$(mktemp "$db/probe.XXXXXX")
    ln "$probe" _build/.cache-hardlink-probe
    rm "$probe" _build/.cache-hardlink-probe
    # User config is ignored inside Dune tests. Do not export cache
    # settings or relocate _build: cram tests must keep their defaults.
    printf '%s\n' '(lang dune 3.0)' '(cache enabled)' \
      '(cache-storage-mode hardlink)' > "$HOME/.config/dune/config"
    {
      echo "db=$db"
      echo "key=$PREFIX$REVISION"
      echo "prefix=$PREFIX"
    } >> "$GITHUB_OUTPUT"
    ;;

  trim)
    ./dune.exe cache trim --size=0B
    db=$(realpath "$HOME/.cache/dune/db")
    size=$(du -sm "$db" | cut -f1)
    echo "Core Dune cache: $size MiB before compression."
    if [ "$size" -gt 2500 ]; then
      echo '::warning::Core Dune cache exceeds 2500 MiB; skipping save.'
    elif [ -z "$(find "$db/files" -type f -links +1 -print -quit)" ]; then
      echo '::warning::No linked Dune artifacts survived trimming; skipping save.'
    else
      echo 'save=true' >> "$GITHUB_OUTPUT"
    fi
    ;;

  *)
    echo "Usage: ci/core-cache.sh setup|trim" >&2
    exit 2
    ;;
esac
