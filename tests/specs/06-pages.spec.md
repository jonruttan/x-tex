# Pages
# @weight 1

What is set on the page itself, outside any box, is cut into pages by
TeX's page builder and given to the output routine.  The fixtures are held
to TeX as those of 02-dvi are.

## the page builder

### a document in plain TeX, set on pages by plain's output routine: \vsize and \hsize, \headline and \footline, \folio and a \pageno below zero, \nopagenumbers, \eject, \break, \vfill, \supereject, \raggedbottom, \topskip and \maxdepth, \vglue, a rule, kerns and penalties between paragraphs, a box moved right, \pagegoal and its kin read and set, \outputpenalty, \deadcycles, and \lastpenalty, \lastkern and \lastskip when nothing waits

```tex
(def made (tex-dvi "tests/fixtures/pages.tex" ()))
(def want (Bytes of-file "tests/fixtures/pages.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (16196 #t)

### output routines without plain TeX: no routine, and pages shipped as they are; a routine that boxes the page; one that puts the page back to be cut shorter, and leaves a box of its own; one that drops the page and ships nothing; a paragraph on the page; a break at a kern, one forbidden, and a rule; \end with a page begun

```tex
(def made (tex-dvi "tests/fixtures/output.tex" ()))
(def want (Bytes of-file "tests/fixtures/output.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (3800 #t)
