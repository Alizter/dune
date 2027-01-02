Discovery's layout files must actually be inside the sandbox, even with alias
expansion disabled. Checking only whether rocqdep succeeds is insufficient:
its absolute OCAMLPATH can access the original, unsandboxed layout.
A root-section entry beside META must remain excluded to avoid a build cycle.

  $ make_rocq_project 3.21 0.11
  $ touch bar.opam
  $ mkdir plugin theory
  $ echo 'let foo = "updated"' > plugin/foo.ml
  $ cat > plugin/dune << EOF
  > (library
  >  (public_name bar.foo)
  >  (name foo))
  > EOF
  $ cat > theory/dune << EOF
  > (rocq.theory
  >  (name bar)
  >  (plugins bar.foo))
  > EOF

  $ echo 'Declare ML Module "bar.foo".' > theory/bar.v
  $ touch theory/baz.v
  $ cat > dune << EOF
  > (install
  >  (section lib_root)
  >  (files (theory/bar.vo as bar/proof.vo)))
  > EOF

The mixed directory uses explicit file dependencies rather than a literal
filter that would scan a name list for every generated file. All-library
directories still use unconditional selectors.

  $ dune rules --format=json theory/.bar.theory.d | jq '
  >   include "dune";
  >   .[0]
  >   | [ruleDepGlobEntries
  >      | select(.dir | startswith("_build/_private/default/.packages/"))]
  >   as $groups
  >   | {layout_files:
  >        ([ruleDepFilePathsOfKind("In_build_dir")
  >          | select(startswith("_build/_private/default/.packages/"))]
  >         | length),
  >      layout_groups: ($groups | length),
  >      unconditional_groups: all($groups[]; .predicate == ["and"])}'
  {
    "layout_files": 3,
    "layout_groups": 1,
    "unconditional_groups": true
  }

  $ export REAL_ROCQ=$(command -v rocq)
  $ mkdir bin
  $ cat > bin/rocq <<'EOF'
  > #!/bin/sh
  > if [ "$1" = dep ]; then
  >   case "$PWD" in
  >     */_sandbox/.sandbox/*/default/theory) ;;
  >     *) echo 'Discovery is not sandboxed' >&2; exit 1 ;;
  >   esac
  >   for file in ../../_private/default/.packages/*/lib/bar/META \
  >       ../../_private/default/.packages/*/lib/bar/foo/foo.cmxs; do
  >     if [ ! -f "$file" ]; then
  >       echo 'Missing sandbox plugin file' >&2
  >       exit 1
  >     fi
  >   done
  > fi
  > exec "$REAL_ROCQ" "$@"
  > EOF
  $ chmod +x bin/rocq
  $ PATH="$PWD/bin:$PATH" dune build --build-dir _sandbox --sandbox=copy \
  >   theory/.bar.theory.d
