Exercise the matrix of Rocq flags in the dune and dune-workspace env stanzas.
The four local flag settings live at the workspace project root and in three
separate project roots. Each workspace setting is tested in one build per
profile, rather than starting Dune four times per profile.

  $ cat > foo.v <<'EOF'
  > (* This will only compile with -type-in-type *)
  > Definition t := Type.
  > Definition false : t := t.
  > EOF

  $ make_rocq_project 3.21 0.11
  $ for dir in absent inherited no; do
  >   mkdir "$dir"
  >   cp dune-project foo.v "$dir/"
  >   printf '(rocq.theory (name %s))\n' "$dir" > "$dir/dune"
  > done
  $ echo '(env (unsound (rocq (flags :standard))))' >> inherited/dune
  $ echo '(env (unsound (rocq (flags))))' >> no/dune
  $ cat > dune <<'EOF'
  > (rocq.theory (name yes))
  > (env (unsound (rocq (flags -type-in-type))))
  > EOF

Workspace flags: absent.

  $ cat > dune-workspace <<'EOF'
  > (lang dune 3.21)
  > EOF

  $ dune build @all --error-reporting=deterministic
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in . absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done

  $ dune build @all --error-reporting=deterministic --profile unsound
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done
  $ test -f _build/default/foo.vo

Workspace flags: inherited.

  $ cat > dune-workspace <<'EOF'
  > (lang dune 3.21)
  > (env (unsound (rocq (flags :standard))))
  > EOF

  $ dune build @all --error-reporting=deterministic
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in . absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done

  $ dune build @all --error-reporting=deterministic --profile unsound
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done
  $ test -f _build/default/foo.vo

Workspace flags: no.

  $ cat > dune-workspace <<'EOF'
  > (lang dune 3.21)
  > (env (unsound (rocq (flags))))
  > EOF

  $ dune build @all --error-reporting=deterministic
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in . absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done

  $ dune build @all --error-reporting=deterministic --profile unsound
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done
  $ test -f _build/default/foo.vo

Workspace flags: yes.

  $ cat > dune-workspace <<'EOF'
  > (lang dune 3.21)
  > (env (unsound (rocq (flags -type-in-type))))
  > EOF

  $ dune build @all --error-reporting=deterministic
  File "./absent/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./inherited/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ for dir in . absent inherited no; do test ! -f _build/default/"$dir"/foo.vo || exit 1; done

  $ dune build @all --error-reporting=deterministic --profile unsound
  File "./no/foo.v", line 3, characters 24-25:
  Error:
  The term "t" has type "Type" while it is expected to have type 
  "t" (universe inconsistency: Cannot enforce t.u0 < t.u0 because t.u0 = t.u0).
  
  [1]
  $ test ! -f _build/default/no/foo.vo
  $ for dir in . absent inherited; do test -f _build/default/"$dir"/foo.vo || exit 1; done
