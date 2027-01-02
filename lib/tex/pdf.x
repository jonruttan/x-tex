; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/pdf.x -- a DVI file as a PDF file
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; TeX's output is its DVI file, and a PDF file is made from that: the
; DVI commands are obeyed as a printer's driver obeys them, and every
; character and rule goes where the DVI file puts it.
;
; A page's contents are written in the DVI file's own units.  The page
; begins with a matrix that makes one unit of its space one of the DVI
; file's, scaled by the magnification, with the origin an inch from the
; left and the top of the paper; a place is then the whole numbers the
; DVI file holds, across and up, and a font's size the scaled points of
; its \font.
;
; The characters of a line in one font are one array of strings.  A PDF
; reader moves by a character's width from the font's table, thousandths
; of the font's size, where TeX moves by the width in the TFM file; the
; table here holds the TFM widths to a thousandth of that, and a number
; between two strings moves the reader to where TeX is whenever the two
; differ by half a thousandth of the size or more, the space
; between words included.  The number is a whole one, and what it leaves
; is kept, so the difference never adds up.
;
; The PDF reader's place is counted in millionths of a DVI unit, which
; takes a word of 64 bits.
;
; A font is the Type 1 program of its name, cut to the characters the
; file sets (tex/type1), and a file says of each font it uses what
; tex/type1 reads from the program.  A font that cannot be cut is carried
; whole.  The codes of a string are the font's own, so no encoding is
; named.
;
; A \special that asks for a colour (tex/colour) or makes a link (tex/link)
; is obeyed, and any other passed over.  The colour is set when the next
; character or rule is, so words in one colour stay one array.  A colour
; goes on over a page until it is popped, where a PDF page begins in
; black.
;
; A link is the areas its characters and rules take up, one for each box
; its text is in: TeX puts a line in a box of its own, so a link broken
; over lines is an area on each.  A link goes on over a page as a colour
; does.
(module tex/pdf)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import x/codec/deflate)
(import x/type/err)
(import x/type/dict)
(import tex/tfm tfm-load tfm-char? tfm-width tfm-first tfm-last)
(import tex/type1 type1-load type1-name type1-bbox type1-italic type1-fixed? type1-stem type1-program type1-subset type1-encoded)
(import tex/glyphs glyph-unicode)
(import tex/colour special-colour)
(import tex/link special-link link-uri)
(import x/core/doors int+ int- int* int/ int% int< int= str-byte-sub str-byte-len obj-same?)

(def %bad (fn (_ what) (Err raise (lit dvi) (Str8 append "DVI file " what) ())))

; How many commands of the DVI file are obeyed between two collections:
; the figure tex/state measured for TeX's own commands.
(def %collect-every 500)

; The colour a PDF page begins in.
(def %black "0 g")

; --- numbers -----------------------------------------------------------------

; The fraction NUM/DEN, less than one, to sixteen places.
(def %fraction
  (fn (_ num den)
    ((fn (self r n out) (if (int= n 0) (Str8 append "0." out) (self (int% (int* r 10) den) (int- n 1) (Str8 append out (Str8 str (int/ (int* r 10) den))))))
     num 16 "")))

; The first PLACES digits of the fraction NUM/DEN, as a whole number.
(def %digits
  (fn (_ num den places)
    ((fn (self r n out) (if (int= n 0) out (self (int% (int* r 10) den) (int- n 1) (int+ (int* out 10) (int/ (int* r 10) den)))))
     num places 0)))

