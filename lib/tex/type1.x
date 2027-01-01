; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/type1.x -- a Type 1 font's file
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A PFB file is a Type 1 font program in segments, each after a header of
; six bytes: 128, the segment's kind, and its length, least byte first.
; Kind 1 is text, kind 2 the font's encrypted part, and kind 3 ends the
; file.  A PDF file carries the program as three lengths of one stream:
; the text before the encrypted part, that part, and the text after it.
;
; The encrypted part is undone as Adobe's Type 1 book undoes it: each
; byte is its cipher byte less the high byte of a key that every cipher
; byte changes.  Undone, it is text again, with the shape of every
; character in it as a charstring: a name, a length, and that many bytes,
; themselves encrypted the same way under another key.
;
; What a PDF file says of a font beside the program is read here from the
; two texts.  And a font can be cut to the characters a file uses: the
; charstrings of the others are left out, the count before them is
; changed, and the part is encrypted again.  The subroutines are kept
; whole, and so is the first text, whose encoding still names characters
; that are gone; a reader meets those names only when it sets them.
;
; A charstring may build an accented letter from two others by name
; (seac).  None of the Computer Modern fonts does; a font that does is
; not cut.
(module tex/type1)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import x/type/err)
(import x/core/doors int+ int- int* int< int= int& int^ int>> char->int str-byte-ref str-byte-sub str-make str->ptr
        ptr-set!)

(def %bad (fn (_ what name) (Err raise (lit type1) (Str8 append "Type 1 file " what) name)))

; --- slots -------------------------------------------------------------------
(def %name 0)        ; /FontName, a string
(def %bbox 1)        ; /FontBBox, four numbers as they are written
(def %italic 2)      ; /ItalicAngle, as it is written
(def %fixed 3)       ; whether /isFixedPitch is true
(def %stem 4)        ; /StdVW, as it is written, or nil
(def %clear 5)       ; the regions of text before the encrypted part
(def %cipher 6)      ; the regions of the encrypted part
(def %trailer 7)     ; the regions of text after it
(def %plain 8)       ; the encrypted part undone, a region
(def %slots 9)

; The keys of the encrypted part and of a charstring, and how many bytes
; before each mean nothing (Adobe Type 1 Font Format, 7.1 and 7.2).
(def %eexec-key 55665)
(def %charstring-key 4330)
(def %lead 4)

(def %length (fn (_ regions) ((fn (self l n) (if (null? l) n (self (rest l) (int+ n (Bytes length (first l)))))) regions 0)))

(def %text (fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))))

; The byte at I of the buffer B.
(def %byte (fn (_ b i) (char->int (str-byte-ref b i))))

; N bytes from AT of the buffer SRC under KEY, undone when UNDO? and
; encrypted when not: a fresh buffer.  The key moves by the cipher byte,
; which is the byte read in one direction and the byte written in the
; other.
(def %crypt
  (fn (_ src at n key undo?)
    (def out (str-make (if (int< n 1) 1 n)))
    (def p (str->ptr out))
    ((fn (self i r)
       (if (int= i n) out
           ((fn (_ c)
              ((fn (_ o)
                 (ptr-set! p i o 1)
                 (self (int+ i 1) (int& (int+ (int* (int+ (if undo? c o) r) 52845) 22719) 65535)))
               (int^ c (int>> r 8))))
            (%byte src (int+ at i)))))
     0 key)))

