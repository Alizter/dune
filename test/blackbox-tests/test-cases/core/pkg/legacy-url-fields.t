Legacy opam source URL fields must not be silently dropped.

  $ mkdir -p repo/packages/foo/foo.1
  $ printf 'opam-version: "2.0"\n' > repo/repo
  $ printf '(lang dune 3.25)\n(package (name x) (depends foo))\n' > dune-project
  $ printf '(lang dune 3.25)\n(lock_dir (repositories mock))\n(repository (name mock) (url "file://%s/repo"))\n' "$PWD" > dune-workspace
  $ for field in archive http; do
  >   cat > repo/packages/foo/foo.1/opam <<EOF
  > opam-version: "2.0"
  > url {
  >   $field: "https://example.invalid/foo.tar.gz"
  >   checksum: "md5=d41d8cd98f00b204e9800998ecf8427e"
  > }
  > EOF
  >   dune pkg lock > lock.log 2>&1 || cat lock.log
  >   grep '(url https://example.invalid/foo.tar.gz)' dune.lock/foo.1.pkg
  > done
    (url https://example.invalid/foo.tar.gz)
    (url https://example.invalid/foo.tar.gz)

A modern src field retains precedence over a legacy field, independent of
their order in the file.

  $ cat > repo/packages/foo/foo.1/opam <<'EOF'
  > opam-version: "2.0"
  > url {
  >   archive: "https://example.invalid/legacy.tar.gz"
  >   src: "https://example.invalid/foo.tar.gz"
  >   checksum: "md5=d41d8cd98f00b204e9800998ecf8427e"
  > }
  > EOF
  $ dune pkg lock > lock.log 2>&1
  $ grep '(url https://example.invalid/foo.tar.gz)' dune.lock/foo.1.pkg
    (url https://example.invalid/foo.tar.gz)