; N thousandths as a number: -1500 is -1.5.
(def %thousandths
  (fn (_ n)
    ((fn (_ a)
       ((fn (_ whole part)
          (Str8 append (if (int< n 0) "-" "") (Str8 str whole)
            (match ((int= part 0) "")
                   ((int= 0 (int% part 100)) (Str8 append "." (Str8 str (int/ part 100))))
                   ((int= 0 (int% part 10)) (Str8 append "." (if (int< part 100) "0" "") (Str8 str (int/ part 10))))
                   (#t (Str8 append "." (match ((int< part 10) "00") ((int< part 100) "0") (#t "")) (Str8 str part))))))
        (int/ a 1000) (int% a 1000)))
     (if (int< n 0) (int- 0 n) n))))

; A / B to the nearest whole number, B positive.
(def %nearest
  (fn (_ a b) (if (int< a 0) (int- 0 (int/ (int+ (int- 0 a) (int/ b 2)) b)) (int/ (int+ a (int/ b 2)) b))))

; The papers by name, across and down in tenths of a millimetre: the ISO
; 216 sizes, and the American 8 1/2 by 11 and 14 inches.
(def %papers
  (list (list "letter" 2159 2794) (list "legal" 2159 3556)
        (list "a3" 2970 4200) (list "a4" 2100 2970) (list "a5" 1480 2100)))

(def pdf-papers (List map first %papers))

; The paper NAME as pdf-of-dvi takes it: (WIDTH HEIGHT) in thousandths of
; PDF's unit, 1/72 inch, which is 254/72 tenths of a millimetre.  nil for
; a name that is none of pdf-papers.
(def pdf-paper
  (fn (_ name)
    ((fn (self l)
       (match ((null? l) ())
              ((str=? (Str8 downcase name) (first (first l)))
                (List map (fn (_ tenths) (%nearest (int* tenths 72000) 254)) (rest (first l))))
              (#t (self (rest l)))))
     %papers)))

(def %hex "0123456789abcdef")
(def %put-hex!
  (fn (_ w c)
    (Bytes put-u8 w (Bytes ref (list %hex 0 16) (int/ c 16)))
    (Bytes put-u8 w (Bytes ref (list %hex 0 16) (int% c 16)))))

; --- a font's part ------------------------------------------------------------

; The characters marked in USED, a vector of 256, lowest first.
(def %marked
  (fn (_ used) ((fn (self c out) (if (int< c 0) out (self (int- c 1) (if (vref c used) (pair c out) out)))) 255 ())))

; The six capital letters that go before the name of a font's part (PDF
; 32000-1, 9.6.4): the same for the same characters CODES, and as good
; as never the same for others.  They are a number in base 26 that each
; code in turn multiplies by 31 and adds itself to, kept below 26^6.
(def %tag
  (fn (_ codes)
    ((fn (letters h k text)
       (if (int= k 6) text
           (letters (int/ h 26) (int+ k 1) (Str8 append text (str-byte-sub "ABCDEFGHIJKLMNOPQRSTUVWXYZ" (int% h 26) 1)))))
     ((fn (self l h) (if (null? l) h (self (rest l) (int% (int+ (int* h 31) (int+ 1 (first l))) 308915776)))) codes 0)
     0 "")))

; --- what a reader copies ------------------------------------------------------

; The characters of CODES that font T1's names say the Unicode of, each
; as a line of a bfchar list: "<0C> <00660069>".
(def %capitals "0123456789ABCDEF")
(def %unicodes
  (fn (_ t1 codes)
    (if (null? codes) ()
        ((fn (_ name)
           ((fn (_ value)
              (if (null? value) (%unicodes t1 (rest codes))
                  (pair (Str8 append "<" (str-byte-sub %capitals (int/ (first codes) 16) 1) (str-byte-sub %capitals (int% (first codes) 16) 1)
                                     "> <" value ">\n")
                        (%unicodes t1 (rest codes)))))
            (if (null? name) () (glyph-unicode name))))
         (type1-encoded t1 (first codes))))))

; A ToUnicode CMap (PDF 32000-1, 9.10.3) of the LINES %unicodes answers:
; codes of one byte, and the lines in lists of a hundred at most, which
; is all a list may hold.
(def %cmap
  (fn (_ lines)
    (Str8 append
      "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n"
      "/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n"
      "/CMapName /Adobe-Identity-UCS def\n/CMapType 2 def\n"
      "1 begincodespacerange\n<00> <FF>\nendcodespacerange\n"
      ((fn (lists l k taken out)
         (if (if (null? l) #t (int= k 100))
             ((fn (_ so-far) (if (null? l) so-far (lists l 0 () so-far)))
              (if (int= k 0) out
                  (Str8 append out (Str8 str k) " beginbfchar\n" (Str8 join "" (List reverse taken)) "endbfchar\n")))
             (lists (rest l) (int+ k 1) (pair (first l) taken) out)))
       lines 0 () "")
      "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n")))

; --- the DVI file ------------------------------------------------------------

; The N bytes at AT of the region R as a number, signed when SIGNED?.
(def %number
  (fn (_ r at n signed?)
    ((fn (self i x) (if (int= i n) x (self (int+ i 1) (int+ (int* 256 x) (Bytes ref r (int+ at i))))))
     1
     ((fn (_ b) (if (if signed? (int< 127 b) #f) (int- b 256) b)) (Bytes ref r at)))))

; The DVI file DVI, a region, as the bytes of a PDF file, a region.
; FIND-TFM and FIND-PFB answer the bytes of a font's metric file and of
; its Type 1 file from the font's name, or nil; PRODUCER names the
; program in the file, and PAPER is its pages' size, as pdf-paper answers
; it.
(def pdf-of-dvi
  (fn (_ dvi find-tfm find-pfb producer paper)
    (def out (Bytes writer))
    ; Where each object is in the file, the first at 1, and how many
    ; objects are promised.
    (def offsets (Dict make))
    (def promised (Vector of 3))
    (def promise! (fn (_) (vset! 0 (int+ 1 (vref 0 promised)) promised) (vref 0 promised)))
    (def begin! (fn (_ n) (offsets set! n (Bytes size out)) (Bytes put out (Str8 append (Str8 str n) " 0 obj\n"))))
    (def end! (fn (_) (Bytes put out "endobj\n")))
    (def object! (fn (_ n text) (begin! n) (Bytes put out text) (Bytes put out "\n") (end!)))
    ; A stream object N with the entries ENTRIES in its dictionary and
    ; the bytes of REGIONS, compressed as zlib compresses (PDF's
    ; FlateDecode).  What the compressor leaves behind it is freed here.
    (def stream!
      (fn (_ n entries regions)
        (def plain (Bytes writer))
        ((fn (each l) (unless (null? l) (do (Bytes put plain (first l)) (each (rest l))))) regions)
        (def packed
          ((fn (_ r) (Deflate zlib (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written plain)))
        (begin! n)
        (Bytes put out
          (Str8 append "<< " entries "/Filter /FlateDecode /Length " (Str8 str (first (rest packed))) " >>\nstream\n"))
        (Bytes put out (list (first packed) 0 (first (rest packed))))
        (Bytes put out "\nendstream\n")
        (end!)
        (Heap collect)))

    (Bytes put out "%PDF-1.4\n%")
    (Bytes put-u8 out 226) (Bytes put-u8 out 227) (Bytes put-u8 out 207) (Bytes put-u8 out 211)
    (Bytes put out "\n")

    ; --- fonts ---
    ; A font of the PDF file by its name, a vector: its number among the
    ; page's resources, its metrics a thousand points high, the characters
    ; of it that are set, and its object's number once that is written.
    ; And a font of the DVI file by its number: (NAME SIZE
    ; METRICS-AT-THAT-SIZE).
    (def named (Vector of ()))
    (def named-get
      (fn (_ name)
        ((fn (self l) (match ((null? l) ()) ((str=? name (first (first l))) (rest (first l))) (#t (self (rest l)))))
         (vref 0 named))))
    (def names (Vector of ()))
    (def numbered (Dict make))
    (def metrics
      (fn (_ name size)
        ((fn (_ file) (if (null? file) (Err raise (lit dvi) "Font metric file not found" name) (tfm-load name file size)))
         (find-tfm name))))
    (def font-named
      (fn (_ name)
        ((fn (_ got)
           (if (null? got)
               ((fn (_ f)
                  (vset! 0 (pair (pair name f) (vref 0 named)) named)
                  (vset! 0 (pair name (vref 0 names)) names)
                  f)
                (Vector of (int+ 1 ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) (vref 0 names) 0))
                           (metrics name 65536000) (Vector make 256 #f) ()))
               got))
         (named-get name))))
    (def width-of (fn (_ font c) (%nearest (int* (tfm-width font c) 1000) 65536)))

    ; --- a page ---
    (def pages (Vector of ()))
    (def resources (promise!))
    ; The matrix of a page for the magnification MAG, with NUM and DEN of
    ; the file's preamble: a unit is NUM/DEN tenths of a micron, and 1/72
    ; inch is 254000/72 of them.
    (def matrix
      (fn (_ num den mag)
        ((fn (_ scale)
           (Str8 append scale " 0 0 " scale " 72 " (%thousandths (int- (first (rest paper)) 72000)) " cm\n"))
         (%fraction (int* (int* num 72) mag) (int* (int* den 254000) 1000)))))

    (def len (Bytes length dvi))
    (when (int< len 15) (%bad "is too short"))
    (unless (int= 247 (Bytes ref dvi 0)) (%bad "does not begin with a preamble"))
    (unless (int= 2 (Bytes ref dvi 1)) (%bad "is not of the kind TeX writes"))
    (def cm (matrix (%number dvi 2 4 #f) (%number dvi 6 4 #f) (%number dvi 10 4 #f)))
    (def comment (str-byte-sub (first dvi) (int+ (first (rest dvi)) 15) (Bytes ref dvi 14)))
    ; A unit in thousandths of 1/72 inch, times 10^10; and a place across
    ; and a place down, as the page has them from its lower left corner.
    (def unit
      (%digits (int* (int* (%number dvi 2 4 #f) 72) (%number dvi 10 4 #f)) (int* (int* (%number dvi 6 4 #f) 254000) 1000) 13))
    (def across (fn (_ h) (%thousandths (int+ 72000 (%nearest (int* h unit) 10000000000)))))
    (def up (fn (_ v) (%thousandths (int- (int- (first (rest paper)) 72000) (%nearest (int* v unit) 10000000000)))))

    ; The page being written: its contents, and the state of the reader
    ; of the DVI file and of the reader of the PDF file.
    (def page (Vector of ()))
    ; (H V W X Y Z)
    (def at (Vector of 0 0 0 0 0 0))
    (def stack (Vector of ()))
    ; The DVI font current, or nil.
    (def font (Vector of ()))
    ; (IN-TEXT? RUN-OPEN? RUN-V RUN-FONT PLACE TF): whether a text
    ; object is open, and an array of strings in it; the line and the DVI
    ; font of that array; where the PDF reader is after it, in millionths
    ; of a unit; and the font and size last selected, (NUMBER . SIZE).
    (def text (Vector of #f #f 0 () 0 ()))
    (def put! (fn (_ s) (Bytes put (vref 0 page) s)))
    (def close-run! (fn (_) (when (vref 1 text) (do (put! ">] TJ\n") (vset! 1 #f text)))))
    (def close-text! (fn (_) (close-run!) (when (vref 0 text) (do (put! "ET\n") (vset! 0 #f text)))))

    ; (NOW SHOWN PUSHED): the operator of the colour that is to be, that of
    ; the colour the PDF reader has, and the colours the pops go back to.
    (def colour (Vector of %black %black ()))
    (def show-colour!
      (fn (_)
        (unless (str=? (vref 0 colour) (vref 1 colour))
          (do (close-run!)
              (put! (Str8 append (vref 0 colour) "\n"))
              (vset! 1 (vref 0 colour) colour)))))
    ; --- links ---
    ; (OPEN AREAS WAITING DEPTH): the anchors open, the innermost first;
    ; the areas of this page, each (TARGET LEFT TOP RIGHT BOTTOM) in the
    ; DVI file's units, down from the top; the names of places with nothing
    ; set after them yet; and how many pushes the DVI reader is inside.
    ; An anchor that is a link is a vector, (TARGET DEPTH AREA), DEPTH the
    ; pushes it was opened inside and AREA what it has covered since its
    ; box began; one that is only a place is nil.
    (def links (Vector of () () () 0))
    ; The places by name, each (PAGE TOP); those of this page, (NAME TOP);
    ; and the areas of the pages done, (OBJECT . AREAS).
    (def places (Dict make))
    (def here (Vector of ()))
    (def linked (Vector of ()))
    (def end-area!
      (fn (_ link)
        (unless (null? (vref 2 link))
          (do (vset! 1 (pair (pair (vref 0 link) (vref 2 link)) (vref 1 links)) links)
              (vset! 2 () link)))))
    ; The names waiting are of a place as high as TOP.
    (def place-waiting!
      (fn (_ top)
        ((fn (each l) (unless (null? l) (do (vset! 0 (pair (list (first l) top) (vref 0 here)) here) (each (rest l)))))
         (vref 2 links))
        (vset! 2 () links)))
    ; Something is set from LEFT to RIGHT and TOP to BOTTOM, in a line as
    ; high as LINE.
    (def cover!
      (fn (_ left top right bottom line)
        (unless (null? (vref 2 links)) (place-waiting! line))
        ((fn (_ link)
           (unless (null? link)
             (unless (int< (vref 3 links) (vref 1 link))
               (vset! 2
                 ((fn (_ area)
                    (if (null? area) (list left top right bottom)
                        ((fn (_ l t r b)
                           (list (if (int< left l) left l) (if (int< top t) top t) (if (int< r right) right r) (if (int< b bottom) bottom b)))
                         (first area) (first (rest area)) (first (rest (rest area))) (first (rest (rest (rest area)))))))
                  (vref 2 link))
                 link))))
         ((fn (self l) (match ((null? l) ()) ((null? (first l)) (self (rest l))) (#t (first l)))) (vref 0 links)))))
    ; A box has ended: an area is no wider than the box it is in.
    (def end-box!
      (fn (_)
        ((fn (each l)
           (unless (null? l)
             (do (unless (null? (first l)) (when (int< (vref 3 links) (vref 1 (first l))) (end-area! (first l))))
                 (each (rest l)))))
         (vref 0 links))))
    (def link!
      (fn (_ asked)
        (match
          ((eq? (first asked) (lit close))
            (unless (null? (vref 0 links))
              (do (unless (null? (first (vref 0 links))) (end-area! (first (vref 0 links))))
                  (vset! 0 (rest (vref 0 links)) links))))
          (#t
            ((fn (_ href name)
               (unless (null? name) (vset! 2 (pair name (vref 2 links)) links))
               (vset! 0 (pair (if (null? href) () (Vector of href (vref 3 links) ())) (vref 0 links)) links))
             (first (rest asked)) (first (rest (rest asked))))))))
    ; The links of the page NUMBER are put by, and the answer is what the
    ; page says of them.
    (def end-links!
      (fn (_ number)
        (unless (null? (vref 2 links)) (place-waiting! (vref 1 at)))
        ((fn (each l)
           (unless (null? l)
             (do (when (null? (places get (first (first l)))) (places set! (first (first l)) (list number (first (rest (first l))))))
                 (each (rest l)))))
         (List reverse (vref 0 here)))
        (vset! 0 () here)
        ((fn (each l) (unless (null? l) (do (unless (null? (first l)) (end-area! (first l))) (each (rest l))))) (vref 0 links))
        (if (null? (vref 1 links)) ""
            ((fn (_ object)
               (vset! 0 (pair (pair object (List reverse (vref 1 links))) (vref 0 linked)) linked)
               (vset! 1 () links)
               (Str8 append " /Annots " (Str8 str object) " 0 R"))
             (promise!)))))
    ; What a link to HREF does, or nil when it is to a place the file does
    ; not have.  A place is shown from its line down.
    (def action
      (fn (_ href)
        (if (if (int= 0 (str-byte-len href)) #f (str=? "#" (str-byte-sub href 0 1)))
            ((fn (_ place)
               (if (null? place) ()
                   (Str8 append "/Dest [" (Str8 str (first place)) " 0 R /XYZ null " (up (first (rest place))) " null]")))
             (places get (str-byte-sub href 1 (int- (str-byte-len href) 1))))
            (Str8 append "/A << /S /URI /URI (" (link-uri href) ") >>"))))

    ; The words of a \special.  A push of a colour that is not known leaves
    ; the colour as it is, and has its pop all the same.  A colour set
    ; with no push ends those pushed, as it does for dvips.
    (def special!
      (fn (_ words)
        ((fn (_ asked)
           (if (null? asked) ((fn (_ asked) (unless (null? asked) (link! asked))) (special-link words))
             ((fn (_ verb operator)
                (match
                  ((eq? verb (lit pop))
                    (unless (null? (vref 2 colour))
                      (do (vset! 0 (first (vref 2 colour)) colour)
                          (vset! 2 (rest (vref 2 colour)) colour))))
                  (#t
                    (do (vset! 2 (if (eq? verb (lit push)) (pair (vref 0 colour) (vref 2 colour)) ()) colour)
                        (unless (null? operator) (vset! 0 operator colour))))))
              (first asked) (rest asked))))
         (special-colour words))))

    ; Character C of the current font is set where the DVI reader is.
    (def char!
      (fn (_ c)
        (def f (vref 0 font))
        (when (null? f) (%bad "sets a character before it selects a font"))
        (def pdf-font (font-named (first f)))
        (def size (first (rest f)))
        (show-colour!)
        (unless (vref 0 text) (do (put! "BT\n") (vset! 0 #t text)))
        (match
          ((if (vref 1 text) (if (int= (vref 2 text) (vref 1 at)) (obj-same? (vref 3 text) f) #f) #f)
            ; The same line and font: the reader is moved when it is not
            ; where TeX is.
            ((fn (_ a)
               (unless (int= a 0)
                 (do (put! (Str8 append ">" (Str8 str a) "<"))
                     (vset! 4 (int- (vref 4 text) (int* (int* a size) 1000)) text))))
             (%nearest (int- (vref 4 text) (int* (vref 0 at) 1000000)) (int* size 1000))))
          (#t
            (do (close-run!)
                ((fn (_ tf)
                   (unless (if (null? tf) #f (if (int= (first tf) (vref 0 pdf-font)) (int= (rest tf) size) #f))
                     (do (put! (Str8 append "/F" (Str8 str (vref 0 pdf-font)) " " (Str8 str size) " Tf\n"))
                         (vset! 5 (pair (vref 0 pdf-font) size) text))))
                 (vref 5 text))
                (put! (Str8 append "1 0 0 1 " (Str8 str (vref 0 at)) " " (Str8 str (int- 0 (vref 1 at))) " Tm [<"))
                (vset! 1 #t text)
                (vset! 2 (vref 1 at) text)
                (vset! 3 f text)
                (vset! 4 (int* (vref 0 at) 1000000) text))))
        (unless (if (null? (vref 0 links)) (null? (vref 2 links)) #f)
          ((fn (_ m h v)
             (cover! h (int- v (tfm-height m c)) (int+ h (tfm-width m c)) (int+ v (tfm-depth m c)) (int- v size)))
           (first (rest (rest f))) (vref 0 at) (vref 1 at)))
        (%put-hex! (vref 0 page) c)
        (when (int< c 256) (vset! c #t (vref 2 pdf-font)))
        (vset! 4 (int+ (vref 4 text) (int* (width-of (vref 1 pdf-font) c) size)) text)))

    ; A rule HIGH by WIDE with its lower left corner where the DVI reader
    ; is, when it has any size.
    (def rule!
      (fn (_ high wide)
        (when (if (int< 0 high) (int< 0 wide) #f)
          (do (close-text!)
              (show-colour!)
              (put! (Str8 append (Str8 str (vref 0 at)) " " (Str8 str (int- 0 (vref 1 at))) " " (Str8 str wide) " "
                                 (Str8 str high) " re f\n"))
              (cover! (vref 0 at) (int- (vref 1 at) high) (int+ (vref 0 at) wide) (vref 1 at) (int- (vref 1 at) high))))))

    (def end-page!
      (fn (_)
        (close-text!)
        ((fn (_ contents number)
           (stream! contents "" (list (Bytes of cm) (Bytes written (vref 0 page))))
           (object! number
             (Str8 append "<< /Type /Page /Parent 2 0 R /Resources " (Str8 str resources) " 0 R /Contents "
                          (Str8 str contents) " 0 R" (end-links! number) " >>"))
           (vset! 0 (pair number (vref 0 pages)) pages))
         (promise!) (promise!))))

    ; A font of the DVI file is defined, its number N; I is where the last
    ; byte of that number is.  The answer is where the next command is.
    (def define-font!
      (fn (_ n i)
        ((fn (_ size area name)
           (when (null? (numbered get n))
             ((fn (_ name) (numbered set! n (list name size (metrics name size))))
              (str-byte-sub (first dvi) (int+ (first (rest dvi)) (int+ (int+ i 15) area)) name)))
           (int+ (int+ (int+ i 15) area) name))
         (%number dvi (int+ i 5) 4 #f) (Bytes ref dvi (int+ i 13)) (Bytes ref dvi (int+ i 14)))))

    (def move! (fn (_ k by) (vset! k (int+ (vref k at) by) at)))

    ; x frees nothing until it is asked to, so the converter asks as a run
    ; of TeX does (tex/state), and as often: a command of the DVI file
    ; leaves behind it what a command of TeX's does.
    (def work (Vector of 0))
    (def tick!
      (fn (_)
        (match ((int< (vref 0 work) %collect-every) (vset! 0 (int+ 1 (vref 0 work)) work))
               (#t (do (vset! 0 0 work) (Heap collect))))))

    ; The commands from I to the postamble (dvitype's reading of them).
    ((fn (self i)
       (when (not (int< i len)) (%bad "has no postamble"))
       (tick!)
       ((fn (_ op)
          ; The parameter of N bytes after the command.
          (def arg (fn (_ n signed?) (%number dvi (int+ i 1) n signed?)))
          (match
            ((int< op 128) (do (char! op) (move! 0 (tfm-width (first (rest (rest (vref 0 font)))) op)) (self (int+ i 1))))
            ((int< op 132)
              ((fn (_ c) (char! c) (move! 0 (tfm-width (first (rest (rest (vref 0 font)))) c)) (self (int+ (int+ i 2) (int- op 128))))
               (arg (int- op 127) #f)))
            ((int= op 132) (do (rule! (arg 4 #t) (%number dvi (int+ i 5) 4 #t)) (move! 0 (%number dvi (int+ i 5) 4 #t)) (self (int+ i 9))))
            ((int< op 137) (do (char! (arg (int- op 132) #f)) (self (int+ (int+ i 2) (int- op 133)))))
            ((int= op 137) (do (rule! (arg 4 #t) (%number dvi (int+ i 5) 4 #t)) (self (int+ i 9))))
            ((int= op 138) (self (int+ i 1)))
            ((int= op 139)
              (do (vset! 0 (Bytes writer) page)
                  ((fn (zero k) (when (int< k 6) (do (vset! k 0 at) (zero (int+ k 1))))) 0)
                  (vset! 0 () stack)
                  (vset! 3 0 links)
                  (vset! 0 () font)
                  (vset! 5 () text)
                  (vset! 1 %black colour)
                  (self (int+ i 45))))
            ((int= op 140) (do (end-page!) (self (int+ i 1))))
            ((int= op 141)
              (do (vset! 0 (pair (list (vref 0 at) (vref 1 at) (vref 2 at) (vref 3 at) (vref 4 at) (vref 5 at)) (vref 0 stack)) stack)
                  (vset! 3 (int+ (vref 3 links) 1) links)
                  (self (int+ i 1))))
            ((int= op 142)
              (do (when (null? (vref 0 stack)) (%bad "pops what it did not push"))
                  ((fn (each l k) (unless (null? l) (do (vset! k (first l) at) (each (rest l) (int+ k 1))))) (first (vref 0 stack)) 0)
                  (vset! 0 (rest (vref 0 stack)) stack)
                  (vset! 3 (int- (vref 3 links) 1) links)
                  (end-box!)
                  (self (int+ i 1))))
            ((int< op 147) (do (move! 0 (arg (int- op 142) #t)) (self (int+ (int+ i 1) (int- op 142)))))
            ((int= op 147) (do (move! 0 (vref 2 at)) (self (int+ i 1))))
            ((int< op 152) (do (vset! 2 (arg (int- op 147) #t) at) (move! 0 (vref 2 at)) (self (int+ (int+ i 1) (int- op 147)))))
            ((int= op 152) (do (move! 0 (vref 3 at)) (self (int+ i 1))))
            ((int< op 157) (do (vset! 3 (arg (int- op 152) #t) at) (move! 0 (vref 3 at)) (self (int+ (int+ i 1) (int- op 152)))))
            ((int< op 161) (do (move! 1 (arg (int- op 156) #t)) (self (int+ (int+ i 1) (int- op 156)))))
            ((int= op 161) (do (move! 1 (vref 4 at)) (self (int+ i 1))))
            ((int< op 166) (do (vset! 4 (arg (int- op 161) #t) at) (move! 1 (vref 4 at)) (self (int+ (int+ i 1) (int- op 161)))))
            ((int= op 166) (do (move! 1 (vref 5 at)) (self (int+ i 1))))
            ((int< op 171) (do (vset! 5 (arg (int- op 166) #t) at) (move! 1 (vref 5 at)) (self (int+ (int+ i 1) (int- op 166)))))
            ((int< op 239)
              ((fn (_ n)
                 ((fn (_ f) (when (null? f) (%bad "selects a font it does not define")) (vset! 0 f font)) (numbered get n))
                 (self (int+ (int+ i 1) (if (int< op 235) 0 (int- op 234)))))
               (if (int< op 235) (int- op 171) (arg (int- op 234) #f))))
            ((int< op 243)
              ((fn (_ start count)
                 (when (int< len (int+ start count)) (%bad "ends inside a \\special"))
                 (special! (str-byte-sub (first dvi) (int+ (first (rest dvi)) start) count))
                 (self (int+ start count)))
               (int+ (int+ i 1) (int- op 238)) (arg (int- op 238) #f)))
            ((int< op 247) (self (define-font! (arg (int- op 242) #f) (int+ i (int- op 242)))))
            ((int= op 247) (self (int+ (int+ i 15) (Bytes ref dvi (int+ i 14)))))
            ((int= op 248) ())
            (#t (%bad "holds a command that is none"))))
        (Bytes ref dvi i)))
     0)

    ; --- what the pages share ---
    ((fn (each l)
       (unless (null? l)
         (do ((fn (_ name f)
                ((fn (_ file)
                   (when (null? file) (Err raise (lit dvi) "No Type 1 file for the font" name))
                   ((fn (_ t1 dict descriptor program font used)
                      ; The font's part, or nil when it cannot be cut; then the
                      ; program, the name, and the first and last characters
                      ; the file says the widths of.
                      ((fn (_ codes)
                      ((fn (_ part)
                      ((fn (_ parts title low high)
                      ; What a reader takes each character for, in a stream of
                      ; its own, when the font's names say it of any.
                      (def unicodes (%unicodes t1 codes))
                      (def cmap-object (if (null? unicodes) () (promise!)))
                      (unless (null? unicodes) (stream! cmap-object "" (list (Bytes of (%cmap unicodes)))))
                      (stream! program
                        (Str8 append "/Length1 " (Str8 str (first parts)) " /Length2 " (Str8 str (first (rest parts)))
                                     " /Length3 " (Str8 str (first (rest (rest parts)))) " ")
                        (rest (rest (rest parts))))
                      ; Flags: a font of symbols, bit 3, since its codes are
                      ; its own; bit 1 for one of a fixed pitch, bit 7 for an
                      ; italic one.  PDF asks for an ascent, a descent and
                      ; a capital's height, which a Type 1 file does not
                      ; say: the bounding box's top and bottom stand for
                      ; them.
                      ((fn (_ box)
                         (object! descriptor
                           (Str8 append "<< /Type /FontDescriptor /FontName /" title " /Flags "
                             (Str8 str (int+ 4 (int+ (if (type1-fixed? t1) 1 0) (if (str=? (type1-italic t1) "0") 0 64))))
                             " /FontBBox [" (Str8 join " " box) "] /ItalicAngle " (type1-italic t1) " /Ascent "
                             (first (rest (rest (rest box)))) " /Descent " (first (rest box)) " /CapHeight "
                             (first (rest (rest (rest box)))) " /StemV " (if (null? (type1-stem t1)) "0" (type1-stem t1))
                             " /FontFile " (Str8 str program) " 0 R >>")))
                       (type1-bbox t1))
                      (object! dict
                        (Str8 append "<< /Type /Font /Subtype /Type1 /BaseFont /" title " /FirstChar "
                          (Str8 str low) " /LastChar " (Str8 str high) " /Widths ["
                          (Str8 join " "
                            ((fn (self c)
                               (if (int< high c) ()
                                   (pair (if (if (tfm-char? font c) (if (null? part) #t (vref c used)) #f)
                                             (%thousandths (width-of font c))
                                             "0")
                                         (self (int+ c 1)))))
                             low))
                          "] /FontDescriptor " (Str8 str descriptor) " 0 R"
                          (if (null? cmap-object) "" (Str8 append " /ToUnicode " (Str8 str cmap-object) " 0 R")) " >>")))
                       (if (null? part) (type1-program t1) part)
                       (if (null? part) (type1-name t1) (Str8 append (%tag codes) "+" (type1-name t1)))
                       (if (null? part) (tfm-first font) (first codes))
                       (if (null? part) (tfm-last font) ((fn (self l) (if (null? (rest l)) (first l) (self (rest l)))) codes))))
                       (type1-subset t1 codes)))
                       (%marked used))
                      (vset! 3 dict f))
                    (type1-load name file) (promise!) (promise!) (promise!) (vref 1 f) (vref 2 f)))
                 (find-pfb name)))
              (first l) (named-get (first l)))
             (each (rest l)))))
     (List reverse (vref 0 names)))
    ; The links: each page's list of them, and each an object.  They have
    ; no border; what shows a link is the colour its text is given.
    ((fn (each l)
       (unless (null? l)
         (do (object! (first (first l))
               (Str8 append "["
                 (Str8 join " "
                   ((fn (self areas)
                      (if (null? areas) ()
                          ((fn (_ does area)
                             (if (null? does) (self (rest areas))
                                 ((fn (_ number)
                                    (object! number
                                      (Str8 append "<< /Type /Annot /Subtype /Link /Border [0 0 0] /Rect [" (across (first area)) " "
                                        (up (first (rest (rest (rest area))))) " " (across (first (rest (rest area)))) " "
                                        (up (first (rest area))) "] " does " >>"))
                                    (pair (Str8 append (Str8 str number) " 0 R") (self (rest areas))))
                                  (promise!))))
                           (action (first (first areas))) (rest (first areas)))))
                    (rest (first l))))
                 "]"))
             (each (rest l)))))
     (List reverse (vref 0 linked)))
    (object! resources
      (Str8 append "<< /Font << "
        (Str8 join " "
          (List map
            (fn (_ name) ((fn (_ f) (Str8 append "/F" (Str8 str (vref 0 f)) " " (Str8 str (vref 3 f)) " 0 R")) (named-get name)))
            (List reverse (vref 0 names))))
        " >> /ProcSet [/PDF /Text] >>"))
    (object! 2
      (Str8 append "<< /Type /Pages /Kids ["
        (Str8 join " " (List map (fn (_ n) (Str8 append (Str8 str n) " 0 R")) (List reverse (vref 0 pages))))
        "] /Count " (Str8 str ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) (vref 0 pages) 0))
        " /MediaBox [0 0 " (%thousandths (first paper)) " " (%thousandths (first (rest paper))) "] >>"))
    (object! 1 "<< /Type /Catalog /Pages 2 0 R >>")
    ; The preamble's comment says when TeX ran: " TeX output
    ; 2026.12.30:0000" is D:20261230000000.
    (object! 3
      (Str8 append "<< /Producer (" producer ") /Creator (TeX)"
        (if (if (int= 27 (str-byte-len comment)) (str=? " TeX output " (str-byte-sub comment 0 12)) #f)
            (Str8 append " /CreationDate (D:" (str-byte-sub comment 12 4) (str-byte-sub comment 17 2) (str-byte-sub comment 20 2)
                         (str-byte-sub comment 23 4) "00)")
            "")
        " >>"))

    ; --- the cross-reference and the trailer ---
    ((fn (_ start total)
       (def ten (fn (_ n) ((fn (_ s) (Str8 append (str-byte-sub "0000000000" 0 (int- 10 (str-byte-len s))) s)) (Str8 str n))))
       (Bytes put out (Str8 append "xref\n0 " (Str8 str (int+ 1 total)) "\n0000000000 65535 f \n"))
       ((fn (each n) (unless (int< total n) (do (Bytes put out (Str8 append (ten (offsets get n)) " 00000 n \n")) (each (int+ n 1))))) 1)
       (Bytes put out
         (Str8 append "trailer\n<< /Size " (Str8 str (int+ 1 total)) " /Root 1 0 R /Info 3 0 R >>\nstartxref\n" (Str8 str start)
                      "\n%%EOF\n")))
     (Bytes size out) (vref 0 promised))
    (Bytes written out)))

(provide tex/pdf pdf-of-dvi pdf-paper pdf-papers)
