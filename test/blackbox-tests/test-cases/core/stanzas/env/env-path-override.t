An explicit PATH override in a child directory removes the PATH contributions
from its parent, including binaries bound there by an env stanza. This
behavior does not require package management.

  $ mkdir child alt
  $ echo '(lang dune 3.21)' > dune-project
  $ cat > dune <<'DUNE'
  > (env (_ (binaries (parent.sh as env-path-test))))
  > (rule
  >  (target parent.out)
  >  (action (with-stdout-to %{target} (run env-path-test))))
  > DUNE
  $ printf '#!/bin/sh\necho parent\n' > parent.sh
  $ printf '#!/bin/sh\necho override\n' > alt/env-path-test
  $ printf '#!/bin/sh\necho child\n' > child/child.sh
  $ chmod +x parent.sh alt/env-path-test child/child.sh
  $ dune build parent.out
  $ cat _build/default/parent.out
  parent

  $ child_rule() {
  >   cat <<'DUNE'
  > (rule
  >  (target child.out)
  >  (deps (source_tree ../alt))
  >  (action (with-stdout-to %{target} (system "env-path-test"))))
  > DUNE
  > }

With no PATH override, an inherited binary is visible.

  $ child_rule > child/dune
  $ dune build child/child.out
  $ cat _build/default/child/child.out
  parent

With an explicit PATH override, the alternative program is selected.

  $ printf '(env (_ (env-vars (PATH "%s/alt:%s"))))\n' "$PWD" "$PATH" > child/dune
  $ child_rule >> child/dune
  $ dune clean
  $ dune build parent.out
  $ dune build child/child.out
  $ cat _build/default/child/child.out
  override

A binary explicitly bound by the child itself still takes priority.

  $ printf '(env (_ (env-vars (PATH "%s/alt:%s")) (binaries (child.sh as env-path-test))))\n' "$PWD" "$PATH" > child/dune
  $ cat >> child/dune <<'DUNE'
  > (rule
  >  (target child.out)
  >  (deps %{bin:env-path-test})
  >  (action (with-stdout-to %{target} (system "env-path-test"))))
  > DUNE
  $ dune clean
  $ dune build parent.out
  $ dune build child/child.out
  $ cat _build/default/child/child.out
  child
