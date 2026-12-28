An install file entry may name a destination outside its section's directory
for the package, as opam allows. A dependent finds the file where it was
installed.

  $ make_lockdir
  $ make_lockpkg escape <<'EOF2'
  > (version 1.0)
  > (build
  >  (progn
  >   (write-file META meta)
  >   (write-file escape.install "lib: [ \"META\" \"META\" {\"../other/META\"} ]")))
  > EOF2
  $ make_lockpkg consumer <<'EOF2'
  > (version 1.0)
  > (depends escape)
  > (build (run cat %{pkg:escape:lib}/../other/META))
  > EOF2
  $ build_pkg consumer
  meta

A destination outside the entire installation cannot be recorded relative
to the package prefix.

  $ make_lockpkg outside <<'EOF'
  > (version 1)
  > (build
  >  (progn
  >   (write-file tool contents)
  >   (write-file outside.install "bin: [ \"tool\" {\"../../tool\"} ]")))
  > EOF
  $ build_pkg outside > log 2>&1
  [1]
  $ tr '\n' ' ' < log | grep -o 'outside the package prefix'
  outside the package prefix
