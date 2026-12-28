Autolocking with extra files

  $ export DUNE_CACHE=enabled
  $ export DUNE_CACHE_ROOT=$PWD/_cache
  $ export DUNE_TRACE=cache
  $ mkrepo
  $ add_mock_repo_if_needed
  $ mkdir _src
  $ echo source > _src/input
  $ mkpkg ocamlbuild <<EOF
  > url { src: "file://$PWD/_src" }
  > build: [
  >  ["cat" "foo"]
  > ]
  > patches: ["fix.patch"]
  > extra-files: [
  >  "fix.patch"
  > ]
  > EOF

  $ mkdir $mock_packages/ocamlbuild/ocamlbuild.0.0.1/files
  $ cat > $mock_packages/ocamlbuild/ocamlbuild.0.0.1/files/fix.patch <<EOF
  > diff --git a/foo b/foo
  > new file mode 100644
  > index 0000000..1111111
  > --- /dev/null
  > +++ b/foo
  > @@ -0,0 +1 @@
  > +patched
  > EOF

  $ cat > dune-project <<EOF
  > (lang dune 3.21)
  > 
  > (package
  >  (name foo)
  >  (allow_empty)
  >  (depends ocamlbuild))
  > EOF

  $ enable_pkg
  $ dune pkg enabled && echo "package management enabled"
  package management enabled

Autolocking correctly handles packages with extra files (patches)

  $ dune build @pkg-install 2>&1
  patched

The patch stays under default/.lock. The package sources sort after the
patch in default/.pkg and before it in alt/.pkg. Both builds should use
the same cache entry.

  $ echo '(context default)' >> dune-workspace
  $ echo '(context (default (name alt)))' >> dune-workspace
  $ dune build @pkg-install
  $ dune trace cat | jq_dune -sr 'cacheHitsMatching("/[.]pkg/ocamlbuild/target$").target'
  _build/_private/alt/.pkg/ocamlbuild/target
