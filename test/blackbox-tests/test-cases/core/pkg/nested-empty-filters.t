A nested empty group in an opam filter is true. Negating it makes the
package unavailable and prevents guarded commands from running.

  $ mkdir -p repo/packages/foo/foo.1
  $ printf 'opam-version: "2.0"\n' > repo/repo
  $ printf '(lang dune 3.25)\n(package (name x) (depends foo))\n' > dune-project
  $ printf '(lang dune 3.25)\n(lock_dir (repositories mock))\n(repository (name mock) (url "file://%s/repo"))\n' "$PWD" > dune-workspace

  $ cat > repo/packages/foo/foo.1/opam <<'OPAM'
  > opam-version: "2.0"
  > available: [!()]
  > OPAM
  $ dune pkg lock > lock.log 2>&1
  [1]

  $ cat > repo/packages/foo/foo.1/opam <<'OPAM'
  > opam-version: "2.0"
  > build: [
  >   ["sh" "-c" "echo built > output"]
  >   ["sh" "-c" "echo must-not-run > wrong"] {!()}
  > ]
  > install: [
  >   ["sh" "-c" "mkdir -p %{lib}%/foo; cp output %{lib}%/foo/output"]
  >   ["sh" "-c" "cp wrong %{lib}%/foo/wrong"] {!()}
  > ]
  > OPAM
  $ dune pkg lock > lock.log 2>&1
  $ dune build @pkg-install
  $ cat "$(get_build_pkg_dir foo)/target/lib/foo/output"
  built
  $ test ! -e "$(get_build_pkg_dir foo)/target/lib/foo/wrong"
