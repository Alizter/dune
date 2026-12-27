A failed restore must remove the whole directory tree before the rule runs
again. Use an unsandboxed action so that the first mkdir fails if anything
has been left behind.

  $ export DUNE_CACHE=enabled
  $ export DUNE_CACHE_ROOT=$PWD/.cache
  $ export DUNE_TRACE=cache
  $ make_directory_targets_project 3.10
  $ cat > dune <<'EOF'
  > (rule
  >  (target (dir output))
  >  (deps (sandbox none))
  >  (action
  >   (bash "\| set -e
  >         "\| mkdir output
  >         "\| echo running
  >         "\| echo first > output/a
  >         "\| mkdir -p output/sub/empty
  >         "\| echo second > output/sub/b
  > )))
  > EOF
  $ check_output () {
  >   cat _build/default/output/a _build/default/output/sub/b
  >   test -d _build/default/output/sub/empty
  > }

Remove the nested file. Dune should roll back the hard links already made
for the target, rebuild it and fill the missing cache entry.

  $ export DUNE_CACHE_STORAGE_MODE=hardlink
  $ dune build output
  running
  $ files=$DUNE_CACHE_ROOT/db/files
  $ entry=$(dune_cmd find-file-by-contents-regexp "$files" second)
  $ rm "$entry"
  $ rm -rf _build
  $ dune build output
  running
  $ check_output
  first
  second
  $ test "$entry" -ef _build/default/output/sub/b

The whole tree can now be restored without running the rule.

  $ rm -rf _build
  $ dune build output
  $ check_output
  first
  second

In copy mode a directory in place of a cached file causes an I/O error.
Dune should report the reason in the trace and rebuild from scratch.

  $ export DUNE_CACHE_STORAGE_MODE=copy
  $ rm -rf _build
  $ rm "$entry"
  $ mkdir "$entry"
  $ dune build output
  running
  $ dune trace cat | jq -r '
  >   select(.name == "miss" and .args.head == "_build/default/output")
  >   | .args.reason'
  error: Failure("cache entry is a directory")
  $ check_output
  first
  second
