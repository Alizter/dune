On Windows, opam packages choose their dependencies and build commands from the
distribution: cygwin or msys2. Make a compiler that needs it, as in
opam-repository.

  $ mkrepo
  $ mkpkg shims
  $ mkpkg compiler <<'EOF'
  > depends: [ "shims" {os = "win32" & os-distribution = "cygwin"} ]
  > EOF
  $ create_mock_repo
  $ enable_pkg
  $ cat > dune-project <<'EOF'
  > (lang dune 3.20)
  > (package
  >  (name x)
  >  (allow_empty)
  >  (depends compiler))
  > EOF
  $ export DUNE_CONFIG__OS=win32
  $ export DUNE_CONFIG__OS_DISTRIBUTION=cygwin
  $ export DUNE_CONFIG__OS_FAMILY=windows
  $ export DUNE_CONFIG__ARCH=x86_64

Automatic locking on Cygwin should include the Cygwin-only dependency.
CR: The distribution is dropped, so the dependency is missing.

  $ autolock=_build/_private/default/.lock/dune.lock
  $ dune build "$autolock"
  $ ls "$autolock" | grep pkg
  compiler.0.0.1.pkg

The hint for a lock directory that doesn't cover the host should name the
distribution.

  $ write_portable_lockdir_workspace <<'EOF'
  > (lock_dir
  >  (repositories mock)
  >  (solve_for_platforms ((os linux))))
  > EOF
  $ dune pkg lock
  Solution for dune.lock
  
  Dependencies common to all supported platforms:
  - compiler.0.0.1
  $ dune build @pkg-install 2>&1 | sed -n '/^Hint:/,$p'
  Hint: Try adding the following to dune-workspace:
  Hint: (lock_dir (solve_for_platforms ((arch x86_64) (os win32))))
  Hint: ...and then rerun 'dune pkg lock'
  [1]
