An action plugin should shorten an absolute Unix socket address only if doing
so makes it shorter. This test inspects the address without opening a socket.

  $ probe="$PWD/action_plugin_where_probe.exe"
  $ export DUNE_DYNAMIC_RUN_ACTION_ID=test
  $ dir=.
  $ i=0
  $ while [ "$i" -lt 60 ]; do dir="$dir/d"; i=$((i + 1)); done
  $ mkdir -p "$dir"
  $ cd "$dir"

A short absolute address would become much longer if expressed relative to this
deeply nested directory.

  $ DUNE_RPC=unix:path=/server.sock "$probe"
  /server.sock

A long absolute address beneath the current directory is still shortened.

  $ DUNE_RPC="unix:path=$PWD/server.sock" "$probe"
  ./server.sock

An already-relative address is unchanged.

  $ DUNE_RPC=unix:path=../server.sock "$probe"
  ../server.sock
