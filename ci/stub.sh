#!/usr/bin/env bash
set -eu
echo "$INFO"
echo "parents: $(git log -1 --format='%H <- %s')"
ls marker-* || true
sleep "$1"
