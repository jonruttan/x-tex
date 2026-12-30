# What a run says
# @weight 1

\message and \immediate\write put words on the terminal, laid out as TeX
lays them out.  x-tex says nothing else there while it runs: no file
names, no page numbers, and no report of a box too full or too empty.

## messages and writes

### a message follows the last on its line after a space, and \write has lines of its own, its words expanded in no mode

```tex
(write (tex-said "\\catcode`\\{=1 \\catcode`\\}=2 \\message{one}\\message{two}\\immediate\\write16{\\ifvmode v\\else n\\fi}\\message{x}\\end" ()))
```
---
    "one two\nn\nx"

### a message that would pass column 77 starts a line

```tex
(write (tex-said "\\catcode`\\{=1 \\catcode`\\}=2 \\message{x}\\message{0123456789012345678901234567890123456789012345678901234567890123456789abcd}\\message{ef}\\message{ghi}\\end" ()))
```
---
    "x 0123456789012345678901234567890123456789012345678901234567890123456789abcd\nef ghi"

### a character that does not print is written with ^^, \newlinechar ends a line, and a stream below zero is the log's alone

```tex
(write (tex-said "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\^=7 \\immediate\\write16{a^^Ab^^80c^^Id}\\newlinechar=`| \\message{p|q}\\immediate\\write-1{hidden}\\immediate\\write16{r|s}\\end" ()))
```
---
    "a^^Ab^^80c^^Id\np\nq\nr\ns\n"

### a control sequence is shown with a space after it unless its name is one character that is no letter, and a parameter's mark twice

```tex
(write (tex-said "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\def\\m{M}\\message{\\m\\relax\\ #\\csname\\endcsname~}\\immediate\\write 99{\\m\\noexpand\\m}\\end" ()))
```
---
    "M\\relax \\ ##\\csname\\endcsname ~\nM\\m \n"

## plain TeX

### plain.tex says what it is loading

```tex
(write (tex-said "\\input plain \\end" ()))
```
---
    "Preloading the plain format: codes, registers, parameters, fonts, more fonts,\nmacros, math definitions, output routines, hyphenation"
