# The DVI file
# @weight 1

x-tex writes the file TeX writes.  Each fixture's .dvi was made by Knuth's
TeX (tests/fixtures/mk.sh, `tex -ini`), and the input sets \year, \month,
\day and \time, so the file does not depend on the day it is made.

## a box shipped out

### letters, a ligature, a kern and two spaces in cmr10

```tex
(def made (tex-dvi "tests/fixtures/hello.tex" ()))
(def want (Bytes of-file "tests/fixtures/hello.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (192 #t)

## boxes in boxes

### two pages: nested boxes, an empty one, a font at twice its size, one loaded twice, a character by number, a group, a control space and the space after a capital

```tex
(def made (tex-dvi "tests/fixtures/boxes.tex" ()))
(def want (Bytes of-file "tests/fixtures/boxes.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (340 #t)
