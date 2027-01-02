# Colour in a PDF file
# @weight 1

A `\special` that asks for a colour, in the words dvips reads, is obeyed
when the DVI file is made a PDF file.

## the words of a \special

### gray, rgb and cmyk have their numbers written as PDF's; a name is the inks dvips has for it, and is known by its case; spaces part the words

```tex
(import tex/colour special-colour)
(write (List map special-colour
  (list "color push gray 0.5" "color push rgb 1 0 .25" "color push cmyk 0 1. 0.125 0" "color push BurntOrange"
        " color  push   Red " "color push red" "color pop" "color White")))
```
---
    (('push . "0.5 g") ('push . "1 0 0.25 rg") ('push . "0 1 0.125 0 k") ('push . "0 0.51 1 0 k") ('push . "0 1 1 0 k") ('push) ('pop) ('set . "0 0 0 0 k"))

### hsb is red, green and blue: the hues a sixth of the circle apart at full strength, orange between the first two, and a colour half as strong and half as bright

```tex
(import tex/colour special-colour)
(write (List map (fn (_ s) (rest (special-colour (Str8 append "color push hsb " s))))
  (list "0 1 1" "0.5 1 1" "1 1 1" "0.25 1 1" "0.75 1 1" "0.125 1 1" "0.5 0.5 0.5" "0.3 0 1")))
```
---
    ("1 0 0 rg" "0 1 1 rg" "1 0 0 rg" "0.5 1 0 rg" "0.5 0 1 rg" "1 0.75 0 rg" "0.25 0.5 0.5 rg" "1 1 1 rg")

### a colour with a number too few or too many, over one, below nought or no number has no operator; words that are not of colour are none

```tex
(import tex/colour special-colour)
(write (List map special-colour
  (list "color push rgb 1 0" "color push gray 0 0" "color push gray 1.5" "color push gray -1" "color push gray ." "color push gray 0.1.2"
        "color push" "color" "colour push Red" "papersize=8in,10in" "")))
```
---
    (('push) ('push) ('push) ('push) ('push) ('push) ('push) () () () ())

## the pages

### pushes inside a push; a rule in the colour of its words; a pop too many; a colour not known, and a special of another kind; a colour that goes on over a page; and one that is set

`dvitype` has each page's line 455111 down, and its characters this far
across: a 0, b 327681, c 691771, the rule 983042, d 1310722, e 1674812 and
f after it; g 0, and h, i and j after it; k 0, l 345886, m 527931 and n
after it.  A change of colour ends an array, and the next begins at its
own place.  Blue, pushed on the second page, is popped after k on the
third.

```tex
(import x/codec/pdf)
(import x/core/doors str-byte-sub)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/colour.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def text
  (fn (_ page)
    ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r)))))
     (Pdf data f (Pdf lookup f page "Contents")))))
(write (List map text (Pdf pages f)))
```
---
    ("0.0000152017823785 0 0 0.0000152017823785 72 720 cm\nBT\n/F1 655360 Tf\n1 0 0 1 0 -455111 Tm [<61>] TJ\n1 0 0 rg\n1 0 0 1 327681 -455111 Tm [<62>] TJ\n0 1 0.5 0 k\n1 0 0 1 691771 -455111 Tm [<63>] TJ\nET\n983042 -455111 327680 327680 re f\n1 0 0 rg\nBT\n1 0 0 1 1310722 -455111 Tm [<64>] TJ\n0 g\n1 0 0 1 1674812 -455111 Tm [<6566>] TJ\nET\n" "0.0000152017823785 0 0 0.0000152017823785 72 720 cm\n1 1 0 0 k\nBT\n/F1 655360 Tf\n1 0 0 1 0 -455111 Tm [<6768696a>] TJ\nET\n" "0.0000152017823785 0 0 0.0000152017823785 72 720 cm\n1 1 0 0 k\nBT\n/F1 655360 Tf\n1 0 0 1 0 -455111 Tm [<6b>] TJ\n0 g\n1 0 0 1 345886 -455111 Tm [<6c>] TJ\n0 1 0 rg\n1 0 0 1 527931 -455111 Tm [<6d6e>] TJ\nET\n")
