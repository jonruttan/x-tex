# x-tex

Knuth's TeX, written in [x-lang](https://github.com/jonruttan/x-lang).

    x -l tex -- FILE

sets `FILE.tex` and writes its pages to `FILE.dvi` in the current directory.

The aim is TeX itself: the language of *The TeXbook*, the algorithms of
`tex.web`, and a DVI file that is byte for byte the one Knuth's program
writes for the same input. The suite holds x-tex to that. Each fixture
under `tests/fixtures/` has the DVI file `tex -ini` made from it, and a
spec passes when x-tex makes the same bytes.

## What is here

A run starts as IniTeX does, with the primitives and no format.

| Part | Module | State |
|---|---|---|
| Font metrics (TFM), scaled as TeX scales them | `tex/tfm` | characters, ligature and kern programs, parameters |
| The DVI file, with TeX's choice of `w x y z` moves | `tex/dvi` | preamble, pages, fonts, postamble; no rules yet |
| Lines into tokens by category code, `^^` notation | `tex/mouth` | `\input`, `\endinput` |
| Numbers, dimensions, glue, keywords, file names | `tex/scan` | every unit, `true` units, `fil` to `filll`; no math units |
| Macros, conditionals and the rest of expansion | `tex/expand` | `\expandafter`, `\noexpand`, `\csname`, `\number`, `\romannumeral`, `\string`, `\the` of a number, a dimension, glue or a token list; `\if`, `\ifcat`, `\ifnum`, `\ifdim`, `\ifodd`, `\ifx`, `\ifcase`, the mode tests |
| The table of equivalents and grouping | `tex/state` | `\catcode`, `\sfcode`, the integer, dimension and glue parameters, the token list parameters, `\count`, `\dimen`, `\skip`, `\toks`, fonts |
| TeX's arithmetic | `tex/arith` | scaled multiplication and division, and the glue ratio, a double worked in whole numbers |
| Boxes | `tex/box` | `\hbox`, `\hbox to` and `\hbox spread` with their glue set, `\shipout` |
| The commands | `tex/build` | characters, spaces, `\spaceskip`, `\kern`, `\hskip`, `\hfil` and its kin, groups, `\def` and its kin, `\let`, `\futurelet`, `\chardef`, `\countdef`, `\dimendef`, `\skipdef`, `\toksdef`, `\everyhbox`, `\advance`, `\multiply`, `\divide`, `\font` with `at` and `scaled`, `\char`, `\end` |

Not yet: paragraphs and line breaking, the page builder, rules, the rule
that marks an overfull box, vertical boxes, math, alignments, hyphenation,
marks, `\everypar` and its kin put to use, `\uppercase`, `\meaning`, the log file, error recovery,
and formats, `plain.tex` among them. A run that meets one of these stops
and says which.

A run stops at its first error, with TeX's message for it and the line.

## Files

`\input NAME` reads `NAME.tex` when the name has no ending, and `NAME` as it
stands when there is no such file. A file is looked for beside the input the
run was given, then in the current directory. web2c's `\input{NAME}` is not
TeX's and is not here.

## Fonts

A font is its TFM file, `NAME.tfm`, looked for beside the input, then in the
current directory, then in the bundle's `resources/tfm/`. `resources/` holds
files as their authors published them: `cmr10.tfm` is Computer Modern Roman
at 10 points, by Donald E. Knuth.

## Tests

    make check

`tests/fixtures/mk.sh` remakes the DVI files the suite compares against. It
needs a TeX installation and is run by hand; the suite needs none. A fixture
sets `\year`, `\month`, `\day` and `\time`, which are all of the clock a DVI
file carries.

## Licence

MIT No Attribution. See `LICENSE`. The files under `resources/` are their
authors'.
