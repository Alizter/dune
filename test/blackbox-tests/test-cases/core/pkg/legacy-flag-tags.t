Legacy flags: tags are accepted by opam. The solver must not prefer an
avoided version when an ordinary one is available.

  $ mkdir -p repo/packages/foo/foo.1 repo/packages/foo/foo.2
  $ printf 'opam-version: "2.0"\n' > repo/repo
  $ printf 'opam-version: "2.0"\n' > repo/packages/foo/foo.1/opam
  $ printf '(lang dune 3.25)\n(package (name x) (depends foo))\n' > dune-project
  $ printf '(lang dune 3.25)\n(lock_dir (repositories mock))\n(repository (name mock) (url "file://%s/repo"))\n' "$PWD" > dune-workspace

  $ for flags in 'tags: "flags:avoid-version"' 'tags: ["ordinary" "flags:avoid-version"]' 'flags: [avoid-version]'; do
  >   printf 'opam-version: "2.0"\n%s\n' "$flags" > repo/packages/foo/foo.2/opam
  >   dune pkg lock > lock.log 2>&1 || cat lock.log
  >   ls dune.lock/foo.*.pkg
  > done
  dune.lock/foo.1.pkg
  dune.lock/foo.1.pkg
  dune.lock/foo.1.pkg
