#!/usr/bin/env bash
set -eu
echo "$INFO"
echo "parents: $(git log -1 --format='%H <- %s')"
ls marker-* || true
sleep 15
case $INFO in *pull_request/edited*) exit 1 ;; esac
