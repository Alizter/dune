Cram path rewriting should work with the shell and native Windows spellings
of a path, including mixed separators and escaped backslashes.

See https://github.com/ocaml/dune/issues/4017
and https://github.com/ocaml/dune/issues/4018
and https://github.com/ocaml/dune/issues/10176

  $ make_dune_project 3.23

A drive letter colon in a map supplied by the test must be escaped according
to the BUILD_PATH_PREFIX_MAP specification, as must '%' and '='.

  $ cat >t1.t <<'TEST'
  >   $ native_root=$(cygpath -m /)
  >   $ encoded=$(printf '%s' "$native_root" | sed -e 's/%/%#/g' -e 's/=/%+/g' -e 's/:/%./g')
  >   $ export BUILD_PATH_PREFIX_MAP="/NATIVEPATH=$encoded:$BUILD_PATH_PREFIX_MAP"
  >   $ printf '%s/something\n' "$native_root"
  >   /NATIVEPATH/something
  > TEST
  $ dune runtest t1.t

The test root and temporary directory have both native and shell spellings.

  $ mkdir t2.t
  $ cat >t2.t/run.t <<'TEST'
  >   $ pwd -P
  >   $TESTCASE_ROOT
  >   $ native=$(cygpath -w "$PWD")
  >   $ printf '%s\\file.ml\n' "$native"
  >   $TESTCASE_ROOT/file.ml
  >   $ printf '%s/file.ml\n' "$(cygpath -m "$PWD")"
  >   $TESTCASE_ROOT/file.ml
  >   $ mixed=$(printf '%s' "$native" | sed 's/\\/\//')
  >   $ printf '%s/file.ml\n' "$mixed"
  >   $TESTCASE_ROOT/file.ml
  >   $ escaped=$(printf '%s' "$native" | sed 's/\\/\\\\/g')
  >   $ printf '{"file": "%s\\\\file.ml"}\n' "$escaped"
  >   {"file": "$TESTCASE_ROOT/file.ml"}
  >   $ printf '%s/file and %s/other\n' "$native" "$PWD"
  >   $TESTCASE_ROOT/file and $TESTCASE_ROOT/other
  >   $ cygpath -u "$TEMP"
  >   $TMPDIR
  >   $ cygpath -w "$TEMP"
  >   $TMPDIR
  > TEST
  $ dune runtest t2.t

Native Windows sources supplied by the test are matched independently of
the drive letter's case, the separator spelling and extended path syntax.
The longest match still respects map precedence.

  $ cat >t3.t <<'TEST'
  >   $ export BUILD_PATH_PREFIX_MAP='LOW=C%./fake path/child:ROOT=C%./fake path:EXT=//?/C%./other path:UNC=//server/share:'"$BUILD_PATH_PREFIX_MAP"
  >   $ printf '%s\n' 'c:\fake path\child\file' 'C:\\fake path\\file' '\\?\C:\other path\file' '\\\\?\\C:\\other path\\file' '\\server\share\file' '\\\\server\\share\\file' 'arbitrary\backslash'
  >   ROOT/child/file
  >   ROOT/file
  >   EXT/file
  >   EXT/file
  >   UNC/file
  >   UNC/file
  >   arbitrary\backslash
  > TEST
  $ dune runtest t3.t

A malformed user-supplied map should fail cleanly rather than report an
internal Dune error.

  $ cat >bad.t <<'TEST'
  >   $ export BUILD_PATH_PREFIX_MAP=":/NOEQUALS"
  >   $ echo ok
  >   ok
  > TEST
  $ dune runtest bad.t > bad.out 2>&1
  [1]
  $ grep -c "Invalid BUILD_PATH_PREFIX_MAP" bad.out
  1
  $ grep -ci "internal error" bad.out
  0
  [1]
