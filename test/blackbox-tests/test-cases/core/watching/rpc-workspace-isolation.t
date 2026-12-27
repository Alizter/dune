Concurrent Windows watch servers use separate, workspace-local Unix sockets.

  $ setup_xdg_runtime_dir
  $ export XDG_RUNTIME_DIR="$(cygpath -m "$XDG_RUNTIME_DIR")"
  $ unset DUNE_RPC
  $ mkdir a b
  $ for project in a b; do
  >   echo '(lang dune 3.24)' > "$project/dune-project"
  >   cat > "$project/dune" <<EOF
  > (rule
  >  (target x)
  >  (action (with-stdout-to x (echo $project))))
  > EOF
  > done

Simulate a stale socket path left behind by a previous server.

  $ mkdir -p a/_build/.rpc
  $ touch a/_build/.rpc/dune.sock

Start both servers. Only kill the fixture processes if the test fails.

  $ A_PID= B_PID=
  $ cleanup () {
  >   for pid in $A_PID $B_PID; do
  >     /bin/kill -f "$pid" >/dev/null 2>&1 || :
  >     wait_for_pid_to_exit_with_timeout "$pid" 200 || return $?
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

Each RPC build must run in the workspace that received the request.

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
  $ (cd b && with_timeout_quiet dune rpc ping && shutdown_dune_quiet)
  $ wait_for_pid_to_exit_with_timeout "$B_PID" 200 && B_PID=
