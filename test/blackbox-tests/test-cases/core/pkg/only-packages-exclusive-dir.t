A package directory is exclusive even when it contains unowned stanzas.
The private helper in pkg_a must not be visible when only b is selected.

  $ mkdir -p dune.lock pkg_a pkg_b
  $ cat > dune-project <<EOF
  > (lang dune 3.21)
  > (package (name a) (dir pkg_a))
  > (package (name b) (dir pkg_b))
  > EOF
  $ cat > dune.lock/lock.dune <<EOF
  > (lang package 0.1)
  > EOF
  $ cat > pkg_a/dune <<EOF
  > (library (name helper))
  > EOF
  $ cat > pkg_a/helper.ml <<EOF
  > let x = 42
  > EOF
  $ cat > pkg_b/dune <<EOF
  > (executable
  >  (name main)
  >  (public_name main)
  >  (package b)
  >  (modes byte)
  >  (libraries helper))
  > EOF
  $ cat > pkg_b/main.ml <<EOF
  > let () = Printf.printf "%d\n" Helper.x
  > EOF

  $ dune build --only-packages b pkg_b/main.bc
  File "pkg_b/dune", line 6, characters 12-18:
  6 |  (libraries helper))
                  ^^^^^^
  Error: Library "helper" not found.
  -> required by _build/default/pkg_b/.main.eobjs/byte/dune__exe__Main.cmo
  -> required by _build/default/pkg_b/main.bc
  [1]

Selecting both packages makes the helper available.

  $ dune exec --only-packages a,b ./pkg_b/main.bc
  42

The same isolation holds without a lock directory and with -p.

  $ rm -rf dune.lock
  $ dune build --only-packages b pkg_b/main.bc
  File "pkg_b/dune", line 6, characters 12-18:
  6 |  (libraries helper))
                  ^^^^^^
  Error: Library "helper" not found.
  -> required by _build/default/pkg_b/.main.eobjs/byte/dune__exe__Main.cmo
  -> required by _build/default/pkg_b/main.bc
  [1]
  $ dune build -p b pkg_b/main.bc
  File "pkg_b/dune", line 6, characters 12-18:
  6 |  (libraries helper))
                  ^^^^^^
  Error: Library "helper" not found.
  -> required by _build/default/pkg_b/.main.eobjs/byte/dune__exe__Main.cmo
  -> required by _build/default/pkg_b/main.bc
  [1]
  $ dune exec ./pkg_b/main.bc
  42

An unscoped private library remains visible to the selected package.

  $ cat >dune-project <<EOF
  > (lang dune 3.21)
  > (package (name a))
  > (package (name b) (dir pkg_b))
  > EOF
  $ dune exec --only-packages b ./pkg_b/main.bc
  42

An excluded directory's dynamic includes are not evaluated.

  $ cat >dune-project <<EOF
  > (lang dune 3.26)
  > (package (name a) (dir pkg_a))
  > (package (name b) (dir pkg_b))
  > EOF
  $ echo '(dynamic_include missing.inc)' >pkg_a/dune
  $ echo '(rule (alias runtest) (action (echo selected)))' >pkg_b/dune
  $ dune runtest --only-packages b
  selected
