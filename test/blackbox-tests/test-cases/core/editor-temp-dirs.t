Editor temporary filenames must not mask actual source directories.

  $ cat > dune-project <<EOF_PROJECT
  > (lang dune 3.25)
  > EOF_PROJECT
  $ mkdir 4913 '#fixtures#' normal old.swp 'old~' '.#old'
  $ for name in 4913 '#fixtures#' normal old.swp 'old~' '.#old'; do
  >   printf '(rule (alias runtest) (action (echo "%s\\n")))\n' "$name" > "$name/dune"
  > done
  $ dune runtest --display quiet | sort
  #fixtures#
  4913
  normal

Real temporary files are still ignored when expanding a source glob.

  $ mkdir files
  $ touch files/4913 'files/#fixtures#' files/ordinary
  $ cat > files/dune <<EOF_RULE
  > (rule (alias runtest) (deps (glob_files *)) (action (echo %{deps})))
  > EOF_RULE
  $ dune build @files/runtest --display quiet
  ./dune ./ordinary

A symlink to a real directory is also a source directory, even when its name
matches an editor temporary filename.

  $ mkdir symlinks
  $ mkdir outside
  $ printf '(rule (alias runtest) (action (echo linked)))\n' > outside/dune
  $ ln -s ../outside symlinks/4913
  $ dune build @symlinks/4913/runtest --display quiet
  linked
  $ rm symlinks/4913
  $ touch outside/ordinary
  $ ln -s ../outside/ordinary symlinks/4913
  $ cat > symlinks/dune <<EOF_RULE
  > (rule (alias runtest) (deps (glob_files *)) (action (echo %{deps})))
  > EOF_RULE
  $ dune build @symlinks/runtest --display quiet
  ./dune
