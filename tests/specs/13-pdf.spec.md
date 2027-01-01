# The PDF file
# @weight 1

A PDF file is made from the DVI file, and the DVI file is held to TeX by
02-dvi and the specs after it.  Here the PDF file is read back by x-lang's
own reader of PDF files and held to the DVI file: each number expected is
one `dvitype` prints for the fixture, a width `tftopl` prints for the
font, or a length in the Type 1 file's own segment headers.  The streams
are compressed, and the reader undoes that; the three segments of
cmr10.pfb are 35732 bytes together, which the compressed program is
less than.

## a page

### a line of text: the matrix that makes a unit a scaled point and puts the origin an inch in, the font at its size, and one array for the line, the spaces between words and the kern numbers between its strings

The DVI file sets `Hello`, moves right 218453, sets the ligature fi, moves
right 218453, sets `A`, moves right -72819 and sets `V`, all 455111 down,
in cmr10 at 655360.  A thousandth of the font's size is 655.36 units, so
the moves are 333.33, 333.33 and -111.11 thousandths; the second is
written 334 because the first left a third of a thousandth behind.

```tex
(import x/codec/pdf)
(import x/core/doors str-byte-sub)
(def made (Bytes copy (tex-pdf "tests/fixtures/hello.tex" () (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def page (first (Pdf pages f)))
(def text ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Pdf data f (Pdf lookup f page "Contents"))))
(write (list (List length (Pdf pages f)) (rest (Pdf lookup f page "MediaBox")) text
             (first (rest (Pdf lookup f (Pdf lookup f page "Contents") "Filter")))))
```
---
    (1 (0 0 612 792) "0.0000152017823785 0 0 0.0000152017823785 72 720 cm\nBT\n/F1 655360 Tf\n1 0 0 1 0 -455111 Tm [<48656c6c6f>-333<0c>-334<41>111<56>] TJ\nET\n" "FlateDecode")

### another paper: the page is its size, and TeX's origin is still an inch in from its left and its top

A4 is 210 by 297 mm (ISO 216).  At 25.4 mm to the inch and 72 units to
the inch that is 595.2756 by 841.8898 units, and an inch below the top is
769.8898; each is written to a thousandth.  Letter is 8 1/2 by 11 inches,
612 by 792, and legal 14 inches long, 1008.  A name is read in capitals
or not, and one that is no paper's has no size.

```tex
(import x/codec/pdf)
(import x/core/doors str-byte-sub)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/hello.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "a4"))))
(def f (Pdf open (first made) (Bytes length made)))
(def page (first (Pdf pages f)))
(def text (fn (_ x) (first (rest x))))
(def box (rest (Pdf lookup f page "MediaBox")))
(def contents (Pdf data f (Pdf lookup f page "Contents")))
(write (list (List map text (rest (rest box)))
             (str-byte-sub (first contents) (first (rest contents)) 57)
             (List map (fn (_ name) (pdf-paper name)) (list "letter" "legal" "a3" "A4" "a5" "foolscap"))))
```
---
    (("595.276" "841.89") "0.0000152017823785 0 0 0.0000152017823785 72 769.89 cm\nBT" ((612000 792000) (612000 1008000) (841890 1190551) (595276 841890) (419528 595276) ()))

### the font: the part of cmr10 the file sets, named with its six letters; widths from the first character set to the last, as the TFM file has them, and none for a character between that is not set; what the Type 1 file says of itself; the program's text as the file has it, its encrypted part shorter for the characters left out

The file sets the characters 12, 65, 72, 86, 101, 108 and 111.  The six
letters are a number in base 26, least digit first: from 0, each code in
turn makes it 31 times itself plus the code plus 1, below 26^6.  For
these seven that is 213803814, which is QVNWZR.  H is character 72, the
61st of the widths, and B, 66, is not set.  cmr10.pfb's encrypted
segment is 30900 bytes.

