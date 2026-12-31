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

### a length past TeX's largest, written out, and a product or a quotient past it

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\dimen0=16384pt")
             (run "\\dimen0=600cm")
             (run "\\dimen0=16000pt\n\\multiply\\dimen0 by 2")
             (run "\\skip0=1pt plus 9000pt \\multiply\\skip0 2")
             (run "\\dimen0=1pt \\divide\\dimen0 by 0")))
```
---
    ("! Dimension too large.\nl.1" "! Dimension too large.\nl.1" "! Arithmetic overflow.\nl.2" "! Arithmetic overflow.\nl.1" "! Arithmetic overflow.\nl.1")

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
    ("! A <box> was supposed to be here.\nl.1" "! Incompatible list can't be unboxed.\nl.1" "! Improper \\prevdepth.\nl.1" "! Bad space factor (0).\nl.1")

### the page builder: \box255 in use when a page is ready, an output routine that leaves it full, output routines that ship nothing, \end in a box, glue on the page that shrinks without limit, an insertion for box 255, one for a box that is not vertical, one whose \skip shrinks without limit, \vsplit of a horizontal box, without `to`, and of glue that shrinks without limit, and \vadjust in a vertical list

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\setbox255\\hbox{}\\hbox{}\\penalty-10000")
             (run "\\output={\\relax}\\hbox{}\\penalty-10000")
             (run "\\maxdeadcycles=2 \\output={\\unvbox255 \\penalty-10000}\\hbox{}\\penalty-10000")
             (run "\\setbox0\\vbox{\\end}")
             (run "\\hbox{}\\vskip 0pt minus 1fil \\hbox{}\\penalty0")
             (run "\\insert255{}")
             (run "\\setbox100\\hbox{}\\insert100{\\hbox{}}\\penalty0 ")
             (run "\\skip100=0pt minus 1fil \\insert100{\\hbox{}}\\penalty0 ")
             (run "\\setbox0\\hbox{}\\setbox1\\vsplit0 to 1pt")
             (run "\\setbox0\\vbox{}\\setbox1\\vsplit0 1pt")
             (run "\\setbox0\\vbox{\\hbox{}\\vskip 0pt minus 1fil\\hbox{}}\\setbox1\\vsplit0 to 1pt")
             (run "\\setbox0\\vbox{\\vadjust{}}")))
```
---
    ("! \\box255 is not void.\nl.1" "! Output routine didn't use all of \\box255.\nl.1" "! Output loop---2 consecutive dead cycles.\nl.1" "! You can't use `\\end' in internal vertical mode.\nl.1" "! Infinite glue shrinkage found on current page.\nl.1" "! You can't \\insert255.\nl.1" "! Insertions can only be added to a vbox.\nl.1" "! Infinite glue shrinkage inserted from \\skip100.\nl.1" "! \\vsplit needs a \\vbox.\nl.1" "! Missing `to' inserted.\nl.1" "! Infinite glue shrinkage found in box being split.\nl.1" "! You can't use `\\vadjust' in internal vertical mode.\nl.1")

## codes, fonts and math glue

### a number past its range: a code, a math family, a math character, a register and a character

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\lccode`a=256")
             (run "\\delcode`a=16777216")
             (run "\\mathcode`a=32769")
             (run "\\textfont16=\\nullfont")
             (run "\\mathchardef\\a=32768")
             (run "\\count256=1")
             (run "\\catcode256=1")))
```
---
    ("! Invalid code (256), should be in the range 0..255.\nl.1" "! Invalid code (16777216), should be at most 16777215.\nl.1" "! Invalid code (32769), should be in the range 0..32768.\nl.1" "! Bad number (16).\nl.1" "! Bad mathchar (32768).\nl.1" "! Bad register code (256).\nl.1" "! Bad character code (256).\nl.1")

### no font where one must be named, a parameter a font does not have, and a math character in text

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\skewchar\\relax=1")
             (run "\\font\\a=cmr10 \\fontdimen8\\nullfont=1pt")
             (run "\\font\\a=cmr10 \\font\\b=cmr10 scaled 2000 \\dimen0=\\fontdimen8\\a")
             (run "\\mathchardef\\a=\"1234 \\hbox{\\a}")))
```
---
    ("! Missing font identifier.\nl.1" "! Font \\nullfont has only 7 fontdimen parameters.\nl.1" "! Font \\a has only 7 fontdimen parameters.\nl.1" "! Missing $ inserted.\nl.1")

### math glue is no other glue, and its unit is mu

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\muskip0=\\skip0")
             (run "\\skip0=\\muskip0")
             (run "\\dimen0=\\muskip0")
             (run "\\muskip0=1pt")))
```
---
    ("! Incompatible glue units.\nl.1" "! Incompatible glue units.\nl.1" "! Incompatible glue units.\nl.1" "! Illegal unit of measure (mu inserted).\nl.1")

## the end of a list, and words

### nothing to take off the page, and what can only be read

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text text ()))))
(write (list (run "\\unkern")
             (run "\\unpenalty")
             (run "\\lastbox")
             (run "\\lastpenalty")
             (run "\\/")))
```
---
    ("! You can't use `\\unkern' in vertical mode.\nl.1" "! You can't use `\\unpenalty' in vertical mode.\nl.1" "! You can't use `\\lastbox' in vertical mode.\nl.1" "! You can't use `\\lastpenalty' in vertical mode.\nl.1" "! You can't use `\\/' in vertical mode.\nl.1")

