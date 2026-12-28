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
  $ report=_build/default/.dune/coverage/lcov.info
  $ html=_build/default/.dune/coverage/index.html
  $ library_hits () {
  >   sed -n '/^SF:lib\/choose.ml$/,/^end_of_record$/p' "$1" | grep -E '^DA:(4|6|8),'
  > }

Ordinary builds and tests do not request coverage.

  $ export DUNE_CACHE_ROOT="$PWD/_cache"
  $ dune rules --deps >_ordinary
  $ grep -c '[.]coverage-default' _ordinary
  0
  [1]
  $ dune build @all @runtest
  $ test ! -e "$report"
  $ test ! -e _build/.coverage-default
  $ cp _build/default/bin/first.exe saved
  $ dune build @coverage --cache=enabled
  $ grep '^SF:' "$report"
  SF:bin/first.ml
  SF:bin/second.ml
  SF:lib/choose.ml
  $ library_hits "$report"
  DA:4,1
  DA:6,1
  DA:8,0
  $ grep -q '<code>lib/choose.ml</code>' "$html"
  $ dune build @coverage @runtest --cache=enabled
  $ cmp saved _build/default/bin/first.exe
  $ find _build -name 'dune-coverage-*'

Deleting the reports only rebuilds the report rule.

  $ cp "$report" first.info
  $ cp "$html" first.html
  $ rm "$report" "$html"
  $ DUNE_TRACE=cache dune build @coverage --cache=enabled
  $ dune trace cat | jq_dune -s '[ cacheMissesMatching("/(cram[.]out|first[.]exe|second[.]exe)$") ] | length'
  0
  $ cmp first.info "$report"
  $ cmp first.html "$html"

A directory chooses its own tests. The preparation rule also runs the
second executable, but its hits must not count. The two tests below
exercise both an anonymous action and a rule with targets.

  $ mkdir left right
  $ cat >left/dune <<'EOF'
  > (rule (action (with-stdout-to prep (run ../bin/second.exe))))
  > (rule (alias runtest) (deps prep)
  >  (action (ignore-stdout (run ../bin/first.exe))))
  > EOF
  $ cat >right/dune <<'EOF'
  > (rule (alias runtest)
  >  (action (with-stdout-to result (run ../bin/second.exe %{read:choice}))))
  > EOF
  $ printf 2 >right/choice
  $ dune build @left/coverage @right/coverage --cache=enabled
  $ left=_build/default/left/.dune/coverage/lcov.info
  $ right=_build/default/right/.dune/coverage/lcov.info
  $ grep '^SF:' "$left"
  SF:bin/first.ml
  SF:lib/choose.ml
  $ library_hits "$left"
  DA:4,1
  DA:6,0
  DA:8,0
  $ library_hits "$right"
  DA:4,0
  DA:6,1
  DA:8,0
  $ cmp first.info "$report"

Disabling a test drops its old hits. An input-only change replaces just
one test's coverage without relinking the executables.

  $ echo '(cram (enabled_if false))' >checks/dune
  $ dune build @coverage --cache=enabled
  $ cmp first.info "$report"
  $ printf 3 >right/choice
  $ DUNE_TRACE=cache dune build @coverage --cache=enabled
  $ dune trace cat | jq_dune -s '[ cacheMissesMatching("/(prep|first[.]exe|second[.]exe)$") ] | length'
  0
  $ library_hits "$report"
  DA:4,1
  DA:6,0
  DA:8,1

Restore the test results from the shared cache without workspace state.
Request the report file directly in a custom build directory too.

  $ mv _build _previous
  $ DUNE_TRACE=cache dune build @coverage --cache=enabled
  $ dune trace cat | jq_dune -s '[ cacheHitsMatching("/right/result$") ] | length'
  1
  $ cmp _previous/default/.dune/coverage/lcov.info "$report"
  $ dune build --build-dir=_custom _custom/default/.dune/coverage/lcov.info
  $ cmp "$report" _custom/default/.dune/coverage/lcov.info

In watch mode a test can change its coverage without changing its output.
The other test's cached hit on line 4 must survive both builds.

  $ cat >right/dune <<'EOF'
  > (rule (alias runtest) (action (ignore-stdout (run ../bin/second.exe %{read:choice}))))
  > EOF
  $ dune build -w @coverage > .#dune-output 2>&1 &
  $ DUNE_PID=$!
  $ wait_for_watch_build_summary 1
  $ library_hits "$report"
  DA:4,1
  DA:6,0
  DA:8,1
  $ printf 2 >right/choice
  $ wait_for_watch_build_summary 2
  $ library_hits "$report"
  DA:4,1
  DA:6,1
  DA:8,0
  $ kill -TERM "$DUNE_PID"
  $ wait "$DUNE_PID"
  [130]

An expect test contributes the execution that produced its output, and
a failing comparison still fails the coverage build.

  $ mkdir expected
  $ echo '(test (name check) (modes native) (enabled_if (= %{context_name} default)))' >expected/dune
  $ echo 'let () = print_endline "ok"' >expected/check.ml
  $ echo ok >expected/check.expected
  $ dune build @expected/coverage
  $ grep '^SF:' _build/default/expected/.dune/coverage/lcov.info
  SF:expected/check.ml
  $ echo different >expected/check.expected
  $ dune build @expected/coverage >log 2>&1
  [1]
  $ grep -q 'different' log

Inspection shows the test dependencies without running a failing test.

  $ dune rules --deps @expected/coverage >_rules
  $ grep -q 'runtest' _rules

A coverage build must not promote its instrumented executable on top of
an ordinary promoted file.

  $ mkdir promoted
  $ cat >promoted/dune <<'EOF'
  > (rule (mode promote) (action (copy ../bin/first.exe program)))
  > (rule (alias runtest) (action (ignore-stdout (run ./program))))
  > EOF
  $ dune build @promoted/runtest
  $ cp promoted/program plain
  $ dune build @promoted/coverage
  $ cmp plain promoted/program

An explicitly selected context has its own report. A package can also
depend on coverage via an ordinary recursive alias dependency.

  $ cat >dune-workspace <<'EOF'
  > (lang dune 3.20)
  > (context default)
  > (context (default (name other)))
  > EOF
  $ echo '(alias (name verify) (deps (alias_rec left/coverage)))' >dune
  $ dune build @_build/other/verify
  $ cmp _previous/default/left/.dune/coverage/lcov.info _build/other/left/.dune/coverage/lcov.info

Do not override an existing project alias or conflict with a .coverage file.

  $ mkdir custom
  $ cat >custom/dune <<'EOF'
  > (rule (alias coverage) (action (echo "custom alias")))
  > (rule (target .coverage) (action (write-file %{target} ok)))
  > EOF
  $ dune build _build/default/custom/.coverage
  $ dune build @_build/default/custom/coverage
  custom alias
