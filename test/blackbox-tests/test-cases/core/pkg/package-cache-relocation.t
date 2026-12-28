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

Changing only the build directory should restore the entire chain.
Currently the entire chain misses.

  $ rm -rf _build
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data in default
  $ hits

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

A source change invalidates the package and both its dependents.

  $ echo 'echo changed' >> src/greet.in
  $ dune build --build-dir "$PWD/_alt" @pkg-install
  hello from data in other
  changed
  $ hits
