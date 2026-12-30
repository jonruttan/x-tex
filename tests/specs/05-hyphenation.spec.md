# Hyphenation
# @weight 1

x-tex hyphenates the words TeX hyphenates, and breaks each as TeX breaks
it.  The fixtures are held to TeX as those of 02-dvi are.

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
