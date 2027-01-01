# \special
# @weight 1

Words left in the DVI file for the program that reads it.  The fixtures
are held to TeX as those of 02-dvi are.

## \special

### without plain TeX: in a vertical box and in a line, raised, empty, in leaders, in a register used twice and in an alignment; the words expanded when they are read, and a parameter character doubled; 256 characters and 257; \escapechar as it is when the box is written; and in a paragraph, beside glue and penalties, at the end of a line and at the start

```tex
(def made (tex-dvi "tests/fixtures/special.tex" ()))
(def want (Bytes of-file "tests/fixtures/special.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1512 #t)

### in plain TeX: before and after words that are hyphenated, in a formula, a display and its number, a footnote, \vadjust, the headline, at the top of a page, and in a box \vsplit cuts

```tex
(def made (tex-dvi "tests/fixtures/special-plain.tex" ()))
(def want (Bytes of-file "tests/fixtures/special-plain.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1488 #t)
