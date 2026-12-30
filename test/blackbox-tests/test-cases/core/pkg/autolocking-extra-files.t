Test to make sure that autlocking with extra files works

  $ mkrepo
  $ add_mock_repo_if_needed
  $ mkpkg ocamlbuild <<EOF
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

Autolocking a local pin laid out with an opam/ directory and no sibling files/
directory should succeed without failing to stat the missing files/ directory:

  $ mkdir -p pinned/opam
  $ cat > pinned/opam/opam <<EOF
  > opam-version: "2.0"
  > EOF
  $ cat > dune-project <<EOF
  > (lang dune 3.21)
  > 
  > (pin
  >  (url "file://$PWD/pinned")
  >  (package
  >   (name pinned)
  >   (version 1.0)))
  > 
  > (package
  >  (name foo)
  >  (allow_empty)
  >  (depends pinned))
  > EOF
  $ dune build _build/_private/default/.lock/dune.lock


Reject an invalid path in a local pin even when the URL, version, and
successfully parsed opam fields remain unchanged.

  $ echo 'patches: ["/invalid"]' >> pinned/opam/opam
  $ dune build _build/_private/default/.lock/dune.lock
  File "$TESTCASE_ROOT/pinned/opam/opam", line 2, characters 9-21:
  2 | patches: ["/invalid"]
               ^^^^^^^^^^^^
  Error: Invalid opam field "patches": path must be relative
  -> required by _build/_private/default/.lock/dune.lock
  [1]

Restoring the valid opam file still allows the lock to be generated.

  $ echo 'opam-version: "2.0"' > pinned/opam/opam
  $ dune build _build/_private/default/.lock/dune.lock
