Compare the rule digests directly. Disabling the shared cache makes Dune
report a miss with the digest for every rule it runs.

  $ make_dune_project 3.26
  $ export DUNE_CACHE=disabled DUNE_TRACE=cache
  $ echo data > input
  $ touch extra.in
  $ cat > dune <<'EOT'
  > (alias (name inputs) (deps input))
  > (rule
  >  (target result)
  >  (deps input (alias inputs) (glob_files *.in) (glob_files *.empty))
  >  (locks lock)
  >  (action (with-stdout-to result (progn (cat input) (echo _build)))))
  > (rule
  >  (alias probe)
  >  (deps input (alias inputs))
  >  (action (ignore-stdout (cat input))))
  > EOT

  $ digests () {
  >   dune build --build-dir "$1" result @probe &&
  >   dune trace cat --trace-file "$1/trace.csexp" |
  >     jq -r '
  >       select(.cat == "cache" and .name == "miss") | .args
  >       | if (.head | endswith("/result")) then "result " + .rule_digest
  >         elif (.head | contains("/.actions/")) then "alias " + .rule_digest
  >         else empty end' | sort
  > }

Changing the build directory currently changes both digests.

  $ digests _build > original
  $ digests _alt > relative
  $ digests "$PWD/_abs" > absolute
  $ cat original relative absolute | censor
  alias $DIGEST1
  result $DIGEST2
  alias $DIGEST3
  result $DIGEST4
  alias $DIGEST5
  result $DIGEST6

A change to a glob dependency or to a literal that looks like a build
directory should affect only the rule that uses it. A context change
should affect both rules.

  $ rm -rf _build
  $ echo changed > extra.in
  $ digests _build > dependency
  $ rm -rf _build
  $ : > extra.in
  $ sed -i.bak 's/echo _build/echo _alt/' dune
  $ digests _build > literal
  $ rm -rf _build
  $ mv dune.bak dune
  $ cat > dune-workspace <<'EOT'
  > (lang dune 3.26)
  > (context (default (name other)))
  > EOT
  $ digests _build > context
  $ cat original dependency literal context | censor
  alias $DIGEST1
  result $DIGEST2
  alias $DIGEST1
  result $DIGEST3
  alias $DIGEST1
  result $DIGEST4
  alias $DIGEST5
  result $DIGEST6
