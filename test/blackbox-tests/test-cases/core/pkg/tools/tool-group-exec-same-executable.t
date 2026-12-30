Two packages of a tool group install the same executable. Only a lists it, so
that is the one to run, regardless of the order of the packages.

  $ mkrepo
  $ make_mock_dev_tool_package a foo "foo from a"
  $ make_mock_dev_tool_package b foo "foo from b"
  $ make_dune_project 3.26
  $ write_workspace() {
  > cat > dune-workspace <<EOF
  > (lang dune 3.26)
  > (using unreleased 0.1)
  > (repository
  >  (name mock)
  >  (url "file://$PWD/mock-opam-repository"))
  > (tool_group
  >  (name group)
  >  (tools $1)
  >  (lock_dir (repositories mock)))
  > EOF
  > }

First, list the provider before the other package:

  $ write_workspace '(a (executables foo)) b'
  $ dune tools exec foo 2> /dev/null
  foo from a
  $ test -f _build/_private/default/.dev-tool/group/b/target/bin/foo
  $ "$(dune tools which foo)"
  foo from a
  $ dune exec foo
  foo from a

Repeat with the opposite order, starting from a fresh build directory:

  $ rm -rf _build
  $ write_workspace 'b (a (executables foo))'
  $ dune tools exec foo 2> /dev/null
  foo from a
  $ test -f _build/_private/default/.dev-tool/group/b/target/bin/foo
  $ "$(dune tools which foo)"
  foo from a
  $ dune exec foo
  foo from a
