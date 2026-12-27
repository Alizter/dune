Concurrent Windows watch servers use separate, workspace-local Unix sockets.

  $ setup_xdg_runtime_dir
  $ export XDG_RUNTIME_DIR="$(cygpath -m "$XDG_RUNTIME_DIR")"
  $ unset DUNE_RPC
  $ mkdir "two projects"
  $ cd "two projects"
  $ mkdir a b
  $ for project in a b; do
  >   echo '(lang dune 3.24)' > "$project/dune-project"
  >   cat > "$project/dune" <<EOF
  > (rule
  >  (target x)
  >  (action (with-stdout-to x (echo $project))))
  > EOF
  > done

Start both servers. Only terminate the fixture processes.

  $ A_PID= B_PID=
  $ cleanup () {
  >   for pid in $A_PID $B_PID; do
  >     /bin/kill -f "$pid" >/dev/null 2>&1 || :
  >     wait_for_pid_to_exit_with_timeout "$pid" 200 || return $?
  >     wait "$pid" 2>/dev/null || :
  >   done
  > }
  $ trap cleanup EXIT
  $ cd a
  $ dune build --passive-watch-mode > .#dune-output 2>&1 &
  $ A_PID=$!
  $ wait_for_rpc_server
  $ cd ../b
  $ dune build --passive-watch-mode > .#dune-output 2>&1 &
  $ B_PID=$!
  $ wait_for_rpc_server
  $ cd ..

The address files and registry must agree. Never send a shutdown request to
the shared TCP endpoint if the old behaviour returns.

  $ endpoint_a=$(cat a/_build/.rpc/dune)
  $ endpoint_b=$(cat b/_build/.rpc/dune)
  $ for endpoint in "$endpoint_a" "$endpoint_b"; do
  >   case "$endpoint" in
  >     unix:path=*/.rpc/dune.sock) ;;
  >     *) echo 'expected a Unix socket'; exit 1 ;;
  >   esac
  >   grep -Fq -- "$endpoint)" "$XDG_RUNTIME_DIR"/dune/rpc/* || exit 1
  > done
  $ test "$endpoint_a" != "$endpoint_b"

The registry client connects to both servers using the published addresses.

  $ (cd b && with_timeout dune rpc status --all) > statuses 2>&1
  $ grep -Ec '^- clients: [0-9]+' statuses
  2

An explicit address overrides local discovery, even from the other workspace.
Without the override, each client builds in its own workspace.

  $ (cd b && DUNE_RPC="$endpoint_a" build_quiet x)
  $ cat a/_build/default/x
  a
  $ test ! -e b/_build/default/x
  $ (cd a && build_quiet x && cat _build/default/x)
  a
  $ (cd b && build_quiet x && cat _build/default/x)
  b

Shutting down one server removes its address and socket. The other still
responds to requests.

  $ (cd a && shutdown_dune_quiet)
  $ wait_for_pid_to_exit_with_timeout "$A_PID" 200 && A_PID=
  $ test ! -e a/_build/.rpc/dune
  $ test ! -e a/_build/.rpc/dune.sock
  $ (cd b && DUNE_RPC="$endpoint_a" with_timeout dune rpc ping) > failed 2>&1
  [1]
  $ grep -q '^Error: failed to connect to RPC' failed
  $ (cd b && with_timeout dune rpc status --all) > statuses 2>&1
  $ grep -c '^- clients:' statuses
  1
  $ cd b
  $ with_timeout_quiet dune rpc ping

Killing the remaining server leaves a stale address. A new server in the
same build directory must reclaim it.

  $ cleanup && B_PID=
  $ test -f _build/.rpc/dune
  $ with_timeout dune rpc ping > failed 2>&1
  [1]
  $ grep -q '^Error: failed to connect to RPC' failed
  $ dune build --passive-watch-mode > .#dune-output 2>&1 &
  $ B_PID=$!
  $ wait_for_rpc_server
  $ DUNE_RPC="$endpoint_b" with_timeout_quiet dune rpc ping
  $ shutdown_dune_quiet
  $ wait_for_pid_to_exit_with_timeout "$B_PID" 200 && B_PID=
