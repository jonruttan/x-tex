# What stops a run

A run stops at its first error with TeX's message for it and the line it
was met on.

## macros

### a control sequence that means nothing

```tex
(write (guard (e (e msg)) (tex-text "\\relax\n\\foo" ())))
```
---
    "! Undefined control sequence.\nl.2"

### a use that its parameter text does not allow

```tex
(write (guard (e (e msg)) (tex-text "\\catcode`\\{=1 \\catcode`\\}=2 \\def\\a.{}\\a x" ())))
```
---
    "! Use of \\a doesn't match its definition.\nl.1"

### \par in an argument of a macro that is not \long

```tex
(write (guard (e (e msg)) (tex-text "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\def\\a#1.{}\n\\a x\n\n." ())))
```
---
    "! Paragraph ended before \\a was complete.\nl.3"

### parameters out of order, and one the definition does not have

```tex
(write (list
  (guard (e (e msg)) (tex-text "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\def\\a#1#3{}" ()))
  (guard (e (e msg)) (tex-text "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\def\\a#1{#2}" ()))))
```
---
    ("! Parameters must be numbered consecutively.\nl.1" "! Illegal parameter number in definition of \\a.\nl.1")

## conditionals and names

### \else, \fi and \or with no conditional open, and \or after \else

```tex
(write (list
  (guard (e (e msg)) (tex-text "\\else" ()))
  (guard (e (e msg)) (tex-text "\\fi" ()))
  (guard (e (e msg)) (tex-text "\\or" ()))
  (guard (e (e msg)) (tex-text "\\ifcase 1 \\else\\or\\fi" ()))))
```
---
    ("! Extra \\else.\nl.1" "! Extra \\fi.\nl.1" "! Extra \\or.\nl.1" "! Extra \\or.\nl.1")

### \ifnum without a relation

```tex
(write (guard (e (e msg)) (tex-text "\\ifnum 1 2 \\fi" ())))
```
---
    "! Missing = inserted for \\ifnum.\nl.1"

### \csname not ended, and an end with no beginning

```tex
(write (list
  (guard (e (e msg)) (tex-text "\\csname a\\relax" ()))
  (guard (e (e msg)) (tex-text "\\endcsname" ()))
  (guard (e (e msg)) (tex-text "\\endgroup" ()))))
```
---
    ("! Missing \\endcsname inserted.\nl.1" "! Extra \\endcsname.\nl.1" "! Extra \\endgroup.\nl.1")

## numbers

### division by nothing, and a product past TeX's largest number

```tex
(write (list
  (guard (e (e msg)) (tex-text "\\count1=5 \\divide\\count1 by 0" ()))
  (guard (e (e msg)) (tex-text "\\count1=\"7FFFFFFF \\multiply\\count1 by 2" ()))))
```
---
    ("! Arithmetic overflow.\nl.1" "! Arithmetic overflow.\nl.1")

### a file that ends with no \end

```tex
(write (guard (e (e msg)) (tex-text "\\relax" ())))
```
---
    "! *** (job aborted, no legal \\end found)."

## what is not here yet

### a part of TeX x-tex does not have says so

```tex
(write (guard (e (e msg)) (tex-text "\\ifeof" ())))
```
---
    "! x-tex does not yet have \\ifeof.\nl.1"

## dimensions and glue

### a unit TeX does not know, and fil where only a length may be

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\dimen0=1xx")
             (run "\\dimen0=1fil")
             (run "\\skip0=1pt plus 1fillll")))
```
---
    ("! Illegal unit of measure (pt inserted).\nl.1" "! Illegal unit of measure (pt inserted).\nl.1" "! Illegal unit of measure (replaced by filll).\nl.1")

### a length past TeX's largest, written out and reached by arithmetic

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\dimen0=16384pt")
             (run "\\dimen0=600cm")
             (run "\\dimen0=16000pt \\advance\\dimen0 by 16000pt")
             (run "\\dimen0=16000pt\n\\multiply\\dimen0 by 2")
             (run "\\skip0=1pt plus 9000pt \\multiply\\skip0 2")
             (run "\\dimen0=1pt \\divide\\dimen0 by 0")))
```
---
    ("! Dimension too large.\nl.1" "! Dimension too large.\nl.1" "! Arithmetic overflow.\nl.1" "! Arithmetic overflow.\nl.2" "! Arithmetic overflow.\nl.1" "! Arithmetic overflow.\nl.1")

### a magnification changed after a true unit used it, a font at no size, and \ifdim without a relation

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\mag=2000 \\dimen0=1truept \\mag=1500 \\dimen0=1truept")
             (run "\\font\\a=cmr10 at 0pt")
             (run "\\ifdim 1pt 2pt \\fi")))
```
---
    ("! Incompatible magnification (1500);\n the previous value will be retained (2000).\nl.1" "! Improper `at' size (0.0pt), replaced by 10pt.\nl.1" "! Missing = inserted for \\ifdim.\nl.1")

## files and token lists

### a file that is not there, an error inside a file read by \input, and a token list where a number is wanted

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\relax\n\\input nosuch ")
             (run "\\input nosuch.txt ")
             (run "\\input tests/fixtures/input/bad ")
             (run "\\count1=\\toks0 ")))
```
---
    ("! I can't find file `nosuch.tex'.\nl.2" "! I can't find file `nosuch.txt'.\nl.1" "! Undefined control sequence.\nl.2" "! Missing number, treated as zero.\nl.1")

## boxes

### a command in a list of the wrong kind

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\hbox{\\moveleft 1pt\\hbox{}}")
             (run "\\setbox0\\vbox{\\raise 1pt\\hbox{}}")
             (run "\\hbox{\\hrule}")
             (run "\\setbox0\\vbox{\\spacefactor=1 }")))
```
---
    ("! You can't use `\\moveleft' in restricted horizontal mode.\nl.1" "! You can't use `\\raise' in internal vertical mode.\nl.1" "! You can't use `\\hrule' here except with leaders.\nl.1" "! You can't use `\\spacefactor' in internal vertical mode.\nl.1")

### no box where one must be, a box unpacked into a list of the other kind, and the wrong list's depth or space factor

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\setbox0=x")
             (run "\\setbox0\\hbox{}\\setbox1\\vbox{\\unvbox0}")
             (run "\\setbox0\\hbox{\\dimen0=\\prevdepth}")
             (run "\\setbox0\\hbox{\\spacefactor=0 }")))
```
---
    ("! A <box> was supposed to be here.\nl.1" "! Incompatible list can't be unboxed.\nl.1" "! Improper \\prevdepth.\nl.1" "! Bad space factor.\nl.1")

### a box on the page with no \shipout waits for the page builder

```tex
(write (guard (e (e msg)) (tex-text "\\catcode`\\{=1 \\catcode`\\}=2 \\hbox{}" ())))
```
---
    "! x-tex does not yet have the page builder.\nl.1"

## a string set

### tex-text sets a string as tex-dvi sets a file

```tex
(def made (tex-text "\\catcode`\\{=1 \\catcode`\\}=2\n\\year=2026 \\month=1 \\day=1 \\time=0\n\\font\\rm=cmr10 \\rm\n\\shipout\\hbox{Hello fi AV}\n\\end\n" ()))
(write (Bytes same? made (Bytes of-file "tests/fixtures/hello.dvi")))
```
---
    #t
