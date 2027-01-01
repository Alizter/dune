A valid symlink target that later becomes dangling when its referent is removed
must not block incremental builds when that path is replaced by a source directory.

  $ make_dune_project 3.24

  $ mkdir other
  $ echo a > other/a
  $ cat > dune <<'EOF'
  > (rule
  >  (target sub)
  >  (deps other/a)
  >  (action (bash "ln -s other/a sub")))
  > EOF

  $ dune build sub
  $ test -L _build/default/sub
  $ cat _build/default/sub
  a

Remove `other/a` and build `other/b` so `_build/default/other/a` is cleaned up
and `_build/default/sub` becomes a dangling symlink; then replace the rule with
a source directory `sub/`:

  $ rm other/a dune
  $ echo b > other/b
  $ mkdir sub
  $ echo x > sub/x
  $ dune build other/b
  $ test -L _build/default/sub && test ! -e _build/default/sub

Building a file directly under sub/ replaces the dangling symlink with a
real directory.

  $ dune build sub/x
  $ test -d _build/default/sub && test ! -L _build/default/sub
  $ cat _build/default/sub/x
  x

Repeat in an independent workspace, starting with a nested request so that
the dangling ancestor has not already been cleaned up by an immediate build.

  $ mkdir nested-case
  $ cd nested-case
  $ make_dune_project 3.24
  $ mkdir other
  $ echo a > other/a
  $ cat > dune <<'EOF'
  > (rule
  >  (target sub)
  >  (deps other/a)
  >  (action (bash "ln -s other/a sub")))
  > EOF
  $ dune build sub
  $ test -L _build/default/sub
  $ rm other/a dune
  $ echo b > other/b
  $ mkdir -p sub/a
  $ echo ax > sub/a/x
  $ dune build other/b
  $ test -L _build/default/sub && test ! -e _build/default/sub
  $ dune build sub/a/x
  $ test -d _build/default/sub && test ! -L _build/default/sub
  $ cat _build/default/sub/a/x
  ax
