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
(write (guard (e (e msg)) (tex-text "\\ifdim" ())))
```
---
    "! x-tex does not yet have \\ifdim.\nl.1"

## a string set

### tex-text sets a string as tex-dvi sets a file

```tex
(def made (tex-text "\\catcode`\\{=1 \\catcode`\\}=2\n\\year=2026 \\month=1 \\day=1 \\time=0\n\\font\\rm=cmr10 \\rm\n\\shipout\\hbox{Hello fi AV}\n\\end\n" ()))
(write (Bytes same? made (Bytes of-file "tests/fixtures/hello.dvi")))
```
---
    #t