### \errmessage, and words that are not patterns or hyphenated words

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\def\\a{here}\\errmessage{Stop \\a}")
             (run "\\patterns{a1b \\relax}")
             (run "\\patterns{a12b}")
             (run "\\hyphenation{ab-c d3}")
             (run "\\hyphenation{a\\relax}")))
```
---
    ("! Stop here.\nl.1" "! Bad \\patterns.\nl.1" "! Nonletter.\nl.1" "! Not a letter.\nl.1" "! Improper \\hyphenation will be flushed.\nl.1")

### what waits for a later part of x-tex

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\special{x}")))
```
---
    ("! x-tex does not yet have \\openout, \\closeout, \\special, \\setlanguage and a \\write that waits for its page.\nl.1")

## leaders

### leaders followed by glue of the other direction, by no box or rule, and by what is not glue

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 " text) ()))))
(write (list (run "\\hbox{\\leaders\\hbox{a}\\vskip 1pt}")
             (run "\\hbox{\\leaders x}")
             (run "\\vbox{\\leaders\\vrule\\hskip 1pt}")
             (run "\\vbox{\\cleaders\\hbox{}\\penalty 0}")))
```
---
    ("! Leaders not followed by proper glue.\nl.1" "! A <box> was supposed to be here.\nl.1" "! Leaders not followed by proper glue.\nl.1" "! Leaders not followed by proper glue.\nl.1")

## alignments

### an alignment tab, \cr, \crcr, \span, \noalign and \omit where no entry is being read

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\catcode`\\&=4 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\vbox{a&b}")
             (run "\\vbox{a\\cr}")
             (run "\\vbox{a\\crcr}")
             (run "\\vbox{a\\span}")
             (run "\\noalign{a}")
             (run "\\omit")
             (run "\\halign{#\\cr\\noalign{a&b}}")
             (run "\\halign{#\\cr a\\omit\\cr}")))
```
---
    ("! Misplaced alignment tab character &.\nl.1" "! Misplaced \\cr.\nl.1" "! Misplaced \\crcr.\nl.1" "! Misplaced \\span.\nl.1" "! Misplaced \\noalign.\nl.1" "! Misplaced \\omit.\nl.1" "! Misplaced alignment tab character &.\nl.1" "! Misplaced \\omit.\nl.1")

### a preamble with no # in a template, with two, and with a second place to repeat from; a row with more entries than the preamble has columns

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\catcode`\\&=4 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\halign{a\\cr}")
             (run "\\halign{\\cr}")
             (run "\\halign{#a#\\cr}")
             (run "\\halign{#&&#&&#\\cr}")
             (run "\\halign{#\\cr a&b\\cr}")))
```
---
    ("! Missing # inserted in alignment preamble.\nl.1" "! Missing # inserted in alignment preamble.\nl.1" "! Only one # is allowed per tab.\nl.1" "! Missing # inserted in alignment preamble.\nl.1" "! Extra alignment tab has been changed to \\cr.\nl.1")

### an entry that ends inside a group of its own, an alignment tab inside one, an alignment that ends in an entry, and an \halign in a horizontal box

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\#=6 \\catcode`\\&=4 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\halign{#\\cr\\begingroup a\\cr}")
             (run "\\halign{#\\cr {b&b}\\cr}")
             (run "\\halign{#\\cr a}")
             (run "\\hbox{\\halign{#\\cr}}")))
```
---
    ("! Missing \\endgroup inserted.\nl.1" "! Missing } inserted.\nl.1" "! Missing \\cr inserted.\nl.1" "! Missing } inserted.\nl.1")

## paragraphs

### glue that shrinks without limit, a discretionary that holds glue, lines counted below none, a pattern given twice, patterns after a paragraph is hyphenated, and a language that changes in a paragraph

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\vbox{\\rightskip=0pt minus 1fil A}")
             (run "\\hbox{\\discretionary{\\hskip 1pt}{}{}}")
             (run "\\prevgraf=-1")
             (run "\\patterns{a1b a1b}")
             (run "\\patterns{a1b}\\setbox0\\vbox{\\hsize=20pt \\pretolerance=-1 ab ab ab}\\patterns{b1a}")
             (run "\\vbox{a\\language=1 b}")))
```
---
    ("! Infinite glue shrinkage found in a paragraph.\nl.1" "! Improper discretionary list.\nl.1" "! Bad \\prevgraf (-1).\nl.1" "! Duplicate pattern.\nl.1" "! Too late for \\patterns.\nl.1" "! x-tex does not yet have a change of \\language inside a paragraph.\nl.1")

## a string set

### tex-text sets a string as tex-dvi sets a file

```tex
(def made (tex-text "\\catcode`\\{=1 \\catcode`\\}=2\n\\year=2026 \\month=1 \\day=1 \\time=0\n\\font\\rm=cmr10 \\rm\n\\shipout\\hbox{Hello fi AV}\n\\end\n" ()))
(write (Bytes same? made (Bytes of-file "tests/fixtures/hello.dvi")))
```
---
    #t
