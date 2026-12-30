An empty group alone is an invalid opam filter, not a true patch condition.

  $ mkdir -p repo/packages/foo/foo.1/files source
  $ printf 'opam-version: "2.0"\n' > repo/repo
  $ echo original > source/output
  $ cat > repo/packages/foo/foo.1/files/a.patch <<'PATCH'
  > --- a/output
  > +++ b/output
  > @@ -1 +1 @@
  > -original
  > +patched
  > PATCH
  $ cat > repo/packages/foo/foo.1/opam <<'OPAM'
  > opam-version: "2.0"
  > patches: ["a.patch" {()}]
  > install: [["sh" "-c" "mkdir -p %{lib}%/foo; cp output %{lib}%/foo/output"]]
  > OPAM
  $ printf '(lang dune 3.25)\n(package (name x) (depends foo))\n' > dune-project
  $ printf '(lang dune 3.25)\n(lock_dir (repositories mock))\n(repository (name mock) (url "file://%s/repo"))\n' "$PWD" > dune-workspace
  $ dune pkg lock > lock.log 2>&1
  $ printf '\n(source (copy %s/source))\n' "$PWD" >> dune.lock/foo.1.pkg
  $ dune build @pkg-install
  $ cat "$(get_build_pkg_dir foo)/target/lib/foo/output"
  original
