On Windows, %{make} should survive a shell, which treats backslashes as escapes.
Makefiles that run $(MAKE) from a loop depend on this, such as the OCaml
compiler's.
CR: Dune gives the full path, with backslashes.

  $ mkdir bin
  $ touch bin/make.exe
  $ export PATH="$PWD/bin:$PATH"
  $ make_lockdir
  $ make_lockpkg foo <<'EOF'
  > (version 0.0.1)
  > (build
  >  (run sh -c "case $0 in *\\\\*) echo backslashes;; *) echo $0;; esac" %{make}))
  > EOF
  $ build_pkg foo
  backslashes

A missing make should still be reported by Dune.

  $ make_lockpkg bar <<'EOF'
  > (version 0.0.1)
  > (build (run dune %{make}))
  > EOF
  $ mkdir empty
  $ dune_bin=$(command -v dune)
  $ target="$(get_build_pkg_dir bar)/target"
  $ PATH="$PWD/empty" "$dune_bin" build "$target"
  File "dune.lock/bar.pkg", line 2, characters 17-24:
  2 | (build (run dune %{make}))
                       ^^^^^^^
  Error: Program make not found in the tree or in PATH
   (context: default)
  [1]
