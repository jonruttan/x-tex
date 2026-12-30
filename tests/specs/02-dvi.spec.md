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

## macros

### definitions with and without delimiters, \edef, \let, \futurelet, registers, \csname, \expandafter, \number, \romannumeral, \string, \the, every conditional that needs no dimension, groups, and a macro that calls itself last

```tex
(def made (tex-dvi "tests/fixtures/macros.tex" ()))
(def want (Bytes of-file "tests/fixtures/macros.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (364 #t)

### nine parameters, delimiters that are a space and \par, braces kept and taken off, \outer, an active character, \escapechar, the null control sequence, a \csname that ends with its group, \globaldefs, \sfcode, numbers in every radix, and a loop of 2500 turns

```tex
(def made (tex-dvi "tests/fixtures/expand.tex" ()))
(def want (Bytes of-file "tests/fixtures/expand.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (432 #t)

## dimensions and glue

### every unit, true units under a magnification, \dimen and \skip and their arithmetic, the parameters, \the of them, \ifdim, \kern, \hskip and its relatives, \spaceskip, \font at a size, and boxes set to a width and spread by one, with their glue stretched, shrunk, infinite of each order, overfull, and stretched by sums past what 32 bits hold

```tex
(def made (tex-dvi "tests/fixtures/dimens.tex" ()))
(def want (Bytes of-file "tests/fixtures/dimens.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1912 #t)

## files and token lists

### \input of a file beside the input, one inside another, a name with and without an ending, an empty file, \endinput, a file read with no \endlinechar, \toks and \toksdef, the token list parameters, \the of them inside \edef, and \everyhbox

```tex
(def made (tex-dvi "tests/fixtures/input.tex" ()))
(def want (Bytes of-file "tests/fixtures/input.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1052 #t)

## vertical boxes and rules

### \vbox and \vtop, to a height and spread by one, \baselineskip, \lineskip and \lineskiplimit between their boxes, \prevdepth, \boxmaxdepth, \vskip and its relatives, \hrule and \vrule named and running, \raise, \lower, \moveleft and \moveright, \setbox in and out of a group, \box, \copy, \wd, \ht and \dp, the box tests, \unhbox and \unvbox and their copies, \everyvbox, \hoffset and \voffset, and a register shipped as a page

```tex
(def made (tex-dvi "tests/fixtures/vbox.tex" ()))
(def want (Bytes of-file "tests/fixtures/vbox.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (3004 #t)

## plain TeX

### plain.tex read whole, then boxes built with its macros: its fonts and \/, \TeX, \line and its kin, \strut, the skips, \newcount and its kin, \newif, \loop, \magnification, the rule on a box too full, \badness, \uppercase and \lowercase, \afterassignment, \aftergroup, \futurelet, \penalty, \unskip, \unkern, \unpenalty and what \lastskip, \lastkern, \lastpenalty and \lastbox find, \fontdimen, \hyphenchar, \skewchar, \fontname, a font's identifier from \the, the math families' fonts, the code tables, math glue, \indent, \ignorespaces, \inputlineno, \phantom, \smash, \vglue, \openup and \obeyspaces

```tex
(def made (tex-dvi "tests/fixtures/plainuse.tex" ()))
(def want (Bytes of-file "tests/fixtures/plainuse.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (2360 #t)

## paragraphs

### a paragraph in a \vbox broken into lines: \hsize, \parindent, \noindent, \parskip, \parfillskip, \leftskip and \rightskip, \pretolerance, \tolerance and \emergencystretch, lines too full and too empty, \hangindent and \hangafter, \parshape, \looseness, \prevgraf, \everypar, breaks at glue, at a kern, at a penalty, after a hyphen and a dash, at \- and at \discretionary, a break forced and one forbidden, a paragraph ended by \vskip, by \hrule and by the box, an empty paragraph, a paragraph begun by a character, by \char, by \vrule, by \unhbox, by \indent and by a control space, and \lastbox of a line

```tex
(def made (tex-dvi "tests/fixtures/para.tex" ()))
(def want (Bytes of-file "tests/fixtures/para.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (6968 #t)

### paragraphs in plain TeX, its fonts not hyphenated: \medskip and \smallskip between them, \raggedright, \item, \itemitem, \narrower, \obeylines, \centerline and \line in a paragraph, \hang, \textindent, \llap and \break

```tex
(def made (tex-dvi "tests/fixtures/plainpar.tex" ()))
(def want (Bytes of-file "tests/fixtures/plainpar.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (4232 #t)

## hyphenation

### words hyphenated in plain TeX, in columns from 60pt to 200pt wide: breaks inside "ff", "fi" and "ffi", at a kern, after a bracket and a quotation mark, before a comma and a full stop; a word after a hyphen or a dash left whole; \uchyph, \lefthyphenmin and \righthyphenmin; italic, bold, slanted and typewriter fonts; \hyphenation; \emergencystretch; a \hyphenchar that is another character, one the font lacks, and none; the demerits and penalties of a hyphen; a \language with no patterns

```tex
(def made (tex-dvi "tests/fixtures/words.tex" ()))
(def want (Bytes of-file "tests/fixtures/words.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (21336 #t)

### \patterns and \hyphenation without plain TeX: patterns with digits past 1, with the edge of a word and with a letter that is not one of the alphabet's; exceptions with \chardef and \char, with a break before the first letter, of one letter and given twice; two languages, one with neither, and a \language past 255; a paragraph's language and fewest letters taken when it begins

```tex
(def made (tex-dvi "tests/fixtures/patterns.tex" ()))
(def want (Bytes of-file "tests/fixtures/patterns.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (2316 #t)
