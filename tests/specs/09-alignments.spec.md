# Alignments
# @weight 1

Entries set in columns by \halign and in rows by \valign.  The fixtures
are held to TeX as those of 02-dvi are.

## alignments

### without plain TeX: templates before and after an entry, \tabskip set before and inside a preamble, \noalign with a rule that runs the alignment's width, \omit, \span, \crcr, an alignment set to a size and spread by one, a preamble that repeats, a \valign in a paragraph, and an alignment in an entry of another

```tex
(def made (tex-dvi "tests/fixtures/halign.tex" ()))
(def want (Bytes of-file "tests/fixtures/halign.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (688 #t)

### spans and pages: entries wider than the columns they span, a hidden width, rows broken across pages with \everycr, a mark and \vadjust in entries, alignments too wide for their size and shrunk to it, templates with groups and made by macros with \span, vertical alignments with paragraphs in them and set to a size, alignments in boxes and in registers, and alignments with no rows and no entries

```tex
(def made (tex-dvi "tests/fixtures/spans.tex" ()))
(def want (Bytes of-file "tests/fixtures/spans.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1860 #t)

### in plain TeX: \settabs by columns and by a sample line, \+ lines, \d and \b set with \oalign, a table set to \hsize with \multispan and \hidewidth, a ruled table with \offinterlineskip, \openup, \ialign and a \valign in a line

```tex
(def made (tex-dvi "tests/fixtures/align-plain.tex" ()))
(def want (Bytes of-file "tests/fixtures/align-plain.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1732 #t)
