With package management disabled, an empty OCamlFormat version must not affect
formatting Dune files even if the project has no OCaml sources.

  $ cat > dune-project <<EOF
  > (lang dune 3.26)
  > (formatting (enabled_for dune))
  > EOF
  $ cat > dune <<EOF
  > (rule
  >  (alias foo)
  >  (action
  >   (echo hello)))
  > EOF
  $ echo "version =" > .ocamlformat
  $ dune build --pkg=disabled @fmt
