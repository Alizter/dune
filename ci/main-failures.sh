#!/usr/bin/env bash
# Usage: ci/main-failures.sh
#
# Keep an issue open for each watched job of CI (main) that fails on the
# newest commit with a result, and close it once the job passes. Used by
# .github/workflows/main-failures.yml.
#
# Environment: GH_TOKEN, REPO, WATCHED (job names, one per line), and
# RUN_NUMBER, RUN_ID and RUN_SHA of the run that has just completed.

set -euo pipefail

# Runs of main, newest commit first. The triggering run is added in
# case it is too old for the first page.
runs=$(gh api --method GET \
  "repos/$REPO/actions/workflows/workflow-main.yml/runs" \
  -f branch=main -f event=push -F per_page=100 \
  --jq '.workflow_runs[]
        | select(.conclusion != "cancelled" or .run_attempt > 1)
        | "\(.run_number) \(.id) \(.head_sha)"')
runs=$(printf '%s\n' "$runs" "$RUN_NUMBER $RUN_ID $RUN_SHA" |
  sed '/^$/d' | sort -k1,1nr -u)

# Author and exact title identify our issues.
issues=$(gh api --method GET --paginate "repos/$REPO/issues" \
  -f state=open -f creator='github-actions[bot]' -F per_page=100 \
  --jq '.[]
        | select(.pull_request == null)
        | "\(.number)\t\(.title)"')

# Downloads the jobs of a run, once. All attempts are included, so
# that a rerun in progress keeps its old result.
jobs=$(mktemp -d)
fetch_jobs() {
  if [ -f "$jobs/$1" ]; then return; fi
  gh api --method GET --paginate "repos/$REPO/actions/runs/$1/jobs" \
    -f filter=all -F per_page=100 \
    --jq '.jobs[] | "\(.run_attempt)\t\(.conclusion)\t\(.name)"' |
    sort -n > "$jobs/$1"
}

fetch_jobs "$RUN_ID"
while read -r job; do
  if [ -z "$job" ]; then continue; fi
  if ! cut -f 3 "$jobs/$RUN_ID" | grep -Fx -- "$job" > /dev/null; then
    echo "::warning::CI (main) has no job named '$job'. Was it renamed?"
  fi

  # The newest commit with a result decides, whichever run finished
  # last. If the job failed there, look further for its last success.
  result='' sha='' url='' good=''
  while read -r _ id commit; do
    fetch_jobs "$id"
    conclusion=$(awk -F '\t' -v job="$job" '
      $3 == job && ($2 == "success" || $2 == "failure") { last = $2 }
      END { print last }' "$jobs/$id")
    if [ -z "$conclusion" ]; then continue; fi
    if [ -z "$result" ]; then
      result=$conclusion
      sha=$commit
      url="https://github.com/$REPO/actions/runs/$id"
    fi
    if [ "$conclusion" = success ]; then good=$commit; break; fi
  done <<< "$runs"
  echo "$job: ${result:-no result} $sha $url"

  title="Failing on main: $job"
  open=$(awk -F '\t' -v title="$title" '$2 == title { print $1 }' \
    <<< "$issues")
  if [ "$result" = success ]; then
    for issue in $open; do
      gh issue close "$issue" --repo "$REPO" \
        --comment "The job passes again at $sha: $url"
    done
  elif [ "$result" = failure ] && [ -z "$open" ]; then
    {
      echo "\`$job\` failed on main at $sha: $url"
      echo
      if [ -n "$good" ]; then
        echo "It last passed at $good." \
          "[Commits since then](https://github.com/$REPO/compare/$good...$sha)," \
          "any of which may be the cause: most runs on main are superseded before they start."
        echo
      fi
      if [ "$job" = 'Tests (Nix) (ubuntu-latest)' ]; then
        echo "- Hold other merges until main is green."
        echo "- Prefer a revert, or a fix that has been validated locally."
        echo "- Don't push again to a fix that is waiting for CI: it loses its place in the queue."
      else
        echo "Pull requests don't run this job by default, so their CI may not show the failure."
      fi
      echo
      echo "This issue is closed automatically when the job passes on main."
    } | gh issue create --repo "$REPO" --title "$title" --body-file -
  fi
done <<< "$WATCHED"
