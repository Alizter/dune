#!/usr/bin/env bash

# Report how long the cram tests that a pull request adds or changes take,
# using the Dune traces of the CI jobs.
#
# Usage: ci/test-timings.sh extract OUTPUT
#        ci/test-timings.sh baseline OUTPUT
#        ci/test-timings.sh dashboard
#
#   extract    Extract the timings from the trace of the last Dune
#              invocation to OUTPUT. Every CI job uploads this as
#              dune-timings-<job>.
#   baseline   On main: add the summaries of the workflow run GITHUB_RUN_ID to
#              those of the previous runs, and write them to OUTPUT. This is
#              uploaded as dune-baseline.
#   dashboard  Follow the pull request workflow run RUN_ID, and keep a single
#              comment on its pull request up to date as the jobs finish.
#
# The dashboard has a token that can write to pull requests, and the artifacts
# come from code that has not been reviewed: only ever treat them as data.

set -euo pipefail

ci=$(dirname "$0")

# The core job on main only runs the tests that are not in the Dune cache, so
# the last run of a given test can be a few workflow runs old.
max_baselines=20

marker='<!-- dune-test-timings -->'
poll_seconds=60
max_artifact_bytes=10000000

# Print the only file of the artifact with ID $1. Printing it, rather than
# extracting it, ignores the paths in the archive.
artifact() {
  gh api "repos/$GH_REPO/actions/artifacts/$1/zip" > "$tmp/artifact.zip"
  unzip -p "$tmp/artifact.zip"
}

# Print the baseline of the latest run on main. Pull requests can upload
# artifacts with any name, so check where it comes from.
previous_baseline() {
  local id
  id=$(gh api "repos/$GH_REPO/actions/artifacts?name=dune-baseline&per_page=100" \
    --jq '[ .artifacts[]
            | select(.expired | not)
            | select(.workflow_run.head_branch == "main")
            | select(.workflow_run.head_repository_id
                     == .workflow_run.repository_id) ]
          | first.id // empty')
  if [ -n "$id" ]; then artifact "$id"; else echo '[]'; fi
}

# Add the summaries of run $1 that are not in directory $2 yet.
fetch_summaries() {
  local id name
  gh api --paginate "repos/$GH_REPO/actions/runs/$1/artifacts?per_page=100" \
    --jq ".artifacts[]
          | select(.name | startswith(\"dune-timings-\"))
          | select(.expired | not)
          | select(.size_in_bytes < $max_artifact_bytes)
          | [.id, .name] | @tsv" > "$tmp/artifacts"
  while IFS=$'\t' read -r id name; do
    [ -e "$2/$id.json" ] && continue
    # Leave out summaries that are not valid.
    artifact "$id" < /dev/null \
      | jq -c --arg job "${name#dune-timings-}" '{ ($job): . }' \
        > "$tmp/summary" || continue
    mv "$tmp/summary" "$2/$id.json"
  done < "$tmp/artifacts"
}

# Print the summaries in directory $1 as one object, keyed by job.
collect() {
  find "$1" -name '*.json' -exec cat {} + | jq -cs 'add // {}'
}

# Create the comment, or edit it if it exists.
publish() {
  if [ -n "$comment" ]; then
    gh api -X PATCH "repos/$GH_REPO/issues/comments/$comment" \
      -F "body=@$1" > /dev/null
  else
    comment=$(gh api "repos/$GH_REPO/issues/$pr/comments" \
      -F "body=@$1" --jq .id)
  fi
}

extract() {
  # The grep only spares jq from parsing the bulk of the events.
  ./_boot/dune.exe trace cat \
    | { grep -E '"cat":"(cram|build|config)"|"categories":\["cram"\]' || true; } \
    | jq -nc --arg id "${CHECK_RUN_ID-}" -f "$ci/trace-timings.jq" > "$1"
}

baseline() {
  mkdir "$tmp/current"
  fetch_summaries "$GITHUB_RUN_ID" "$tmp/current"
  collect "$tmp/current" > "$tmp/current.json"
  previous_baseline > "$tmp/previous.json"
  jq -c --slurpfile current "$tmp/current.json" --argjson max "$max_baselines" \
    '($current + .)[:$max]' "$tmp/previous.json" > "$1"
}

dashboard() {
  local status done_before done_now
  # The event does not name the pull request when it comes from a fork.
  pr=$(gh api -X GET "repos/$GH_REPO/pulls" -f state=open \
    -f "head=$HEAD_OWNER:$HEAD_BRANCH" \
    | jq -r --arg sha "$HEAD_SHA" \
      '[ .[] | select(.head.sha == $sha) ] | first.number // empty')
  if [ -z "$pr" ]; then
    echo "No open pull request at $HEAD_SHA."
    return
  fi

  gh api --paginate "repos/$GH_REPO/pulls/$pr/files?per_page=100" \
    | jq -s 'add' > "$tmp/files.json"
  comment=$(gh api --paginate "repos/$GH_REPO/issues/$pr/comments?per_page=100" \
    | jq -rs --arg marker "$marker" \
      'add // []
       | map(select(.user.login == "github-actions[bot]"
                    and (.body | startswith($marker))))
       | first.id // empty')
  if [ -z "$comment" ] \
    && ! jq -e 'any(.[]; .filename | test("\\.t(/|$)"))' "$tmp/files.json" \
      > /dev/null; then
    echo "No cram tests changed."
    return
  fi

  previous_baseline > "$tmp/baselines.json"
  mkdir "$tmp/current"
  : > "$tmp/published"
  done_before=0
  while true; do
    # Read the status first: once it is completed, so are the jobs below.
    # Include earlier attempts: re-running a job gives all jobs new IDs, but
    # the summaries of the others keep the old ones.
    status=$(gh api "repos/$GH_REPO/actions/runs/$RUN_ID" --jq .status)
    gh api --paginate "repos/$GH_REPO/actions/runs/$RUN_ID/jobs?filter=all&per_page=100" \
      | jq -s 'map(.jobs[])' > "$tmp/jobs.json"
    done_now=$(jq 'map(select(.status == "completed")) | length' "$tmp/jobs.json")
    if [ "$done_now" != "$done_before" ]; then
      fetch_summaries "$RUN_ID" "$tmp/current"
      done_before=$done_now
    fi
    collect "$tmp/current" > "$tmp/current.json"
    {
      echo "$marker"
      jq -nr \
        --arg sha "$HEAD_SHA" \
        --arg status "$status" \
        --slurpfile files "$tmp/files.json" \
        --slurpfile jobs "$tmp/jobs.json" \
        --slurpfile current "$tmp/current.json" \
        --slurpfile baselines "$tmp/baselines.json" \
        -f "$ci/test-timings.jq"
    } > "$tmp/body"
    if ! cmp -s "$tmp/body" "$tmp/published"; then
      publish "$tmp/body"
      cp "$tmp/body" "$tmp/published"
    fi
    [ "$status" = completed ] && break
    sleep "$poll_seconds"
  done
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

case "${1-}" in
  extract) extract "$2" ;;
  baseline) baseline "$2" ;;
  dashboard) dashboard ;;
  *)
    echo "Usage: ci/test-timings.sh extract OUTPUT | baseline OUTPUT | dashboard" >&2
    exit 2
    ;;
esac
