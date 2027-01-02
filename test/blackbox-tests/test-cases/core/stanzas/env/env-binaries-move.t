A moved binary binding must rebuild the link actually selected by PATH.

  $ echo '(lang dune 3.25)' > dune-project
  $ mkdir child
  $ printf '#!/bin/sh\necho parent\n' > parent.sh
  $ printf '#!/bin/sh\necho child\n' > child/child.sh
  $ chmod +x parent.sh child/child.sh
  $ cat > child/dune <<'END'
  > (env (_ (binaries (missing.sh as other) (child.sh as prog))))
  > (rule
  >  (alias prog)
  >  (deps %{bin:prog})
  >  (action (system prog)))
  > END
  $ dune build @child/prog
  child

Move the binding to the parent, leaving the child's .bin on PATH. The
unrelated binary must not need to be built.

  $ echo '(env (_ (binaries (parent.sh as prog))))' > dune
  $ cat > child/dune <<'END'
  > (env (_ (binaries (missing.sh as other))))
  > (rule
  >  (alias prog)
  >  (deps %{bin:prog})
  >  (action (system prog)))
  > END
  $ dune build @child/prog
  parent
  $ dune build @child/prog --build-dir _fresh
  parent

A descendant with no local bindings uses the same inherited projection.

  $ mkdir child/grandchild
  $ cat > child/grandchild/dune <<'END'
  > (rule
  >  (alias prog)
  >  (deps %{bin:prog})
  >  (action (system prog)))
  > END
  $ dune build @child/grandchild/prog
  parent
