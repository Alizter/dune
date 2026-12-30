This test checks that the patches field of an opam file is correctly translated into the
appropriate build step.

  $ mkrepo

Make a package with a patch
  $ mkpkg with-patch <<EOF
  > patches: ["foo.patch"]
  > build: ["cat" "foo.ml"]
  > EOF

  $ mkdir -p $mock_packages/with-patch/with-patch.0.0.1/files
  $ write_wrong_to_right_patch $mock_packages/with-patch/with-patch.0.0.1/files/foo.patch

  $ solve with-patch
  Solution for dune.lock:
  - with-patch.0.0.1
  $ append_to_lockpkg with-patch.0.0.1 <<EOF
  > (source (copy $PWD/source))
  > EOF

The lockfile should contain the patch action. 

  $ cat ${default_lock_dir}/with-patch.0.0.1.pkg
  (version 0.0.1)
  
  (build
   (all_platforms ((action (progn (patch foo.patch) (run cat foo.ml))))))
  (source (copy $TESTCASE_ROOT/source))

  $ mkdir source
  $ cat > source/foo.ml <<EOF
  > This is wrong
  > EOF

  $ build_pkg with-patch 
  This is right

Absolute patch paths in opam files and extra_sources paths in lockfiles should
be rejected cleanly instead of crashing:

Reject the invalid absolute path rather than dropping the entire patches field,
including its valid entry.

  $ mkpkg abs-patch <<EOF
  > patches: ["foo.patch" "/etc/passwd"]
  > build: [["echo" "build ran"]]
  > EOF
  $ mkdir -p $mock_packages/abs-patch/abs-patch.0.0.1/files
  $ write_wrong_to_right_patch $mock_packages/abs-patch/abs-patch.0.0.1/files/foo.patch
  $ solve abs-patch
  File "$TESTCASE_ROOT/mock-opam-repository/packages/abs-patch/abs-patch.0.0.1/opam", line 2, characters 9-36:
  2 | patches: ["foo.patch" "/etc/passwd"]
               ^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid opam field "patches": path must be relative
  [1]
  $ test ! -e ${default_lock_dir}/abs-patch.0.0.1.pkg

Reject root and escaping paths as well.

  $ mkpkg root-patch <<EOF
  > patches: ["."]
  > EOF
  $ solve root-patch
  File "$TESTCASE_ROOT/mock-opam-repository/packages/root-patch/root-patch.0.0.1/opam", line 2, characters 9-14:
  2 | patches: ["."]
               ^^^^^
  Error: Invalid opam field "patches": path must not be empty or root
  [1]

  $ mkpkg escaping-patch <<'EOF'
  > patches: ["..\\escape.patch"]
  > EOF
  $ solve escaping-patch
  File "$TESTCASE_ROOT/mock-opam-repository/packages/escaping-patch/escaping-patch.0.0.1/opam", line 2, characters 9-29:
  2 | patches: ["..\\escape.patch"]
               ^^^^^^^^^^^^^^^^^^^^
  Error: Invalid opam field "patches": path escapes source directory
  [1]

The same applies to substitutions and extra sources.

  $ mkpkg abs-subst <<EOF
  > substs: ["/invalid"]
  > EOF
  $ solve abs-subst
  File "$TESTCASE_ROOT/mock-opam-repository/packages/abs-subst/abs-subst.0.0.1/opam", line 2, characters 8-20:
  2 | substs: ["/invalid"]
              ^^^^^^^^^^^^
  Error: Invalid opam field "substs": path must be relative
  [1]

  $ mkpkg abs-extra-source <<EOF
  > extra-source "/invalid" { src: "https://example.com/a" }
  > EOF
  $ solve abs-extra-source
  File "$TESTCASE_ROOT/mock-opam-repository/packages/abs-extra-source/abs-extra-source.0.0.1/opam", line 2, characters 0-56:
  2 | extra-source "/invalid" { src: "https://example.com/a" }
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid opam field "extra-source": path must be relative
  [1]

The parser also records errors for malformed filters; those are a separate issue.

  $ mkpkg malformed-filter <<EOF
  > patches: ["foo.patch" { ["bad"] }]
  > EOF
  $ solve malformed-filter
  Solution for dune.lock:
  - malformed-filter.0.0.1

Unselected malformed packages do not prevent locking the valid package.

  $ solve with-patch
  Solution for dune.lock:
  - with-patch.0.0.1

  $ rm -rf ${default_lock_dir}
  $ make_lockdir
  $ make_lockpkg abs-extra <<EOF
  > (version 0.0.1)
  > (extra_sources
  >  ("/etc/passwd"
  >   (fetch (url http://example.com/a))))
  > EOF
  $ dune describe pkg lock 2>&1 | grep -E 'Internal error|Local.relative|Error:'
  Error: Path "/etc/passwd" must be relative
  [1]
