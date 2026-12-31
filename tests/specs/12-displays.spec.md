# Displays
# @weight 1

Formulas between $$, set on lines of their own in a paragraph.  The
fixtures are held to TeX as those of 02-dvi are, and each message is the
one TeX gives for the same input.

## displays

### without plain TeX: displays after a long line and after a short one, numbered at the right by \eqno and at the left by \leqno, a formula too wide for its number that shrinks and one that cannot, one wider than the line, displays in hanging and shaped paragraphs and in none, \halign as a display with \displayindent and \everydisplay, \vadjust in a display, and displays with nothing in them

```tex
(def made (tex-dvi "tests/fixtures/display.tex" ()))
(def want (Bytes of-file "tests/fixtures/display.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1844 #t)

### in plain TeX: \eqno and \leqno, \eqalign, \eqalignno, \leqalignno, \displaylines, \pmatrix, \bordermatrix, \cases, a display in the middle of a line, \biggl and \Biggl around sums, \atop under a sum, and a continued fraction

```tex
(def made (tex-dvi "tests/fixtures/display-plain.tex" ()))
(def want (Bytes of-file "tests/fixtures/display-plain.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (3384 #t)

## errors

### an alignment after a formula in a display and a formula after one, a display that one $ ends after an alignment, \par and vertical glue in a display, an equation number in a group and in another number, \halign in a group, \spacefactor, and a display its box ends

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\$=3 \\catcode`\\^=7 \\catcode`\\_=8 \\catcode`\\#=6 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\vbox{\\hsize=100pt a $$ b \\halign{#\\cr}$$}")
             (run "\\vbox{\\hsize=100pt a $$ \\halign{#\\cr} b $$}")
             (run "\\vbox{\\hsize=100pt a $$ \\halign{#\\cr}$ b}")
             (run "\\vbox{\\hsize=100pt a $$ b \\par}")
             (run "\\vbox{\\hsize=100pt a $$ b \\vskip 1pt $$}")
             (run "\\vbox{\\hsize=100pt a $$ {b \\eqno c}$$}")
             (run "\\vbox{\\hsize=100pt a $$ b \\eqno c \\leqno d$$}")
             (run "\\vbox{\\hsize=100pt a $$ {b \\halign{#\\cr}}$$}")
             (run "\\vbox{\\hsize=100pt a $$ \\spacefactor=1 $$}")
             (run "\\vbox{\\hsize=100pt a $$ b \\eqno c}")
             (run "\\vbox{\\hsize=100pt a $$ b }")))
```
---
    ("! Improper \\halign inside $$'s.\nl.1" "! Missing $$ inserted.\nl.1" "! Display math should end with $$.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! You can't use `\\eqno' in math mode.\nl.1" "! You can't use `\\leqno' in math mode.\nl.1" "! You can't use `\\halign' in math mode.\nl.1" "! You can't use `\\spacefactor' in display math mode.\nl.1" "! Extra }, or forgotten $.\nl.1" "! Extra }, or forgotten $.\nl.1")

### a display, and a display's number, that one $ ends

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\$=3 \\catcode`\\^=7 \\catcode`\\_=8 \\font\\rm=cmr10 \\font\\mi=cmmi10 \\font\\sy=cmsy10 \\font\\ex=cmex10 \\textfont0=\\rm \\scriptfont0=\\rm \\scriptscriptfont0=\\rm \\textfont1=\\mi \\scriptfont1=\\mi \\scriptscriptfont1=\\mi \\textfont2=\\sy \\scriptfont2=\\sy \\scriptscriptfont2=\\sy \\textfont3=\\ex \\scriptfont3=\\ex \\scriptscriptfont3=\\ex \\rm " text) ()))))
(write (list (run "\\vbox{\\hsize=100pt a $$ b $ c}")
             (run "\\vbox{\\hsize=100pt a $$ b \\eqno c $ d}")))
```
---
    ("! Display math should end with $$.\nl.1" "! Display math should end with $$.\nl.1")
