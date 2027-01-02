# x-tex

Knuth's TeX, written in [x-lang](https://github.com/jonruttan/x-lang).

    x -l tex -- FILE

sets `FILE.tex` and writes its pages to `FILE.dvi` in the current directory;
with `--pdf` before `FILE` they are written to `FILE.pdf` in its place.
`--paper` and `letter`, `legal`, `a3`, `a4` or `a5` after `--pdf` names the
PDF file's paper, which is US Letter without it.
It needs x-lang and [x-lib-hyphen](https://github.com/jonruttan/x-lib-hyphen)
at the releases `bundle.xon` declares.

The aim is TeX itself: the language of *The TeXbook*, the algorithms of
`tex.web`, and a DVI file that is byte for byte the one Knuth's program
writes for the same input. The suite holds x-tex to that. Each fixture
under `tests/fixtures/` has the DVI file `tex -ini` made from it, and a
spec passes when x-tex makes the same bytes.

## What is here

A run starts as IniTeX does, with the primitives and no format. `\input
plain` then reads Knuth's `plain.tex`, and the file can be written in plain
TeX. Text is set in paragraphs, hyphenated and broken into lines as TeX
does both, and what is set on the page itself is cut into pages as TeX
cuts them and given to the output routine: plain's, the file's own, or
none, when a page is shipped as it stands.

| Part | Module | State |
|---|---|---|
| Font metrics (TFM), scaled as TeX scales them | `tex/tfm` | characters, ligature and kern programs, italic corrections, parameters, the larger sizes of a character and the pieces one is built of |
| The DVI file, with TeX's choice of `w x y z` moves | `tex/dvi` | preamble, pages, fonts, rules, postamble |
| The PDF file, made from the DVI file | `tex/pdf`, `tex/type1`, `tex/glyphs`, `tex/colour`, `tex/link` | every character and rule where the DVI file puts it, on US Letter, legal, A3, A4 or A5 paper with TeX's inch of margin; the Computer Modern fonts as their Type 1 outlines, each cut to the characters the file sets, with the widths of the TFM files; colour, as `\special{color push ...}` asks for it, and links, as `\special{html:<a href=...>}` does; streams compressed by x-lang's own deflate |
| Lines into tokens by category code, `^^` notation | `tex/mouth` | `\input`, `\endinput` |
| Numbers, dimensions, glue, keywords, file names | `tex/scan` | every unit, `true` units, `fil` to `filll`, `mu`; a font by its identifier, `\font` or a math family; `\fontdimen`, `\hyphenchar`, `\skewchar`; `\lastpenalty`, `\lastkern`, `\lastskip`, `\inputlineno`, `\badness`, `\prevgraf` |
| Macros, conditionals and the rest of expansion | `tex/expand` | `\expandafter`, `\noexpand`, `\csname`, `\number`, `\romannumeral`, `\string`, `\fontname`, `\the` of a number, a dimension, glue, math glue, a font or a token list; `\if`, `\ifcat`, `\ifnum`, `\ifdim`, `\ifodd`, `\ifx`, `\ifcase`, `\ifvoid`, `\ifhbox`, `\ifvbox`, the mode tests |
| The table of equivalents and grouping | `tex/state` | `\catcode`, `\sfcode`, `\lccode`, `\uccode`, `\mathcode`, `\delcode`, the integer, dimension, glue and math glue parameters, the token list parameters, `\count`, `\dimen`, `\skip`, `\muskip`, `\toks`, fonts, the math families' fonts, `\parshape`, `\aftergroup` |
| TeX's arithmetic | `tex/arith` | scaled multiplication and division, and the glue ratio, a double worked in whole numbers |
| Boxes | `tex/box` | `\hbox`, `\vbox` and `\vtop`, `to` a size and `spread` by one with their glue set and its badness, rules, the rule that marks a box too full, penalties, `\shipout` with `\hoffset` and `\voffset`; `\leaders`, `\cleaders` and `\xleaders`, a box or a rule repeated to fill glue in either direction |
| Paragraphs | `tex/par` | TeX's line breaker: the breaks with the fewest demerits over the whole paragraph, tried with `\pretolerance`, `\tolerance` and `\emergencystretch`; `\hsize`, `\leftskip`, `\rightskip`, `\parfillskip`, `\hangindent` and `\hangafter`, `\parshape`, `\looseness`, the penalties and demerits, breaks at glue, kerns, penalties, hyphens, `\-` and `\discretionary` |
| Hyphenation | `tex/hyph` | the words of a paragraph found and hyphenated before the line breaker's second try, by the patterns and exceptions of the paragraph's `\language`, which the library [x-lib-hyphen](https://github.com/jonruttan/x-lib-hyphen) keeps; `\lccode`, `\uchyph`, `\lefthyphenmin`, `\righthyphenmin`, `\hyphenchar`; each word made again with its ligatures and kerns on both sides of every break |
| The page builder | `tex/page` | what waits on the main vertical list moved to the page, each place it may break given its cost, and the page cut at the cheapest into `\box255`; `\vsize`, `\topskip`, `\maxdepth`, `\pagegoal`, `\pagetotal` and their kin, `\outputpenalty`, `\deadcycles`, `\output` and the default when there is none, `\end` with a page begun; insertions, which come off the page's goal by `\count`, `\skip` and `\dimen` of their box, are split when they do not fit and held over, with `\floatingpenalty`, `\insertpenalties` and `\holdinginserts`; `\mark`, `\topmark`, `\firstmark` and `\botmark`; `\vsplit` with `\splittopskip`, `\splitmaxdepth`, `\splitfirstmark` and `\splitbotmark`; `\vadjust`, and what leaves a line or an `\hbox` for the vertical list around it |
| Alignments | `tex/build` | `\halign` and `\valign`, `to` a size and `spread` by one: a preamble of templates, one that repeats, `\tabskip` between the columns, `\span` and `\omit`, `\cr` and `\crcr`, `\noalign`, `\everycr`; each column as wide as its widest entry, entries that span columns, rules that run the size of the alignment, and what leaves an entry for the vertical list around it |
| Math | `tex/math` | formulas in paragraphs and displays: math characters by `\mathcode`, `\mathchar` and `\delimiter`, `\fam`, scripts, `\over`, `\atop`, `\above` and the three with delimiters, `\mathop` and its kin with `\limits` and `\nolimits`, `\radical`, `\mathaccent`, `\underline`, `\overline`, `\vcenter`, `\left` and `\right` with delimiters that grow and are built of pieces, the four styles and `\mathchoice`, `\mskip`, `\mkern`, `\nonscript`, the space TeX puts between the kinds of a formula, `\binoppenalty` and `\relpenalty`, `\mathsurround`, `\everymath` |
| The commands | `tex/build` | characters, spaces, `\spaceskip`, `\/`, `\kern`, `\hskip`, `\vskip`, `\hfil`, `\vfil` and their kin, `\penalty`, `\unskip`, `\unkern`, `\unpenalty`, `\hrule`, `\vrule`, the glue between the boxes of a vertical list, `\setbox`, `\box`, `\copy`, `\lastbox`, `\wd`, `\ht`, `\dp`, `\raise`, `\lower`, `\moveleft`, `\moveright`, `\unhbox`, `\unvbox` and their copies, paragraphs begun and ended in a vertical box, `\par`, `\indent`, `\noindent`, `\parindent`, `\parskip`, `\everypar`, `\-`, `\discretionary`, `\parshape`, `\prevgraf`, `\prevdepth`, `\spacefactor`, groups, `\def` and its kin, `\let`, `\futurelet`, `\afterassignment`, `\chardef`, `\mathchardef`, `\countdef`, `\dimendef`, `\skipdef`, `\muskipdef`, `\toksdef`, `\everyhbox`, `\everyvbox`, `\advance`, `\multiply`, `\divide`, `\uppercase`, `\lowercase`, `\ignorespaces`, `\font` with `at` and `scaled`, `\textfont` and its kin, `\char`, `\message`, `\errmessage`, `\immediate\write`, `\special`, `\patterns`, `\hyphenation`, `\end` |

Not yet: a `\language` that
changes inside a paragraph, a font's boundary character,
`\accent`, `\meaning`,
`\jobname`, `\read`, `\openout`, `\closeout`, a `\write` that
waits for its page, the log file, error recovery, and `\dump`. A run that
meets what is not here stops and says which.

A PDF file is the DVI file's pages and no more: a font is cut to the
characters a file sets and the subroutines those call, and `manfnt` has no
outline here, so a file that sets it has no PDF file.  Text copied out of a
reader is Unicode, by the names the fonts give their characters (`tex/glyphs`);
a few pieces that signs are built from, as the hook of an arrow or the
corner of a tall radical, have no character, and a reader makes what it
will of those.

A `\special` that asks for a colour, in the words dvips reads, colours the
text and the rules of a PDF file: `color push` and a colour, `color pop`, or
`color` and a colour. A colour is `gray`, `rgb`, `cmyk` or `hsb` with its
numbers from 0 to 1, or one of the 68 names of dvips, as `BurntOrange`, which
are known by their case: `Red` is a colour and `red` is not. A colour that is
not known leaves the colour as it was, and nothing is said of it.

A `\special` in HyperTeX's words makes a link: `html:<a href="URL">` and
`html:</a>` around its text, `html:<a name="NAME">` where a place is, and
`html:<a href="#NAME">` for a link to it. TeX doubles a `#` in a `\special`,
so it is written `\string#`. A link can go over lines and pages. It has no
border: give its text a colour to show it. A link to a place the file does not
have is left out, and nothing is said of it.

Every other `\special` is passed over, a page's `background` and pictures among
them.

TeX hyphenates when a paragraph cannot be set within `\pretolerance`, and
so does x-tex. `\patterns` are taken until the first paragraph is
hyphenated, as IniTeX takes them.

A run stops at its first error, with TeX's message for it and the line.

## What a run says

`\message` and `\immediate\write` put their words on the terminal, laid out
as TeX lays them out. A `\write` to a stream below zero is for TeX's log
alone, and x-tex keeps no log. Nothing else is said while a run goes: no
file names, no page numbers, and no report of a box too full or too empty.

## Files

`\input NAME` reads `NAME.tex` when the name has no ending, and `NAME` as it
stands when there is no such file. A file is looked for beside the input the
run was given, then in the current directory, then in the bundle's
`resources/tex/`, where `plain.tex` and `hyphen.tex` are. web2c's
`\input{NAME}` is not TeX's and is not here.

## Fonts

A font is its TFM file, `NAME.tfm`, looked for beside the input, then in the
current directory, then in the bundle's `resources/tfm/`, which has the
fonts `plain.tex` loads.

`resources/` holds files as their authors published them, unchanged:
`plain.tex`, `hyphen.tex` and the metrics of Computer Modern and of the
`manfnt` symbols, all by Donald E. Knuth.

## Tests

    make check

The suite needs x-lib-hyphen where the bundle kit looks: beside this
checkout, or under `X_BUNDLE_DIR`.

`tests/fixtures/mk.sh` remakes the DVI files the suite compares against. It
needs a TeX installation and is run by hand; the suite needs none. A fixture
sets `\year`, `\month`, `\day` and `\time`, which are all of the clock a DVI
file carries.

## Licence

MIT No Attribution. See `LICENSE`. The files under `resources/` are their
authors'; the Type 1 fonts under `resources/type1/` are the American
Mathematical Society's, under the SIL Open Font License in `OFL.txt` beside
them.
