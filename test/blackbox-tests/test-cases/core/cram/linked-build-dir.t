Cram rewrites the test directory even if the shell reports the physical path
through a symlinked build directory.

  $ mkdir -p project/test.t "else where"
  $ cd project
  $ make_dune_project 3.20
  $ cat > test.t/run.t <<'EOF2'
  >   $ pwd -P
  >   $TESTCASE_ROOT
  >   $ echo "$PWD"
  >   $TESTCASE_ROOT
  >   $ echo "$(pwd -P)/child and $PWD/other"
  >   $TESTCASE_ROOT/child and $TESTCASE_ROOT/other
  > EOF2

A regular build directory is the positive control.

  $ env -u DUNE_BUILD_DIR -u DUNE_RPC -u BUILD_PATH_PREFIX_MAP dune build @runtest

Use a fresh, separate project with a linked build directory containing spaces.

  $ cd ..
  $ mkdir -p linked/test.t
  $ cp project/dune-project linked/dune-project
  $ cp project/test.t/run.t linked/test.t/run.t
  $ cd linked
  $ ln -s "$PWD/../else where" _build
  $ env -u DUNE_BUILD_DIR -u DUNE_RPC -u BUILD_PATH_PREFIX_MAP dune build @runtest

Both the lexical and physical spellings are registered, and both are sanitized
to the same token.

  $ cat >> test.t/run.t <<'EOF2'
  >   $ printf '%s\n' "$BUILD_PATH_PREFIX_MAP" | tr ':' '\n' | grep '^[$]TESTCASE_ROOT=' | cut -d= -f2-
  >   $TESTCASE_ROOT
  >   $TESTCASE_ROOT
  > EOF2
  $ env -u DUNE_BUILD_DIR -u DUNE_RPC -u BUILD_PATH_PREFIX_MAP dune build @runtest
