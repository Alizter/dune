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

The invalid absolute path currently makes the entire patches field disappear,
including its valid entry.

  $ mkpkg abs-patch <<EOF
  > patches: ["foo.patch" "/etc/passwd"]
  > build: [["echo" "build ran"]]
  > EOF
  $ mkdir -p $mock_packages/abs-patch/abs-patch.0.0.1/files
  $ write_wrong_to_right_patch $mock_packages/abs-patch/abs-patch.0.0.1/files/foo.patch
  $ solve abs-patch
  Solution for dune.lock:
  - abs-patch.0.0.1
  $ cat ${default_lock_dir}/abs-patch.0.0.1.pkg
  (version 0.0.1)
  
  (build
   (all_platforms ((action (run echo "build ran")))))

Root and escaping paths are also silently dropped.

  $ mkpkg root-patch <<EOF
  > patches: ["."]
  > EOF
  $ solve root-patch
  Solution for dune.lock:
  - root-patch.0.0.1

  $ mkpkg escaping-patch <<'EOF'
  > patches: ["..\\escape.patch"]
  > EOF
  $ solve escaping-patch
  Solution for dune.lock:
  - escaping-patch.0.0.1

Other path-bearing fields behave in the same way.

  $ mkpkg abs-subst <<EOF
  > substs: ["/invalid"]
  > EOF
  $ solve abs-subst
  Solution for dune.lock:
  - abs-subst.0.0.1

  $ mkpkg abs-extra-source <<EOF
  > extra-source "/invalid" { src: "https://example.com/a" }
  > EOF
  $ solve abs-extra-source
  Solution for dune.lock:
  - abs-extra-source.0.0.1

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
