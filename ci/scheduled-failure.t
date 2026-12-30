Exercise report-each with mocked GitHub commands. No network access is needed.

  $ cat > gh <<'EOF'
  > #!/usr/bin/env bash
  > case "$1 $2" in
  >   "api repos/owner/repo/actions/runs/1/jobs")
  >     case "$MOCK_JOBS" in
  >       empty) echo '{"jobs":[{"conclusion":"success","name":"Extra CI / mingw"}]}' ;;
  >       failed) echo '{"jobs":[{"conclusion":"failure","name":"Extra CI / mingw"},{"conclusion":"failure","name":"Extra CI / linux-32bit"}]}' ;;
  >       unavailable) echo "GitHub API unavailable" >&2; exit 42 ;;
  >       *) exit 2 ;;
  >     esac ;;
  >   "issue list") ;;
  >   "issue create") printf '%s\n' "$4" ;;
  >   *) echo "Unexpected gh command: $*" >&2; exit 2 ;;
  > esac
  > EOF
  $ chmod +x gh
  $ export PATH="$PWD:$PATH"
  $ export GH_REPO=owner/repo GITHUB_RUN_ID=1 TMPDIR="$PWD"

Do not create an issue when no jobs failed.

  $ MOCK_JOBS=empty bash scheduled-failure.sh report-each "Extra CI"

Create an issue for each failed job, stripping the reusable workflow prefix.

  $ MOCK_JOBS=failed bash scheduled-failure.sh report-each "Extra CI"
  Extra CI mingw
  Extra CI linux-32bit

Failure to list the jobs makes the report fail.

  $ MOCK_JOBS=unavailable bash scheduled-failure.sh report-each "Extra CI"
  GitHub API unavailable
  [42]
