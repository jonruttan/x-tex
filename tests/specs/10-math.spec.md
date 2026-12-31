# Math
# @weight 1

Formulas in paragraphs: math lists made boxes as TeX makes them.  The
fixtures are held to TeX as those of 02-dvi are.

## formulas

### without plain TeX: four families set by hand, scripts on scripts, fractions with and without a rule and with delimiters, operators with limits beside and above them, radicals, accents and their skew, \left and \right with delimiters built of pieces, \mathchoice, \vcenter, boxes in formulas, math glue and kerns, \nonscript, the words of a text family with their ligatures, \mathsurround, and a formula broken across lines

```tex
(def made (tex-dvi "tests/fixtures/math.tex" ()))
(def want (Bytes of-file "tests/fixtures/math.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (3148 #t)

### in plain TeX: roots, sums, integrals and limits, matrices, delimiters of every size, accents and wide accents, relations and arrows built of several characters, named functions, \bmod and \pmod, \choose, dots, \phantom and \smash, braces and arrows over and under formulas, \cases, primes, the marks of footnotes, \dotfill and the arrow and brace fills

```tex
(def made (tex-dvi "tests/fixtures/math-plain.tex" ()))
(def want (Bytes of-file "tests/fixtures/math-plain.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (5696 #t)
