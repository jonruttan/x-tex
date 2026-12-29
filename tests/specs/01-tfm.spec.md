# Font metrics
# @weight 1

tex/tfm reads a TFM file and scales its dimensions to the size the font
is loaded at, as TeX does: to the scaled point, 65536 to the point.  The
values here are worked out by hand from the bytes of cmr10.tfm with the
rule of tex.web 571-572.

## the font

### its check sum, design size and size

```tex
(def cmr (tfm-load "cmr10" (Bytes of-file "resources/tfm/cmr10.tfm") -1000))
(write (list (Bytes hex (tfm-check-sum cmr)) (tfm-design-size cmr) (tfm-size cmr)))
```
---
    ("4bf16079" 655360 655360)

### its parameters: no slant, the space, the x-height and the quad

```tex
(write (list (tfm-param cmr 1) (tfm-param cmr 2) (tfm-param cmr 6) (tfm-param cmr 8)))
```
---
    (0 218453 655361 0)

## a character

### H is 7.50002pt wide and 6.83331pt high, and sits on the baseline

```tex
(write (list (tfm-width cmr 72) (tfm-height cmr 72) (tfm-depth cmr 72) (tfm-italic cmr 72)))
```
---
    (491521 447828 0 0)

### f is 3.05557pt wide and 6.94444pt high, and leans 0.77779pt

```tex
(write (list (tfm-width cmr 102) (tfm-height cmr 102) (tfm-italic cmr 102)))
```
---
    (200250 455111 50973)

### the font has no character 128

```tex
(write (list (tfm-char? cmr 72) (tfm-char? cmr 128)))
```
---
    (#t #f)

## two characters side by side

### f and i make the ligature at 12, A and V close up, H and i do nothing

```tex
(write (list (tfm-lig-kern cmr 102 105) (tfm-lig-kern cmr 65 86) (tfm-lig-kern cmr 72 105)))
```
---
    (('lig 0 . 12) ('kern . -72819) ())

## at another size

### at 20pt every dimension is twice as large

```tex
(def big (tfm-load "cmr10" (Bytes of-file "resources/tfm/cmr10.tfm") 1310720))
(write (list (tfm-size big) (tfm-design-size big) (tfm-width big 72)))
```
---
    (1310720 655360 983042)
