The shared cache should reuse locked packages across build directories and
contexts. Only the consumer uses the context name in its command.

  $ export DUNE_CACHE=enabled
  $ export DUNE_CACHE_ROOT=$PWD/_cache
  $ export DUNE_TRACE=cache
  $ make_package_project 3.26 consumer
  $ make_lockdir
  $ mkdir src
  $ cat > src/greet.in <<'EOF'
  > #!/bin/sh
  > echo "hello from %{name}% in $1"
  > EOF
  $ make_lockpkg data <<EOF
  > (version 1)
  > (source (copy "$PWD/src"))
  > (build (substitute greet.in greet))
  > (install (run cp greet %{pkg-self:share}/greet))
  > EOF
  $ make_lockpkg tool <<'EOF'
  > (version 1)
  > (depends data)
  > (build (run cp %{pkg:data:share}/greet greet))
  > EOF
  $ make_lockpkg_file tool tool.install <<'EOF'
  > bin: [ "greet" ]
  > EOF
  $ make_lockpkg consumer <<'EOF'
  > (version 1)
  > (depends tool)
  > (build (run greet %{context_name}))
  > EOF
  $ hits() {
  >   dune trace cat --trace-file _alt/trace.csexp |
  >     jq_dune -sr 'cacheHitsMatching("/[.]pkg/[^/]+/target$").target'
  > }
  $ dune build @pkg-install
  hello from data in default

Changing only the build directory restores the entire chain.

  $ rm -rf _build
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  $ hits
  $TESTCASE_ROOT/_alt/_private/default/.pkg/consumer/target
  $TESTCASE_ROOT/_alt/_private/default/.pkg/data/target
  $TESTCASE_ROOT/_alt/_private/default/.pkg/tool/target

Remove the previous installation so that running the restored tool also
checks that its install cookie resolves paths in the new context.

  $ rm -rf _alt
  $ cat > dune-workspace <<'EOF'
  > (lang dune 3.26)
  > (context (default (name other)))
  > EOF
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data in other
  $ hits
  $TESTCASE_ROOT/_alt/_private/other/.pkg/data/target
  $TESTCASE_ROOT/_alt/_private/other/.pkg/tool/target

A source change invalidates the package and both its dependents.

  $ echo 'echo changed' >> src/greet.in
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data in other
  changed
  $ hits

Changing context can also change an export without changing any installed
files. Consumers must see the value for the new context.

  $ echo '(exported_env (= GREETING %{context_name}))' >> dune.lock/tool.pkg
  $ make_lockpkg consumer <<'EOF'
  > (version 1)
  > (depends tool)
  > (build (system "greet $GREETING"))
  > EOF
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data in other
  changed
  $ rm dune-workspace
  $ dune build @pkg-install
  hello from data in default
  changed

A literal argument and a path can have the same relative spelling. A
package receives the path as an absolute name.

  $ make_lockpkg consumer <<'EOF'
  > (version 1)
  > (depends tool)
  > (build (run sh -c "test \"$1\" = . && echo literal || echo path" sh .))
  > EOF
  $ build_pkg consumer
  literal
  $ make_lockpkg consumer <<'EOF'
  > (version 1)
  > (depends tool)
  > (build (run sh -c "test \"$1\" = . && echo literal || echo path" sh %{build}))
  > EOF
  $ build_pkg consumer
  path

Both contexts can execute the same package concurrently on a cold cache.
Each needs its own sandbox.

  $ cat > dune-workspace <<'EOF'
  > (lang dune 3.26)
  > (context default)
  > (context (default (name other)))
  > EOF
  $ DUNE_CACHE_ROOT=$PWD/_empty dune build --build-dir _cold -j 2 @pkg-install > log 2>&1
  $ test -x _cold/_private/default/.pkg/tool/target/bin/greet
  $ test -x _cold/_private/other/.pkg/tool/target/bin/greet
