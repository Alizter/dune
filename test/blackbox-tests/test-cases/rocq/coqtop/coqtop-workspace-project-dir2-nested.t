Run "dune rocq top" from the "project/coq_dir2/dir2" directory.
The workspace contains a second project under "project".

  $ cd coqtop-workspace-fixture
  $ unset INSIDE_DUNE
  $ . ./util.sh

  $ cd project/coq_dir2/dir2

  $ coqtop_test ../../../file1.v
  $ coqtop_test ../../../coq_dir1/file2.v
  $ coqtop_test ../../../coq_dir1/dir1/file3.v
  $ coqtop_test ../../../project/file4.v
  $ coqtop_test ../../../project/coq_dir2/file5.v
  $ coqtop_test ../../../project/coq_dir2/dir2/file6.v

  $ coqtop_test ../../file4.v
  $ coqtop_test ../../coq_dir2/file5.v
  $ coqtop_test ../../coq_dir2/dir2/file6.v
  $ coqtop_test ../file5.v
  $ coqtop_test ../dir2/file6.v
  $ coqtop_test file6.v