```tex
(import x/codec/pdf)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/hello.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def font (Pdf lookup f (Pdf lookup f (Pdf lookup f (first (Pdf pages f)) "Resources") "Font") "F1"))
(def about (Pdf lookup f font "FontDescriptor"))
(def program (Pdf lookup f about "FontFile"))
; A name's or a real number's text.
(def text (fn (_ x) (first (rest x))))
(def get (fn (_ x key) (Pdf lookup f x key)))
(write (list (list (text (get font "Subtype")) (text (get font "BaseFont")) (get font "FirstChar") (get font "LastChar")
                   (text (List ref 60 (rest (get font "Widths")))) (List ref 54 (rest (get font "Widths"))))
             (list (text (get about "FontName")) (get about "Flags") (rest (get about "FontBBox")) (get about "ItalicAngle")
                   (get about "StemV"))
             (list (get program "Length1") (< (get program "Length2") 30900) (get program "Length3") (text (get program "Filter"))
                   (< (get program "Length") 35732))
             (Bytes same? (Bytes sub (Pdf data f program) 0 4287) (Bytes sub (Bytes of-file "resources/type1/cmr10.pfb") 6 4287))))
```
---
    (("Type1" "QVNWZR+CMR10" 12 111 "750.002" 0) ("QVNWZR+CMR10" 4 (-40 -250 1009 750) 0 69) (4287 #t 545 "FlateDecode" #t) #t)

### the font's subroutines: the first four, and of the rest only those the characters set call

`t1disasm` shows cmr10.pfb with 102 subroutines.  Its characters fi, A,
H, V, e, l and o call 0, 1, 2, 5, 6, 67 and 68, and 4 to change hints,
and none of those calls another; 3 stays with the first four.  The
encrypted part is undone here as Adobe's Type 1 book undoes it, from the
key 55665, and the subroutines are read in order: `dup`, a number, a
length, `RD`, that many bytes, `NP`.

```tex
(import x/codec/pdf)
(import x/core/doors int+ int- int* int< int= int& int^ int>> char->int str-byte-ref str-byte-sub)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/hello.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def font (Pdf lookup f (Pdf lookup f (Pdf lookup f (first (Pdf pages f)) "Resources") "Font") "F1"))
(def program (Pdf lookup f (Pdf lookup f font "FontDescriptor") "FontFile"))
(def data (Pdf data f program))
(def n (Pdf lookup f program "Length2"))
(def plain
  ((fn (_ w)
     ((fn (self i r)
        (unless (int= i n)
          ((fn (_ c) (Bytes put-u8 w (int^ c (int>> r 8))) (self (int+ i 1) (int& (int+ (int* (int+ c r) 52845) 22719) 65535)))
           (char->int (str-byte-ref (first data) (int+ (int+ (first (rest data)) 4287) i))))))
      0 55665)
     (Bytes written w))
   (Bytes writer)))
; The number at I of the undone part, and where it ends.
(def number
  (fn (_ i)
    ((fn (self j x)
       ((fn (_ c) (if (if (int< 47 c) (int< c 58) #f) (self (int+ j 1) (int+ (int* 10 x) (int- c 48))) (list x j)))
        (Bytes ref plain j)))
     i 0)))
(write
  ((fn (self i out)
     (if (Bytes same? (Bytes sub plain i 4) (Bytes of "dup "))
         ((fn (_ k)
            ((fn (_ l) (self (int+ (int+ (first (rest l)) 8) (first l)) (pair (first k) out)))
             (number (int+ 1 (first (rest k))))))
          (number (int+ i 4)))
         (List reverse out)))
   ((fn (past i) (if (int< 32 (Bytes ref plain i)) i (past (int+ i 1)))) (int+ (Bytes find plain "/Subrs 102 array") 16))
   ()))
```
---
    (0 1 2 3 4 5 6 67 68)

## a file

### two sizes of one font are one font of the PDF file, selected at each size; a page for each page of the DVI file; an italic font beside an upright one

`dvitype` counts 2 pages in boxes.dvi, with cmr10 at 655360 and at
1310720, and 14 pages in pages.dvi, with cmr10 and cmti10.  A name is
read after its six letters and the plus sign.

```tex
(import x/codec/pdf)
(import x/core/doors str-byte-sub str-byte-len)
(def bare (fn (_ s) (str-byte-sub s 7 (- (str-byte-len s) 7))))
(def open
  (fn (_ name)
    ((fn (_ made) (Pdf open (first made) (Bytes length made)))
     (Bytes copy (pdf-of-dvi (Bytes of-file (Str8 append "tests/fixtures/" name ".dvi")) (tex-font-finder (list "resources/tfm/"))
                             (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))))
(def fonts
  (fn (_ f)
    (List map (fn (_ entry) (list (first entry) (bare (first (rest (Pdf lookup f (rest entry) "BaseFont"))))
                                  (Pdf lookup f (Pdf lookup f (rest entry) "FontDescriptor") "Flags")))
              (rest (Pdf lookup f (Pdf lookup f (first (Pdf pages f)) "Resources") "Font")))))
(def sizes
  (fn (_ f page)
    ((fn (self l last out)
       (match ((null? l) (List reverse out))
              ((equal? (first l) (list (lit op) "Tf")) (self (rest l) () (pair last out)))
              (#t (self (rest l) (first l) out))))
     ((fn (_ r) (Pdf read (first r) (first (rest r)) (first (rest (rest r))))) (Pdf data f (Pdf lookup f page "Contents")))
     () ())))
(def boxes (open "boxes"))
(def pages (open "pages"))
(write (list (list (List length (Pdf pages boxes)) (fonts boxes) (sizes boxes (first (Pdf pages boxes))))
             (list (List length (Pdf pages pages)) (fonts pages))))
```
---
    ((2 (("F1" "CMR10" 4)) (655360 1310720 655360)) (14 (("F1" "CMR10" 4) ("F2" "CMTI10" 68))))

### a rule is a rectangle filled, its lower left corner where the DVI file's reader is

Page 10 of vbox.dvi moves 131072 down and puts a rule 131072 high and
819202 wide; down is the negative of up.

```tex
(import x/codec/pdf)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/vbox.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def rules
  (fn (_ page)
    ((fn (self l held out)
       (match ((null? l) (List reverse out))
              ((equal? (first l) (list (lit op) "re")) (self (rest l) () (pair (List reverse held) out)))
              ((pair? (first l)) (self (rest l) () out))
              (#t (self (rest l) (pair (first l) held) out))))
     ((fn (_ r) (Pdf read (first r) (first (rest r)) (first (rest (rest r))))) (Pdf data f (Pdf lookup f page "Contents")))
     () ())))
(write (list (List length (Pdf pages f)) (rules (List ref 9 (Pdf pages f)))))
```
---
    (41 ((0 -131072 819202 131072)))

## what a reader copies

### a font's map from its codes to Unicode: each character set, under the name the Type 1 file gives it, with the ligature fi as its two letters

`t1disasm` shows cmr10.pfb naming character 12 `fi`, and 65, 72, 86,
101, 108 and 111 by their letters A, H, V, e, l and o.  A letter is its
own ASCII code, and fi is f and i, 0066 and 0069.

```tex
(import x/codec/pdf)
(import x/core/doors str-byte-sub)
(def made (Bytes copy (pdf-of-dvi (Bytes of-file "tests/fixtures/hello.dvi") (tex-font-finder (list "resources/tfm/"))
                                  (tex-outline-finder (list "resources/type1/")) "x-tex" (pdf-paper "letter"))))
(def f (Pdf open (first made) (Bytes length made)))
(def font (Pdf lookup f (Pdf lookup f (Pdf lookup f (first (Pdf pages f)) "Resources") "Font") "F1"))
(write ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Pdf data f (Pdf lookup f font "ToUnicode"))))
```
---
    "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n1 begincodespacerange\n<00> <FF>\nendcodespacerange\n7 beginbfchar\n<0C> <00660069>\n<41> <0041>\n<48> <0048>\n<56> <0056>\n<65> <0065>\n<6C> <006C>\n<6F> <006F>\nendbfchar\nendcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n"

### a glyph's name to its characters: the Adobe Glyph List's value; a name TeX's fonts alone have; a name that ends in a size; an old style figure as the figure; and a piece of a sign, which is no character

The Adobe Glyph List has Gamma at 0393.  `lscript` is the script l of
cmmi10, U+2113.  cmex10 names its characters 0 and 88 `parenleftbig` and
`summationdisplay`: a left parenthesis, 0028, and the list's summation,
2211.  cmmi10's character 48 is `zerooldstyle`, the figure 0, 0030.
`radicaltp` is the corner a tall radical sign is built from.

```tex
(import tex/glyphs glyph-unicode)
(write (List map (fn (_ name) (glyph-unicode name)) (list "Gamma" "lscript" "parenleftbig" "summationdisplay" "zerooldstyle" "radicaltp")))
```
---
    ("0393" "2113" "0028" "2211" "0030" ())

## what cannot be made

### a font with no Type 1 file, and bytes that are no DVI file

```tex
(def run (fn (_ dvi) (guard (e (list (e msg) (e data)))
  (pdf-of-dvi dvi (tex-font-finder (list "resources/tfm/")) (fn (_ name) ()) "x-tex" (pdf-paper "letter")))))
(write (list (run (Bytes of-file "tests/fixtures/hello.dvi")) (run (Bytes of "not a DVI file at all"))))
```
---
    (("No Type 1 file for the font" "cmr10") ("DVI file does not begin with a preamble" ()))
