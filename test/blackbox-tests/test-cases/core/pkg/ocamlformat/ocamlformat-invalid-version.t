An empty version in .ocamlformat.

  $ mkrepo
  $ make_mock_dev_tool_package foo foo "hello from foo"
  $ make_dune_project 3.26
  $ cat > dune-workspace <<EOF
  > (lang dune 3.26)
  > (using unreleased 0.1)
  > (repository
  >  (name mock)
  >  (url "file://$PWD/mock-opam-repository"))
  > (tool_group
  >  (tools (foo (executables foo)))
  >  (lock_dir (repositories mock)))
  > EOF
  $ echo "version =" > .ocamlformat

An empty version must not prevent unrelated tools from running:

  $ dune tools exec foo 2>&1 | grep -E "Internal error|Invalid|hello"
  hello from foo

The built-in command also works:

  $ dune tools which utop --allow-not-installed > utop-path && basename "$(cat utop-path)"
  utop
