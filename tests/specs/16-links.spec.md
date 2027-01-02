# Links in a PDF file
# @weight 1

A `\special` in HyperTeX's words, `html:` and an anchor of HTML, makes a
link or a place for one when the DVI file is made a PDF file.

## the words of a \special

### an anchor's href and its name, in either quote or none and in any case, with &amp; read; the end of one; and words that are no anchor

```tex
(import tex/link special-link)
(write (List map special-link
  (list "html:<a href=\"http://x.org/?a=1&amp;b=2\">" "html:<A NAME='one'>" "html:<a class=k href=#one name=two>" "html:</a>" "html:</A>"
        "html:<img src=\"x\">" "html:" "color push Red" "")))
```
---
    (('open "http://x.org/?a=1&b=2" ()) ('open () "one") ('open "#one" "two") ('close) ('close) () () () ())

### a URL as a PDF string: brackets and \ after a \, and a byte that is not ASCII's or is a space as its two digits

```tex
(import tex/link link-uri)
(write (list (link-uri "http://x.org/(a)#b%20c") (link-uri "a b\\c") (link-uri "é") (link-uri "")))
```
---
    ("http://x.org/\\(a\\)#b%20c" "a%20b\\\\c" "%C3%A9" "")

## the pages

### a link to a URL; one raised in part; one over three lines; one to a place no one has made, which is left out; a rule; one around nothing, left out; one over two pages; and one to a place

The pages are those of links.tex.  An area is the left, bottom, right and
top of what is set between the two specials.  `dvitype` has where that
begins and ends, in units of 72/72.27/65536 of 1/72 inch, and `tftopl` the
heights and depths of cmr10's characters: `one` is from 0 to 983042
across, its line is 478776 down and 0.430555 of 655360 high, so its area
is 72 and 86.944 across, and 712.722 and 717.011 up.  The place is one
size of its font, 655360, above its line, 4466330 down the second page.

```tex
(import x/codec/pdf)
(import x/core/doors str-byte-sub)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/links.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def pages (Pdf pages f))
(def number (fn (_ x) (if (pair? x) (first (rest x)) x)))
(def contents (fn (_ page) (Pdf lookup f page "Contents")))
(def second? (fn (_ page) (equal? (contents (Pdf resolve f page)) (contents (first (rest pages))))))
(def target
  (fn (_ link)
    ((fn (_ dest)
       (if (null? dest)
           ((fn (_ uri) (str-byte-sub (first (rest uri)) 0 (first (rest (rest uri)))))
            (Pdf lookup f (Pdf lookup f link "A") "URI"))
           (list (second? (first (rest dest))) (number (List ref 4 dest)))))
     (Pdf lookup f link "Dest"))))
(write (List map
  (fn (_ page)
    (List map (fn (_ link) (list (List map number (rest (Pdf lookup f link "Rect"))) (target link)))
              (List map (fn (_ x) (Pdf resolve f x)) (rest (Pdf lookup f page "Annots")))))
  pages))
```
---
    ((((72 "712.722" "86.944" "717.011") "http://x.org/(1)?a=1&b=2%203") (("104.102" "712.722" "127.348" 720) (#t "662.066")) (("105.202" "698.829" "171.626" "707.685") "http://over.org") ((72 "688.811" "171.626" "695.73") "http://over.org") ((72 "676.856" "87.497" "683.775") "http://over.org") ((72 "650.953" "91.925" "660.916") "http://rule.org") (("85.837" "640.991" "111.851" "647.909") "http://page.org")) (((72 "711.935" "114.341" 720) "http://page.org") (("103.853" "652.104" "124.055" "659.022") (#t "662.066"))))

### a DVI file that ends inside a \special is refused

```tex
(def dvi (Bytes of-file "tests/fixtures/links.dvi"))
(write (guard (e (e msg))
  (pdf-of-dvi (list (first dvi) (first (rest dvi)) 100) (tex-font-finder (list "resources/tfm/"))
              (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
```
---
    "DVI file ends inside a \\special"
