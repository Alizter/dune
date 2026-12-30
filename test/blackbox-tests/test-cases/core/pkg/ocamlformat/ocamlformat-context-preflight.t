The formatting preflight assumes that there is a context named "default", even
when dev-tool locking is disabled.

  $ (
  >   mkdir named && cd named
  >   make_dune_project 3.25
  >   echo '(lang dune 3.25)
  > (context (default (name named)))' > dune-workspace
  >   echo 'let x = 1' > foo.ml
  >   touch .ocamlformat
  >   mkdir .bin
  >   cat > .bin/ocamlformat <<'SH'
  > #!/bin/sh
  > cat "$2"
  > SH
  >   chmod +x .bin/ocamlformat
  >   export PATH="$PWD/.bin:$PATH"
  >   DUNE_CONFIG__LOCK_DEV_TOOL=disabled dune build @fmt --pkg=disabled
  >   DUNE_CONFIG__LOCK_DEV_TOOL=disabled dune fmt --preview --pkg=disabled 2>&1 | grep 'invalid context'
  > )
    ("invalid context", { context = "default" })
  [1]

It also looks only at the default context's formatting settings, although
"dune fmt" builds the formatting alias in every context.

  $ (
  >   mkdir profiles && cd profiles
  >   mkrepo
  >   make_mock_dev_tool_package ocamlformat ocamlformat "formatted by mock"
  >   make_dune_project 3.25
  >   cat >> dune-project <<'PROJECT'
  > (package (name foo))
  > PROJECT
  >   cat > dune-workspace <<EOF2
  > (lang dune 3.25)
  > (repository
  >  (name mock)
  >  (url "file://$PWD/mock-opam-repository"))
  > (lock_dir (repositories mock))
  > (lock_dir (path "_build/.dev-tools.locks/ocamlformat") (repositories mock))
  > (context (default (profile dev)))
  > (context (default (name other) (profile release)))
  > EOF2
  >   cat > dune <<'DUNE'
  > (env
  >  (dev (formatting disabled))
  >  (release (formatting (enabled_for ocaml))))
  > DUNE
  >   echo 'let x = 1' > foo.ml
  >   touch .ocamlformat
  >   DUNE_CONFIG__LOCK_DEV_TOOL=enabled dune fmt --preview 2>&1 | grep -o 'No such file or directory'
  > )
  No such file or directory
  [1]
