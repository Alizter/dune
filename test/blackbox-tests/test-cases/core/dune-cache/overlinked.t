When a cached file reaches the hard link limit, Dune copies it to a fresh
inode and retries. Inject EMLINK on links to that file so the test does
not depend on the filesystem's link limit.

  $ export DUNE_CACHE=enabled
  $ export DUNE_CACHE_ROOT=$PWD/.cache
  $ export DUNE_CACHE_STORAGE_MODE=hardlink
  $ make_dune_project 3.0
  $ cat > dune <<'EOF'
  > (rule
  >  (target out)
  >  (action (bash "echo running; echo contents > out")))
  > EOF
  $ dune build out
  running
  $ files=$DUNE_CACHE_ROOT/db/files
  $ entry=$(dune_cmd find-file-by-contents-regexp "$files" contents)
  $ mv _build/default/out old
  $ test old -ef "$entry"
  $ restore () {
  >   rm -rf _build
  >   strace -f -qq -o trace -P "$entry" -e trace=link,linkat \
  >     -e inject=link,linkat:error=EMLINK:when="$1" dune build out
  > }

The retry succeeds without rerunning the action. Existing users of the
old inode keep their contents.

  $ restore 1
  $ grep -c '(INJECTED' trace
  1
  $ test ! old -ef "$entry"
  $ test _build/default/out -ef "$entry"
  $ cat old _build/default/out
  contents
  contents
  $ ls -A "$DUNE_CACHE_ROOT/db/temp"

If the retry also fails, the restore becomes a cache miss. The rule must
run again and leave a usable cache entry without temporary files.

  $ restore 1..2
  running
  $ grep -c '(INJECTED' trace
  2
  $ cat _build/default/out
  contents
  $ ls -A "$DUNE_CACHE_ROOT/db/temp"
  $ rm -rf _build
  $ dune build out
  $ test _build/default/out -ef "$entry"
  $ cat _build/default/out
  contents
