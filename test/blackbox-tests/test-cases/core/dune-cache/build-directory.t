A rule with file, alias and glob dependencies plus a lock should be
reusable across build directories. Its result still depends on the inputs.

  $ make_dune_project 3.26
  $ echo '(package (name p))' >> dune-project
  $ cat > dune <<'EOT'
  > (alias (name inputs) (deps data))
  > (rule
  >  (target result)
  >  (deps data (alias inputs) (glob_files *.in) (glob_files *.empty))
  >  (locks lock)
  >  (action (with-stdout-to result (cat data))))
  > (install (section share) (files data))
  > EOT
  $ echo original > data
  $ touch extra.in
  $ export DUNE_CACHE=enabled DUNE_CACHE_ROOT="$PWD/cache" DUNE_TRACE=cache
  $ build () {
  >   dune build --build-dir "$1" result p.install &&
  >   dune trace cat --trace-file "$1/trace.csexp" |
  >     jq_dune -sr 'cacheHitsMatching("/default/(result|p[.]install)$").target'
  > }
  $ build _build
  $ rm -rf _build
  $ build _alt
  _alt/default/result
  $ cat _alt/default/result
  original

The generated install manifest records the actual build directory.

  $ grep '/data"' _alt/default/p.install
    "_alt/install/default/share/p/data"
  $ rm -rf _alt
  $ build "$PWD/_abs"
  $TESTCASE_ROOT/_abs/default/result
  $ grep '/data"' _abs/default/p.install
    "$TESTCASE_ROOT/_abs/install/default/share/p/data"

Changing a file matched only by the glob must cause a miss.

  $ echo changed > extra.in
  $ build _fresh

A normal rule in a different context still has a distinct cache key.

  $ cat > dune-workspace <<'EOT'
  > (lang dune 3.26)
  > (context (default (name other)))
  > EOT
  $ dune build --build-dir _ctx result
  $ dune trace cat --trace-file _ctx/trace.csexp | jq_dune -sr 'cacheHitsMatching("/other/result$").target'

A tool that obtains its physical working directory must be able to
rewrite that path when the build directory contains a parent component.

  $ rm dune-workspace
  $ mkdir sub
  $ cat >> dune <<'EOT'
  > (rule
  >  (target mapped)
  >  (action (with-stdout-to mapped (bash "dune_cmd rewrite-path \"$(pwd -P)\""))))
  > EOT
  $ dune build --build-dir "$PWD/sub/../_dots" mapped
  $ grep -Fx /workspace_root _dots/default/mapped
  [1]