(def %space? (fn (_ c) (if (int= c 32) #t (if (int= c 10) #t (if (int= c 13) #t (int= c 9))))))
(def %opener? (fn (_ c) (if (int= c 123) #t (if (int= c 91) #t (int= c 47)))))
(def %closer? (fn (_ c) (if (int= c 125) #t (int= c 93))))

; The first place at or after I of the buffer B, below N, that is no
; space; and the first that is one.
(def %past-space (fn (_ b i n) (if (if (int< i n) (%space? (%byte b i)) #f) (%past-space b (int+ i 1) n) i)))
(def %to-space (fn (_ b i n) (if (if (int< i n) (not (%space? (%byte b i))) #f) (%to-space b (int+ i 1) n) i)))

; The number the digits from I to J of B spell.
(def %digits
  (fn (_ b i j) ((fn (self i x) (if (int= i j) x (self (int+ i 1) (int+ (int* 10 x) (int- (%byte b i) 48))))) i 0)))

; The N words that follow KEY in the region R, strings, a brace, a
; bracket and a solidus before a word left out; nil when KEY is not
; there.
(def %after
  (fn (_ r key n)
    ((fn (_ at)
       (if (null? at) ()
           ((fn (self i n out)
              (if (int= n 0) (List reverse out)
                  ; Past what separates words, then a word to what ends it.
                  ((fn (_ from)
                     ((fn (_ to) (self to (int- n 1) (pair (%text (Bytes sub r from (int- to from))) out)))
                      ((fn (skip j)
                         (if (if (int< j (Bytes length r))
                                 ((fn (_ c) (not (if (%space? c) #t (if (%opener? c) #t (%closer? c))))) (Bytes ref r j))
                                 #f)
                             (skip (int+ j 1))
                             j))
                       from)))
                   ((fn (skip j)
                      (if (if (int< j (Bytes length r)) ((fn (_ c) (if (%space? c) #t (%opener? c))) (Bytes ref r j)) #f)
                          (skip (int+ j 1))
                          j))
                    i))))
            (int+ at (Bytes length (Bytes of key))) n ())))
     (Bytes find r key))))

; REGIONS as one region: the one there is, or their bytes end to end.
(def %joined
  (fn (_ regions)
    (if (null? (rest regions)) (first regions)
        ((fn (_ w)
           ((fn (each l) (unless (null? l) (do (Bytes put w (first l)) (each (rest l))))) regions)
           (Bytes written w))
         (Bytes writer)))))

; The font NAME from the bytes of its PFB file, the region FILE.
(def type1-load
  (fn (_ name file)
    (def len (Bytes length file))
    ; The segments, in the order they come: (KIND . REGION).
    (def segments
      ((fn (self at out)
         (match
           ((int< len (int+ at 2)) (%bad "ends in a segment" name))
           ((not (int= 128 (Bytes ref file at))) (%bad "has a segment without its mark" name))
           ((int= 3 (Bytes ref file (int+ at 1))) (List reverse out))
           ((int< len (int+ at 6)) (%bad "ends in a segment" name))
           (#t
             ((fn (_ n)
                (when (int< len (int+ (int+ at 6) n)) (%bad "is shorter than it says" name))
                (self (int+ (int+ at 6) n) (pair (pair (Bytes ref file (int+ at 1)) (Bytes sub file (int+ at 6) n)) out)))
              (int+ (Bytes ref file (int+ at 2))
                    (int* 256 (int+ (Bytes ref file (int+ at 3))
                                    (int* 256 (int+ (Bytes ref file (int+ at 4)) (int* 256 (Bytes ref file (int+ at 5))))))))))))
       0 ()))
    ; The segments of KIND at the head of L: (REGIONS . REST).
    (def taken
      (fn (_ l kind)
        ((fn (self l out)
           (if (if (null? l) #f (int= kind (first (first l)))) (self (rest l) (pair (rest (first l)) out))
               (pair (List reverse out) l)))
         l ())))
    (def clear (taken segments 1))
    (def cipher (taken (rest clear) 2))
    (def trailer (taken (rest cipher) 1))
    (when (if (null? (first clear)) #t (null? (first cipher))) (%bad "has no font program" name))
    (def head (first (first clear)))
    (def plain
      ((fn (_ r) (list (%crypt (first r) (first (rest r)) (first (rest (rest r))) %eexec-key #t) 0 (first (rest (rest r)))))
       (%joined (first cipher))))
    (def f (Vector make %slots ()))
    (vset! %name ((fn (_ got) (if (null? got) (%bad "names no font" name) (first got))) (%after head "/FontName" 1)) f)
    (vset! %bbox ((fn (_ got) (if (null? got) (%bad "has no bounding box" name) got)) (%after head "/FontBBox" 4)) f)
    (vset! %italic ((fn (_ got) (if (null? got) "0" (first got))) (%after head "/ItalicAngle" 1)) f)
    (vset! %fixed ((fn (_ got) (if (null? got) #f (str=? (first got) "true"))) (%after head "/isFixedPitch" 1)) f)
    (vset! %stem ((fn (_ got) (if (null? got) () (first got))) (%after plain "/StdVW" 1)) f)
    (vset! %clear (first clear) f)
    (vset! %cipher (first cipher) f)
    (vset! %trailer (first trailer) f)
    (vset! %plain plain f)
    f))

(def type1-name (fn (_ f) (vref %name f)))
(def type1-bbox (fn (_ f) (vref %bbox f)))
(def type1-italic (fn (_ f) (vref %italic f)))
(def type1-fixed? (fn (_ f) (vref %fixed f)))
(def type1-stem (fn (_ f) (vref %stem f)))
; The program as a PDF file carries it: (LENGTH1 LENGTH2 LENGTH3
; . REGIONS).
(def type1-program
  (fn (_ f)
    (pair (%length (vref %clear f))
          (pair (%length (vref %cipher f))
                (pair (%length (vref %trailer f))
                      (List append (vref %clear f) (List append (vref %cipher f) (vref %trailer f))))))))

; --- a font cut to the characters used ---------------------------------------

; The charstrings of the undone part, the buffer B of N bytes: (COUNT-AT
; COUNT-END FIRST END ENTRIES), where the count of them is written,
; where the first begins and where the word after the last does, and
; each as (NAME AT END DATA LENGTH), its bytes from AT to END and its
; encrypted bytes LENGTH from DATA.  nil when B has none.
(def %charstrings
  (fn (_ b n)
    ((fn (_ key)
       (if (null? key) ()
           ((fn (_ count-at)
              ((fn (_ count-end)
                 ((fn (_ begin)
                    (if (null? begin) ()
                        ((fn (_ first-at)
                           ((fn (self i out)
                              (if (if (int< i n) (int= 47 (%byte b i)) #f)
                                  ; /NAME LENGTH RD, a space, the bytes, ND.
                                  ((fn (_ name-end)
                                     ((fn (_ length-at)
                                        ((fn (_ length-end)
                                           ((fn (_ data)
                                              ((fn (_ length)
                                                 ((fn (_ end)
                                                    (self (%past-space b end n)
                                                          (pair (list (str-byte-sub b (int+ i 1) (int- name-end (int+ i 1))) i end data length)
                                                                out)))
                                                  (%to-space b (%past-space b (int+ data length) n) n)))
                                               (%digits b length-at length-end)))
                                            (int+ 1 (%to-space b (%past-space b length-end n) n))))
                                         (%to-space b length-at n)))
                                      (%past-space b name-end n)))
                                   (%to-space b i n))
                                  (list count-at count-end first-at i (List reverse out))))
                            first-at ()))
                         (%past-space b (int+ (int+ count-end begin) 5) n))))
                  (Bytes find (list b count-end (int- n count-end)) "begin")))
               (%to-space b count-at n)))
            (%past-space b (int+ key 12) n))))
     (Bytes find (list b 0 n) "/CharStrings"))))

; Whether the charstring of LENGTH bytes at DATA of B builds its
; character from two others (seac, 12 6): its numbers are stepped over,
; one byte, two or five, so that no number is taken for a command.
(def %seac?
  (fn (_ b data length)
    ((fn (_ plain)
       ((fn (self i)
          (if (int< i length)
              ((fn (_ c)
                 (match ((int= c 255) (self (int+ i 5)))
                        ((int< 246 c) (self (int+ i 2)))
                        ((int= c 12) (if (if (int< (int+ i 1) length) (int= 6 (%byte plain (int+ i 1))) #f) #t (self (int+ i 2))))
                        (#t (self (int+ i 1)))))
               (%byte plain i))
              #f))
        %lead))
     (%crypt b data length %charstring-key #t))))

; The name the font's encoding gives character C, or nil.
(def type1-encoded
  (fn (_ f c)
    ((fn (_ got) (if (null? got) () (first got)))
     (%after (first (vref %clear f)) (Str8 append "dup " (Str8 str c) " /") 1))))

; The program with the charstrings of the characters CODES, a list of
; numbers, and of .notdef, and no others: as type1-program answers it.
; nil when the font cannot be cut: its encoding does not name one of
; CODES, its charstrings are not found, or one of them is built of
; others.
(def type1-subset
  (fn (_ f codes)
    (def b (first (vref %plain f)))
    (def n (first (rest (rest (vref %plain f)))))
    (def names
      ((fn (self l out)
         (if (null? l) out
             ((fn (_ name) (if (null? name) () (self (rest l) (pair name out)))) (type1-encoded f (first l)))))
       codes (list ".notdef")))
    (def found (if (null? names) () (%charstrings b n)))
    (def wanted? (fn (_ name) ((fn (self l) (match ((null? l) #f) ((str=? name (first l)) #t) (#t (self (rest l))))) names)))
    (def kept
      (if (null? found) ()
          ((fn (self l out)
             (match ((null? l) (List reverse out))
                    ((not (wanted? (first (first l)))) (self (rest l) out))
                    ((%seac? b (first (rest (rest (rest (first l))))) (first (rest (rest (rest (rest (first l))))))) ())
                    (#t (self (rest l) (pair (first l) out)))))
           (first (rest (rest (rest (rest found))))) ())))
    (if (null? kept) ()
        ((fn (_ w)
           (Bytes put w (list b 0 (first found)))
           (Bytes put w (Str8 str ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) kept 0)))
           (Bytes put w (list b (first (rest found)) (int- (first (rest (rest found))) (first (rest found)))))
           ((fn (each l)
              (unless (null? l)
                (do (Bytes put w (list b (first (rest (first l))) (int- (first (rest (rest (first l)))) (first (rest (first l))))))
                    (Bytes put-u8 w 10)
                    (each (rest l)))))
            kept)
           ((fn (_ end) (Bytes put w (list b end (int- n end)))) (first (rest (rest (rest found)))))
           ((fn (_ r)
              ((fn (_ length)
                 (pair (%length (vref %clear f))
                       (pair length
                             (pair (%length (vref %trailer f))
                                   (List append (vref %clear f)
                                                (pair (list (%crypt (first r) (first (rest r)) length %eexec-key #f) 0 length)
                                                      (vref %trailer f)))))))
               (first (rest (rest r)))))
            (Bytes written w)))
         (Bytes writer)))))

(provide tex/type1 type1-load type1-name type1-bbox type1-italic type1-fixed? type1-stem type1-program type1-subset type1-encoded)
