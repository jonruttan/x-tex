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
; What a PDF file says of a font beside the program is read here from the
; text, and the stem width from the encrypted part, which is undone as
; Adobe's Type 1 book undoes it: each byte is its cipher byte less the
; high byte of a key that every cipher byte changes.
(module tex/type1)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import x/type/err)
(import x/core/doors int+ int- int* int< int= int& int^ int>> str-byte-sub)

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
(def %slots 8)

(def %length (fn (_ regions) ((fn (self l n) (if (null? l) n (self (rest l) (int+ n (Bytes length (first l)))))) regions 0)))

(def %text (fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))))

(def %space? (fn (_ c) (if (int= c 32) #t (if (int= c 10) #t (if (int= c 13) #t (int= c 9))))))
(def %opener? (fn (_ c) (if (int= c 123) #t (if (int= c 91) #t (int= c 47)))))
(def %closer? (fn (_ c) (if (int= c 125) #t (int= c 93))))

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

; The words after KEY in the encrypted part, whose regions are CIPHER:
; the bytes are undone until KEY has gone by, and then to the bracket
; that closes what follows it.  nil when KEY is not there.
(def %encrypted
  (fn (_ cipher key)
    (def want (Bytes of key))
    (def w (Bytes writer))
    ; (KEY-OF-THE-CIPHER MATCHED): how much of KEY the last bytes are, and
    ; -1 once it has all gone by.
    (def s (Vector of 55665 0))
    (def step
      (fn (_ c)
        ((fn (_ plain)
           (vset! 0 (int& (int+ (int* (int+ c (vref 0 s)) 52845) 22719) 65535) s)
           plain)
         (int^ c (int>> (vref 0 s) 8)))))
    ((fn (regions l)
       (unless (null? l)
         ((fn (_ r)
            ((fn (self i)
               (match
                 ((not (int< i (Bytes length r))) (regions (rest l)))
                 (#t
                   ((fn (_ p)
                      (match
                        ((int< (vref 1 s) 0)
                          (unless (%closer? p) (do (Bytes put-u8 w p) (self (int+ i 1)))))
                        ((int= p (Bytes ref want (vref 1 s)))
                          (do (vset! 1 (if (int= (int+ 1 (vref 1 s)) (Bytes length want)) -1 (int+ 1 (vref 1 s))) s)
                              (self (int+ i 1))))
                        (#t (do (vset! 1 (if (int= p (Bytes ref want 0)) 1 0) s) (self (int+ i 1))))))
                    (step (Bytes ref r i))))))
             0))
          (first l))))
     cipher)
    (if (int< (vref 1 s) 0) (%after (Bytes join key " " (Bytes written w) " ") key 1) ())))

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
    (def f (Vector make %slots ()))
    (vset! %name ((fn (_ got) (if (null? got) (%bad "names no font" name) (first got))) (%after head "/FontName" 1)) f)
    (vset! %bbox ((fn (_ got) (if (null? got) (%bad "has no bounding box" name) got)) (%after head "/FontBBox" 4)) f)
    (vset! %italic ((fn (_ got) (if (null? got) "0" (first got))) (%after head "/ItalicAngle" 1)) f)
    (vset! %fixed ((fn (_ got) (if (null? got) #f (str=? (first got) "true"))) (%after head "/isFixedPitch" 1)) f)
    (vset! %stem ((fn (_ got) (if (null? got) () (first got))) (%encrypted (first cipher) "/StdVW")) f)
    (vset! %clear (first clear) f)
    (vset! %cipher (first cipher) f)
    (vset! %trailer (first trailer) f)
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

(provide tex/type1 type1-load type1-name type1-bbox type1-italic type1-fixed? type1-stem type1-program)
