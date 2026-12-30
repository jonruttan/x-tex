# Insertions
# @weight 1

Insertions, marks, \vadjust and \vsplit: what leaves a line for the page,
and what is split to fit one.  The fixtures are held to TeX as those of
02-dvi are.

## insertions and marks

### without plain TeX: insertions and marks in a vertical list, in a paragraph and in an \hbox on a vertical list; \vadjust; \topmark, \firstmark and \botmark in an output routine; insertions held over when their box is full, with \insertpenalties; \count, \skip and \dimen of an insertion's box; an insertion that is split; \holdinginserts; \vsplit with \splittopskip and \splitmaxdepth, \splitfirstmark and \splitbotmark, and \vsplit of a void box

```tex
(def made (tex-dvi "tests/fixtures/inserts.tex" ()))
(def want (Bytes of-file "tests/fixtures/inserts.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (5000 #t)

### in plain TeX: \footnote, one of them split over pages, \topinsert, \midinsert, \pageinsert, marks in the headline, and \vadjust

```tex
(def made (tex-dvi "tests/fixtures/footnotes.tex" ()))
(def want (Bytes of-file "tests/fixtures/footnotes.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (9852 #t)
