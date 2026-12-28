Moving the build directory should restore locked packages and their
dependent tools. Delete the original installation before testing reuse.

  $ export DUNE_CACHE=enabled DUNE_CACHE_ROOT=$PWD/_cache DUNE_TRACE=cache
  $ make_package_project 3.26 consumer
  $ make_lockdir
  $ mkdir src
  $ cat > src/greet.in <<'EOT'
  > #!/bin/sh
  > echo "hello from %{name}%"
  > EOT
  $ make_lockpkg data <<EOF2
  > (version 1)
  > (source (copy "$PWD/src"))
  > (build (substitute greet.in greet))
  > (install (run cp greet %{pkg-self:share}/greet))
  > EOF2
  $ make_lockpkg tool <<'EOT'
  > (version 1)
  > (depends data)
  > (build (run cp %{pkg:data:share}/greet greet))
  > EOT
  $ make_lockpkg_file tool tool.install <<'EOT'
  > bin: [ "greet" ]
  > EOT
  $ make_lockpkg consumer <<'EOT'
  > (version 1)
  > (depends tool)
  > (build (run greet))
  > EOT
  $ hits() {
  >   dune trace cat --trace-file _alt/trace.csexp |
  >     jq_dune -sr 'cacheHitsMatching("/[.]pkg/[^/]+/target$").target'
  > }
  $ dune build @pkg-install
  hello from data
  $ rm -rf _build
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  $ hits
  $TESTCASE_ROOT/_alt/_private/default/.pkg/consumer/target
  $TESTCASE_ROOT/_alt/_private/default/.pkg/data/target
  $TESTCASE_ROOT/_alt/_private/default/.pkg/tool/target

Rebuilding only the consumer exercises the restored install cookie.

  $ make_lockpkg consumer <<'EOT'
  > (version 2)
  > (depends tool)
  > (build (run greet))
  > EOT
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data

A source change invalidates the package and its dependents.

  $ echo 'echo changed' >> src/greet.in
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data
  changed
  $ hits

A substitution can write an absolute dependency path into an installed file.

  $ mkdir paths
  $ echo '%{data:lib}%' > paths/prefix.in
  $ make_lockpkg consumer <<EOF2
  > (version 3)
  > (depends data)
  > (source (copy "$PWD/paths"))
  > (build (substitute prefix.in prefix))
  > (install (run cp prefix %{pkg-self:share}/prefix))
  > EOF2
  $ dune build @pkg-install
  $ rm -rf _build
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  $ cat _alt/_private/default/.pkg/consumer/target/share/consumer/prefix
  $TESTCASE_ROOT/_build/_private/default/.pkg/data/target/lib/data
