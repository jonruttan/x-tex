# Math errors
# @weight 1

What TeX says of a formula it cannot set.  Each message is the one TeX
gives for the same input.

## math

### a script given twice, a fraction in a fraction, \right with no \left, \left with no delimiter and with no \right, \limits after what is no operator, and a brace or a group left open at a formula's end

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\$=3 \\catcode`\\^=7 \\catcode`\\_=8 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\hbox{$a^b^c$}")
             (run "\\hbox{$a_b_c$}")
             (run "\\hbox{$a\\over b\\over c$}")
             (run "\\hbox{$a\\right.$}")
             (run "\\hbox{$\\left a\\right.$}")
             (run "\\hbox{$\\left.a$}")
             (run "\\hbox{$\\left.a}\\right.$}")
             (run "\\hbox{$a\\limits$}")
             (run "\\hbox{${a$}$}")
             (run "\\hbox{$a}$}")
             (run "\\hbox{$\\begingroup a$}")
             (run "\\hbox{$\\mathchoice{a}{b}$}")))
```
---
    ("! Double superscript.\nl.1" "! Double subscript.\nl.1" "! Ambiguous; you need another { and }.\nl.1" "! Extra \\right.\nl.1" "! Missing delimiter (. inserted).\nl.1" "! Missing \\right. inserted.\nl.1" "! Extra }, or forgotten \\right.\nl.1" "! Limit controls must follow a math operator.\nl.1" "! Missing } inserted.\nl.1" "! Extra }, or forgotten $.\nl.1" "! Missing \\endgroup inserted.\nl.1" "! Missing { inserted.\nl.1")

### what belongs to a vertical list in a formula, and what belongs to a formula outside one

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\$=3 \\catcode`\\^=7 \\catcode`\\_=8 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\hbox{$a\\vskip 1pt$}")
             (run "\\hbox{$a\\hrule$}")
             (run "\\hbox{$a\\par$}")
             (run "\\hbox{$\\unvbox0$}")
             (run "\\hbox{$\\valign{#\\cr}$}")
             (run "\\hbox{$a\\end$}")
             (run "\\hbox{a^b}")
             (run "\\hbox{a_b}")
             (run "\\hbox{\\mathchar\"141}")
             (run "\\hbox{\\mathchardef\\x=\"141 \\x}")
             (run "\\hbox{\\mkern 1mu}")
             (run "\\hbox{\\mskip 1mu}")
             (run "\\hbox{\\left(}")
             (run "\\hbox{\\over}")
             (run "\\hbox{\\mathord a}")
             (run "\\hbox{\\limits}")
             (run "\\hbox{\\displaystyle}")
             (run "\\hbox{\\mathchoice}")
             (run "\\hbox{\\vcenter{}}")
             (run "\\hbox{\\radical\"161}")
             (run "\\hbox{\\mathaccent\"141 a}")
             (run "\\hbox{\\delimiter\"161}")
             (run "\\hbox{\\nonscript}")))
```
---
    ("! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1" "! Missing $ inserted.\nl.1")

### numbers too large, what a formula in a paragraph cannot hold, and a display, which x-tex does not yet set

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\$=3 \\catcode`\\^=7 \\catcode`\\_=8 \\font\\rm=cmr10 \\rm " text) ()))))
(write (list (run "\\hbox{$\\mathchar\"8001$}")
             (run "\\hbox{$\\delimiter\"8000000$}")
             (run "\\hbox{$\\spacefactor=1$}")
             (run "\\hbox{$\\prevdepth=1pt$}")
             (run "\\hbox{$\\lastbox$}")
             (run "\\hbox{$\\eqno$}")
             (run "\\hbox{$\\leqno$}")
             (run "\\hbox{$\\halign{#\\cr}$}")
             (run "\\hbox{\\eqno}")
             (run "\\vbox{a $$ b $$}")))
```
---
    ("! Bad mathchar (32769).\nl.1" "! Bad delimiter code (134217728).\nl.1" "! You can't use `\\spacefactor' in math mode.\nl.1" "! You can't use `\\prevdepth' in math mode.\nl.1" "! You can't use `\\lastbox' in math mode.\nl.1" "! You can't use `\\eqno' in math mode.\nl.1" "! You can't use `\\leqno' in math mode.\nl.1" "! You can't use `\\halign' in math mode.\nl.1" "! You can't use `\\eqno' in restricted horizontal mode.\nl.1" "! x-tex does not yet have displayed math.\nl.1")

### families without the fonts a formula needs: a symbol font and an extension font with too few parameters, and a character of a family that has no font

```tex
(def run (fn (_ text) (guard (e (e msg)) (tex-text (Str8 append "\\catcode`\\{=1 \\catcode`\\}=2 \\catcode`\\$=3 \\catcode`\\^=7 \\catcode`\\_=8 \\font\\rm=cmr10 \\font\\mi=cmmi10 \\font\\sy=cmsy10 \\font\\ex=cmex10 \\textfont0=\\rm \\scriptfont0=\\rm \\scriptscriptfont0=\\rm \\textfont1=\\mi \\scriptfont1=\\mi \\scriptscriptfont1=\\mi \\textfont2=\\sy \\scriptfont2=\\sy \\scriptscriptfont2=\\sy \\textfont3=\\ex \\scriptfont3=\\ex \\scriptscriptfont3=\\ex \\rm " text) ()))))
(write (list (run "\\hbox{\\textfont2=\\rm $a$}")
             (run "\\hbox{\\scriptfont3=\\rm $a$}")
             (run "\\hbox{\\textfont1=\\nullfont $a$}")
             (run "\\hbox{\\scriptfont1=\\nullfont $x^a$}")))
```
---
    ("! Math formula deleted: Insufficient symbol fonts.\nl.1" "! Math formula deleted: Insufficient extension fonts.\nl.1" "! \\textfont 1 is undefined (character a).\nl.1" "! \\scriptfont 1 is undefined (character a).\nl.1")

