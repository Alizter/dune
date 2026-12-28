Native coverage requires no instrumentation stanzas. Two executables share
a library. The third branch must still appear in the denominator.

  $ make_dune_project 3.20
  $ mkdir lib bin checks
  $ echo '(library (name choose))' > lib/dune
  $ cat >lib/choose.ml <<'EOF'
  > let show x =
  >   match x with
  >   | 1 ->
  >     print_endline "one"
  >   | 2 ->
  >     print_endline "two"
  >   | _ ->
  >     print_endline "unused"
  > EOF
  $ cat >bin/dune <<'EOF'
  > (executables (names first second) (libraries choose))
  > EOF
  $ cat >bin/first.ml <<'EOF'
  > let () =
  >   Choose.show 1;
  >   if Array.length Sys.argv > 1 then
  >     if Sys.file_exists "first.ml" then exit 7 else exit 8
  > EOF
  $ cat >bin/second.ml <<'EOF'
  > let () =
  >   Choose.show (if Array.length Sys.argv = 1 then 2 else int_of_string Sys.argv.(1))
  > EOF
  $ echo '(cram (deps ../bin/first.exe ../bin/second.exe))' >checks/dune
  $ cat >checks/pair.t <<'EOF'
  >   $ ../bin/first.exe
  >   one
  >   $ ../bin/second.exe
  >   two
  > EOF
  $ report=_build-coverage/lcov.info
  $ library_hits () {
  >   sed -n '/^SF:lib\/choose.ml$/,/^end_of_record$/p' "$1" | grep -E '^DA:(4|6|8),'
  > }

An ordinary test run can precede and follow coverage unchanged.

  $ dune runtest
  $ test ! -e "$report"
  $ cp _build/default/bin/first.exe saved
  $ dune runtest --coverage
  $ grep '^SF:' "$report"
  SF:bin/first.ml
  SF:bin/second.ml
  SF:lib/choose.ml
  $ library_hits "$report"
  DA:4,1
  DA:6,1
  DA:8,0
  $ cmp saved _build/default/bin/first.exe

Regenerate the report from warm caches without relinking or rerunning
the cram action. No coverage files should appear in test directories.

  $ cp "$report" first.info
  $ export DUNE_CACHE_ROOT="$PWD/_cache"
  $ dune build --coverage --cache=enabled @runtest
  $ cmp first.info "$report"
  $ rm "$report"
  $ DUNE_TRACE=cache dune build --coverage --cache=enabled @runtest
  $ dune trace cat --trace-file _build-coverage/trace.csexp \
  >   | jq_dune -s '[ .[] | cacheMisses ] | length'
  0
  $ cmp first.info "$report"
  $ find _build-coverage/default -name 'dune-coverage-*'

Each exec starts a new measurement. An explicit build directory takes
precedence, and the program keeps its working directory.

  $ (cd bin && dune exec --root .. --coverage ./bin/first.exe -- check-cwd)
  one
  [7]
  $ library_hits "$report"
  DA:4,1
  DA:6,0
  DA:8,0
  $ dune exec --coverage --build-dir=_custom ./bin/second.exe
  two
  $ library_hits _custom/lcov.info
  DA:4,0
  DA:6,1
  DA:8,0

Running a previously measured executable in an ordinary action must not
inject invalid events into the trace.

  $ cp _build-coverage/default/bin/first.exe previous
  $ cat >dune <<'EOF'
  > (rule (alias previous) (deps previous) (action (run ./previous)))
  > (rule (alias fail) (action (bash "exit 1")))
  > EOF
  $ dune build @previous
  one

Switching modes in the same build directory must distinguish the two
actions even when the input executable is byte-for-byte identical.

  $ mv lib/choose.ml _saved.ml
  $ dune build --coverage --build-dir=_build @previous
  one
  $ grep '^SF:' _build/lcov.info
  SF:bin/first.ml

A cached action knows all of its debug locations. Bringing back a missing
source makes those lines reportable without rerunning the action.

  $ mv _saved.ml lib/choose.ml
  $ dune build --coverage --build-dir=_build @previous
  $ library_hits _build/lcov.info
  DA:4,1
  DA:6,0
  DA:8,0

Only actions reached by this build contribute to the report. Selecting
the first target alone must drop both the second source and its hits.

  $ cat >>dune <<'EOF'
  > (rule (action (with-stdout-to left (run ./bin/first.exe))))
  > (rule (action (with-stdout-to right (run ./bin/second.exe %{read:choice}))))
  > EOF
  $ printf 2 >choice
  $ dune build --coverage --cache=enabled left right
  $ cmp first.info "$report"
  $ dune build --coverage --cache=enabled left
  $ grep '^SF:' "$report"
  SF:bin/first.ml
  SF:lib/choose.ml
  $ library_hits "$report"
  DA:4,1
  DA:6,0
  DA:8,0

Restore the target and its coverage from the shared cache with no
workspace-local state.

  $ mv _build-coverage _previous
  $ DUNE_TRACE=cache dune build --coverage --cache=enabled left
  $ dune trace cat --trace-file _build-coverage/trace.csexp \
  >   | jq_dune -s '[ cacheHitsMatching("/left$") ] | length'
  1
  $ cat _build-coverage/default/left
  one
  $ cmp _previous/lcov.info "$report"

Changing only a test input replaces the affected action's hits. The other
action and both executables stay cached.

  $ dune build --coverage --cache=enabled left right
  $ cmp first.info "$report"
  $ printf 3 >choice
  $ DUNE_TRACE=cache dune build --coverage --cache=enabled left right
  $ dune trace cat --trace-file _build-coverage/trace.csexp \
  >   | jq_dune -s '[ cacheMissesMatching("/(left|first[.]exe|second[.]exe)$") ] | length'
  0
  $ library_hits "$report"
  DA:4,1
  DA:6,0
  DA:8,1

Neither a failed build nor a successful build without executions can
leave a stale report behind.

  $ dune build --coverage @fail 2> /dev/null
  [1]
  $ test ! -e "$report"
  $ dune build --coverage bin/first.exe
  Error: No native OCaml coverage collected. Run a target that executes
  workspace code.
  [1]
  $ test ! -e "$report"

Reject incompatible modes before starting a build.

  $ dune exec --coverage --no-build ./bin/first.exe
  Error: --coverage requires rebuilding the executable.
  [1]
  $ dune runtest --coverage --watch
  Error: --coverage is incompatible with watch mode.
  [1]
