Build the HTML and LaTeX documentation for each theory independently.

First we build the doc alias for the first theory
  $ dune build @A/doc
The first theory doc is built
  $ ls _build/default/A/A.html
  A.AA.aa.html
  A.AB.ab.html
  coqdoc.css
  index.html
  toc.html
Check that the second is not built
  $ ls _build/default/
  A
Reuse the compiled theory to check the LaTeX alias
  $ test ! -e _build/default/A/A.tex
  $ dune build @A/doc-latex
  $ ls _build/default/A/A.tex
  A.AA.aa.tex
  A.AB.ab.tex
  coqdoc.sty
Check that the second is still not built
  $ ls _build/default
  A

Clean before testing the second theory
  $ dune clean

For the second theory, build the LaTeX documentation from a clean build
directory, so both aliases are exercised with cold dependencies.
  $ dune build @B/doc-latex
Check that the first theory doc is not built
  $ ls _build/default/A
  AA
  AB
Check that the second theory doc is built
  $ ls _build/default/B/B.tex
  B.b.tex
  coqdoc.sty
Reuse the compiled theories to check the HTML alias
  $ test ! -e _build/default/B/B.html
  $ dune build @B/doc
Check that the first theory doc is still not built
  $ ls _build/default/A/
  AA
  AB
Check that the second theory doc is built
  $ ls _build/default/B/B.html
  B.b.html
  coqdoc.css
  index.html
  toc.html
