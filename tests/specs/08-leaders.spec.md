# Leaders
# @weight 1

Glue filled with copies of a box, or with a rule.  The fixtures are held
to TeX as those of 02-dvi are.

## leaders

### without plain TeX: \leaders, \cleaders and \xleaders of a box in horizontal and in vertical glue; a rule for leaders, with its sizes given and left to run; glue that is fixed, and glue that has shrunk; leaders raised, moved right, void, taken from a register, too wide to fit once, and higher than the line; leaders in a paragraph, inside leaders, and before the box's own edge; and \unskip of them

```tex
(def made (tex-dvi "tests/fixtures/leaders.tex" ()))
(def want (Bytes of-file "tests/fixtures/leaders.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (3528 #t)

### in plain TeX: a table of contents, \hrulefill, leaders in a paragraph that is broken at them, and leaders in the glue of the page

```tex
(def made (tex-dvi "tests/fixtures/leaders-plain.tex" ()))
(def want (Bytes of-file "tests/fixtures/leaders-plain.dvi"))
(write (list (Bytes length made) (Bytes same? made want)))
```
---
    (1676 #t)
