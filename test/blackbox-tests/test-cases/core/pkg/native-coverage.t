Coverage applies to the workspace test, even when it links a native library
built by a nested Dune invocation from the lock directory.

  $ make_lockdir
  $ make_named_package_project main 3.26 foo
  $ make_lockpkg foo <<EOF
  > (version 0.0.1)
  > (source (copy "$PWD/_foo"))
  > (dune)
  > EOF
  $ mkdir _foo
  $ (cd _foo && make_dune_project_with_package 3.26 foo)
  $ echo '(library (public_name foo))' > _foo/dune
  $ echo 'let message = "From the locked library"' > _foo/foo.ml

  $ mkdir src
  $ echo '(test (name main) (modes native) (libraries foo))' > src/dune
  $ echo 'let () = print_endline Foo.message' > src/main.ml
  $ dune runtest --coverage
  From the locked library

The report contains only the workspace source.

  $ grep '^SF:' _build-coverage/lcov.info
  SF:src/main.ml
  $ grep '^DA:' _build-coverage/lcov.info
  DA:1,1

The workspace compiler may itself come from the lock directory. Make its
ocamlopt identify itself when compiling with the coverage flags.

  $ mkdir locked && cd locked
  $ real_ocaml_bin=$(dirname "$(command -v ocamlc)")
  $ mkdir fake-compiler
  $ cat >fake-compiler/compiler <<EOF
  > #!/bin/sh
  > case "\$0 \$*" in
  >   *ocamlopt*" -S "*) echo "locked ocamlopt" >&2 ;;
  > esac
  > exec "$real_ocaml_bin/\$(basename "\$0")" "\$@"
  > EOF
  $ chmod +x fake-compiler/compiler
  $ make_fake_compiler_lockdir "ocamlc ocamlc.opt ocamldep ocamldep.opt ocamlopt ocamlopt.opt"
  $ make_named_package_project main 3.26 ocaml-base-compiler
  $ echo '(test (name test) (modes native))' > dune
  $ echo 'let () = print_endline "ok"' >test.ml
  $ dune runtest --coverage --sandbox=copy
  locked ocamlopt
  ok
  $ grep '^SF:' _build-coverage/lcov.info
  SF:test.ml
