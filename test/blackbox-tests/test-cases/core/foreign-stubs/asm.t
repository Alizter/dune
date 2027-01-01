Here we test the assembly language rules for stubs and foreign libraries.

  $ cat > dune-project <<EOF
  > (lang dune 3.26)
  > (generate_compile_commands true)
  > EOF

We build an archive from an assembly file, without mixed-language declarations
or language inference.

  $ cat > dune <<EOF
  > (foreign_library
  >  (names hello)
  >  (language asm)
  >  (archive_name mylib))
  > EOF

We add a rule for building the assembly file. This will not interfere with our archive.
  $ cat >> dune <<EOF
  > (rule
  >  (enabled_if
  >   (<> %{system} "win32"))
  >  (target hello.s)
  >  (deps
  >   (sandbox always)
  >   hello.c)
  >  (action
  >   (progn
  >    (run %{ocaml-config:c_compiler} -S hello.c))))
  > 
  > (rule
  >  (enabled_if
  >   (= %{system} "win32"))
  >  (target hello.asm)
  >  (deps
  >   (sandbox always)
  >   hello.c)
  >  (action
  >   (progn
  >    (run %{ocaml-config:c_compiler} /FA hello.c))))
  > EOF

Here is the C file we will turn into assembly.
  $ cat > hello.c <<EOF
  > char *message() { return "Hello, world!\n"; };
  > EOF

Generating the compilation database does not build the assembly source or object.

  $ dune build compile_commands.json
  $ jq -c 'map(.file)' compile_commands.json
  ["hello.s"]
  $ test ! -e _build/default/hello.s
  $ test ! -e _build/default/hello.o

We can build the archive and capture the assembler arguments.

  $ dune build libmylib.a
  $ dune trace cat | jq '
  > include "dune";
  > processes | select(.args | targets | any(endswith("/hello.o")))
  > | .args.process_args' > assembler_args.json

We test that the contents of the archive contain our message.
  $ nm _build/default/libmylib.a | grep message > /dev/null

Compare the database arguments with the actual assembler invocation.

  $ dune build @check
  $ jq -s '.[0] == (.[1][0].arguments[1:])' \
  >   assembler_args.json compile_commands.json
  true

Sources in subdirectories are relative to the recorded compilation directory.

  $ mkdir -p nested/src
  $ cp dune-project nested/
  $ cat > nested/dune <<'EOF'
  > (include_subdirs unqualified)
  > (foreign_library
  >  (archive_name nested)
  >  (language asm)
  >  (names part))
  > EOF
  $ touch nested/src/part.S
  $ (cd nested && dune build compile_commands.json)
  $ jq -c '.[] | .directory, .file, .arguments[1:]' nested/compile_commands.json
  "$TESTCASE_ROOT/nested/_build/default"
  "src/part.S"
  ["-c","-o","part.o","src/part.S"]
  $ test ! -e nested/_build/default/part.o

Assembly flags support ordered-set includes and variable expansion.
C/C++ flags do not leak into assembly compilation.

  $ mkdir flags
  $ cd flags
  $ cp ../dune-project .
  $ cat > flags.S <<'EOF'
  > #ifndef ASM_FLAG
  > #error assembly flags were ignored
  > #elif ASM_VALUE != 42
  > #error incorrect assembly flag value
  > #endif
  > #if defined(C_ONLY) || defined(CXX_ONLY)
  > #error C/C++ flags leaked into assembly compilation
  > #endif
  > EOF
  $ cat > dune <<'EOF'
  > (env
  >  (_
  >   (c_flags -DC_ONLY)
  >   (cxx_flags -DCXX_ONLY)))
  > (rule
  >  (target asm_flags.sexp)
  >  (action (write-file %{target} "(-DASM_FLAG)")))
  > (foreign_library
  >  (archive_name flags)
  >  (language asm)
  >  (names flags)
  >  (flags :standard (:include asm_flags.sexp)
  >   -DASM_VALUE=%{env:ASM_VALUE=42}))
  > EOF
  $ dune build compile_commands.json
  $ jq -c 'map(.arguments[1:])' compile_commands.json
  [["-c","-o","flags.o","-DASM_FLAG","-DASM_VALUE=42","flags.S"]]
  $ test ! -e _build/default/flags.o
  $ dune build flags.o

The same flags field works for assembly stubs.

  $ cat > dune <<'EOF'
  > (env
  >  (_
  >   (c_flags -DC_ONLY)
  >   (cxx_flags -DCXX_ONLY)))
  > (rule
  >  (target asm_flags.sexp)
  >  (action (write-file %{target} "(-DASM_FLAG)")))
  > (executable
  >  (name main)
  >  (foreign_stubs
  >   (language asm)
  >   (names flags)
  >   (flags :standard (:include asm_flags.sexp)
  >    -DASM_VALUE=%{env:ASM_VALUE=42})))
  > EOF
  $ touch main.ml
  $ dune build flags.o
  $ cd ..

The assembly language is versioned.

  $ make_dune_project 3.25
  $ dune build
  File "dune", line 3, characters 11-14:
  3 |  (language asm)
                 ^^^
  Error: 'asm' is only available since version 3.26 of the dune language.
  Please update your dune-project file to have (lang dune 3.26).
  [1]

Use a mock MSVC toolchain to check assembler selection on any host. The mock
compilers write their arguments to the object file instead of assembling it.
Dune must invoke ml64 with MASM options, not the C compiler.

  $ mkdir msvc
  $ cd msvc
  $ make_dune_project 3.26
  $ echo '(generate_compile_commands true)' >> dune-project
  $ actual_ocamlc=$(command -v ocamlc)
  $ cat > ocamlc-msvc <<EOF
  > #!/bin/sh
  > if [ "\$1" = "-config" ]; then
  >   "$actual_ocamlc" -config | sed \
  >     -e 's/^ccomp_type:.*/ccomp_type: msvc/' \
  >     -e 's/^architecture:.*/architecture: amd64/' \
  >     -e 's/^os_type:.*/os_type: Win32/' \
  >     -e 's/^system:.*/system: win64/' \
  >     -e 's/^ext_obj:.*/ext_obj: .obj/' \
  >     -e 's|^c_compiler:.*|c_compiler: $PWD/c-compiler|'
  > else
  >   exec "$actual_ocamlc" "\$@"
  > fi
  > EOF
  $ cat > findlib.conf <<EOF
  > path=""
  > ocamlc="$PWD/ocamlc-msvc"
  > EOF
  $ cat > c-compiler <<'EOF'
  > #!/bin/sh
  > case "$1" in
  >   -c) output=$3 ;;
  >   /nologo) output=${3#/Fo} ;;
  >   *) exit 1 ;;
  > esac
  > printf '%s\n' "$(basename "$0")" "$@" > "$output"
  > EOF
  $ cp c-compiler ml64
  $ chmod +x ocamlc-msvc c-compiler ml64
  $ unset OCAMLFIND_TOOLCHAIN
  $ export OCAMLFIND_CONF="$PWD/findlib.conf"
  $ export PATH="$PWD:$PATH"
  $ cat > dune <<'EOF'
  > (foreign_library
  >  (archive_name msvc)
  >  (language asm)
  >  (names "hello world")
  >  (flags :standard "/DASM_TEXT=hello world"))
  > EOF
  $ touch 'hello world.asm'
  $ dune build compile_commands.json
  $ jq -c '.[] | .file, .arguments' compile_commands.json
  "hello world.asm"
  ["$TESTCASE_ROOT/msvc/ml64","/nologo","/quiet","/Fohello world.obj","/DASM_TEXT=hello world","/c","hello world.asm"]
  $ test ! -e '_build/default/hello world.obj'
  $ dune build '"hello world.obj"'
  $ cat '_build/default/hello world.obj'
  ml64
  /nologo
  /quiet
  /Fohello world.obj
  /DASM_TEXT=hello world
  /c
  hello world.asm

The database should use the same local assembler as the build, not the one
on the editor's PATH.

  $ cp dune dune.orig
  $ echo '(env (_ (binaries (c-compiler as ml64))))' >> dune
  $ dune build compile_commands.json
  $ jq -r '.[0].arguments[0]' compile_commands.json
  $TESTCASE_ROOT/msvc/_build/default/.bin/ml64
  $ mv dune.orig dune

MinGW still uses the C compiler driver, despite targeting Windows.

  $ sed \
  >   -e 's/ccomp_type: msvc/ccomp_type: cc/' \
  >   -e 's/system: win64/system: mingw64/' \
  >   -e 's/ext_obj: .obj/ext_obj: .o/' \
  >   ocamlc-msvc > ocamlc-mingw
  $ chmod +x ocamlc-mingw
  $ sed 's/ocamlc-msvc/ocamlc-mingw/' findlib.conf > mingw.conf
  $ export OCAMLFIND_CONF="$PWD/mingw.conf"
  $ mv 'hello world.asm' 'hello world.S'
  $ sed 's|/DASM_TEXT|-DASM_TEXT|' dune > dune.mingw
  $ mv dune.mingw dune
  $ dune build compile_commands.json
  $ jq -c '.[] | .file, .arguments' compile_commands.json
  "hello world.S"
  ["$TESTCASE_ROOT/msvc/c-compiler","-c","-o","hello world.o","-DASM_TEXT=hello world","hello world.S"]
  $ test ! -e '_build/default/hello world.o'
  $ dune build '"hello world.o"'
  $ cat '_build/default/hello world.o'
  c-compiler
  -c
  -o
  hello world.o
  -DASM_TEXT=hello world
  hello world.S

Do not silently assemble for x86-64 when targeting a different architecture.

  $ sed 's/architecture: amd64/architecture: arm64/' ocamlc-msvc > ocamlc-arm
  $ chmod +x ocamlc-arm
  $ sed 's/ocamlc-msvc/ocamlc-arm/' findlib.conf > arm.conf
  $ export OCAMLFIND_CONF="$PWD/arm.conf"
  $ dune build '"hello world.obj"'
  File "dune", line 4, characters 8-21:
  4 |  (names "hello world")
              ^^^^^^^^^^^^^
  Error: MSVC assembly requires x86-64, not arm64.
  [1]
