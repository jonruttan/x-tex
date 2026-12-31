; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/tfm.x -- a font's metrics, read from its TFM file
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A TFM file is all TeX knows of a font: each character's width, height,
; depth and italic correction, the ligature and kerning program that says
; what two characters side by side become, and the font's parameters.  Its
; words are four bytes, most significant first.  Six of them give the
; lengths of what follows (tex.web part 30):
;
;   lf lh bc ec nw nh nd ni nl nk ne np      sixteen bits each
;   header        lh words: the check sum, the design size, ...
;   char_info     a word for each character from bc to ec
;   width height depth italic                nw nh nd ni words
;   lig_kern kern exten param                nl nk ne np words
;
; A dimension in the file is a fix_word, a multiple of the design size; a
; font is loaded at a size, and each is scaled to it once, as TeX scales it,
; so a width here is the width TeX uses to the scaled point.
;
; A font is a vector: see the slot names below.  The file's bytes stay in
; it, and a character's word and the program's steps are read from them.
(module tex/tfm)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import x/type/err)
(import tex/arith xn-over-d)
(import x/core/doors int+ int- int* int/ int% int< int= int& int>> char->int str-byte-ref)

(def %bad (fn (_ what name) (Err raise (lit tfm) (Str8 append "TFM file " what) name)))

; --- slots -------------------------------------------------------------------
(def %name 0)        ; the font's name, as \font gave it
(def %buf 1)         ; the file's bytes
(def %check 2)       ; the check sum, a region of four bytes
(def %design 3)      ; the design size, in scaled points
(def %size 4)        ; the size the font is loaded at, in scaled points
(def %first 5)       ; bc, the first character the file describes
(def %last 6)        ; ec, the last
(def %chars 7)       ; where char_info starts in the file
(def %widths 8)      ; the width table, scaled; the next three likewise
(def %heights 9)
(def %depths 10)
(def %italics 11)
(def %program 12)    ; where lig_kern starts in the file
(def %kerns 13)      ; the kern table, scaled
(def %params 14)     ; the parameters, scaled, the first at 0
(def %exten 15)      ; where exten starts in the file
(def %slots 16)

; The byte at I of the buffer B, 0 to 255.
(def %byte (fn (_ b i) (char->int (str-byte-ref b i))))

; The sixteen bits at I of the buffer B.
(def %u16 (fn (_ b i) (int+ (int* 256 (%byte b i)) (%byte b (int+ i 1)))))

; The fix_word at I of B scaled to the size Z, which ALPHA and BETA were
; worked out from (tex.web 571-572): the product is taken a byte at a time
; so that nothing passes 31 bits.  A fix_word is at least -16 and less
; than 16, so its first byte is 0 or 255.
(def %scaled
  (fn (_ b i z alpha beta name)
    (def a (%byte b i))
    (def sw (int/ (int+ (int/ (int+ (int/ (int* (%byte b (int+ i 3)) z) 256)
                                    (int* (%byte b (int+ i 2)) z))
                              256)
                        (int* (%byte b (int+ i 1)) z))
                  beta))
    (match ((int= a 0) sw)
           ((int= a 255) (int- sw alpha))
           (#t (%bad "holds a dimension past 16 design sizes" name)))))

; N fix_words from I of B, scaled: a vector.
(def %table
  (fn (_ b i n z alpha beta name)
    (Vector build n (fn (_ k) (%scaled b (int+ i (int* 4 k)) z alpha beta name)))))

; The font NAME from the bytes of its TFM file, the region FILE.  SIZE is
; the size it is loaded at: a number of scaled points, or the negative of
; a number of thousandths of its design size, so -1000 is the design size
; itself.
(def tfm-load
  (fn (_ name file size)
    (def b (first file))
    (def at (first (rest file)))
    (def len (first (rest (rest file))))
    (when (int< len 24) (%bad "is too short" name))
    (def word (fn (_ k) (%u16 b (int+ at (int* 2 k)))))
    (def lf (word 0)) (def lh (word 1)) (def bc (word 2)) (def ec (word 3))
    (def nw (word 4)) (def nh (word 5)) (def nd (word 6)) (def ni (word 7))
    (def nl (word 8)) (def nk (word 9)) (def ne (word 10)) (def np (word 11))
    (def count (int+ 1 (int- ec bc)))
    (unless (int= lf (int+ 6 (int+ lh (int+ count (int+ nw (int+ nh (int+ nd (int+ ni (int+ nl (int+ nk (int+ ne np)))))))))))
      (%bad "has lengths that do not add up" name))
    (when (int< len (int* 4 lf)) (%bad "is shorter than it says" name))
    (when (int< lh 2) (%bad "has no check sum and design size" name))
    (def header (int+ at 24))
    (def chars (int+ header (int* 4 lh)))
    (def widths (int+ chars (int* 4 count)))
    (def heights (int+ widths (int* 4 nw)))
    (def depths (int+ heights (int* 4 nh)))
    (def italics (int+ depths (int* 4 nd)))
    (def program (int+ italics (int* 4 ni)))
    (def kerns (int+ program (int* 4 nl)))
    (def params (int+ (int+ kerns (int* 4 nk)) (int* 4 ne)))
    ; The design size is kept to a sixteenth of a scaled point's worth of
    ; its fix_word (tex.web 568).
    (def design
      (int+ (int* 16 (int+ (int* 65536 (%byte b (int+ header 4)))
                           (%u16 b (int+ header 5))))
            (int/ (%byte b (int+ header 7)) 16)))
    (def z (match ((int= size -1000) design)
                  ((int< size 0) (first (xn-over-d design (int- 0 size) 1000)))
                  (#t size)))
    ; alpha and beta (tex.web 572): z is halved until it is below 2^23.
    (def fit
      ((fn (self zz alpha) (if (int< zz 8388608) (pair zz alpha) (self (int/ zz 2) (int* 2 alpha)))) z 16))
    (def beta (int/ 256 (rest fit)))
    (def alpha (int* (rest fit) (first fit)))
    (def table (fn (_ i n) (%table b i n (first fit) alpha beta name)))
    (def f (Vector make %slots ()))
    (vset! %name name f)
    (vset! %buf b f)
    (vset! %check (list b header 4) f)
    (vset! %design design f)
    (vset! %size z f)
    (vset! %first bc f)
    (vset! %last ec f)
    (vset! %chars chars f)
    (vset! %widths (table widths nw) f)
    (vset! %heights (table heights nh) f)
    (vset! %depths (table depths nd) f)
    (vset! %italics (table italics ni) f)
    (vset! %program program f)
    (vset! %kerns (table kerns nk) f)
    (vset! %exten (int+ kerns (int* 4 nk)) f)
    ; The first parameter, the slant, is a pure ratio and is not scaled
    ; (tex.web 575).
    (vset! %params
      (Vector build np
        (fn (_ k)
          (def i (int+ params (int* 4 k)))
          (match ((int= k 0)
                   (int+ (int* 16 (int+ (int* 65536 ((fn (_ a) (if (int< 127 a) (int- a 256) a)) (%byte b i)))
                                        (%u16 b (int+ i 1))))
                         (int/ (%byte b (int+ i 3)) 16)))
                 (#t (%scaled b i (first fit) alpha beta name)))))
      f)
    f))

(def tfm-name (fn (_ f) (vref %name f)))
(def tfm-check-sum (fn (_ f) (vref %check f)))
(def tfm-design-size (fn (_ f) (vref %design f)))
(def tfm-size (fn (_ f) (vref %size f)))

; Parameter N of the font, from 1; 0 for one the file does not hold.
(def tfm-param
  (fn (_ f n)
    (def ps (vref %params f))
    (if (int< (Vector length ps) n) 0 (vref (int- n 1) ps))))

; The font's parameters, a vector with the first at 0, and the font given
; another vector of them: TeX lets the font loaded last grow more.
; The first and the last character the file describes.
(def tfm-first (fn (_ f) (vref %first f)))
(def tfm-last (fn (_ f) (vref %last f)))
(def tfm-params (fn (_ f) (vref %params f)))
(def tfm-params! (fn (_ f ps) (vset! %params ps f)))

; Where character C's char_info word is in the buffer, or nil for a
; character outside the file's range.
(def %info
  (fn (_ f c)
    (match ((int< c (vref %first f)) ())
           ((int< (vref %last f) c) ())
           (#t (int+ (vref %chars f) (int* 4 (int- c (vref %first f))))))))

; Whether the font has character C: one in range whose width index is not 0.
(def tfm-char?
  (fn (_ f c)
    (def i (%info f c))
    (if (null? i) #f (int< 0 (%byte(vref %buf f) i)))))

; The width, height, depth and italic correction of character C, which
; the font has.
(def tfm-width
  (fn (_ f c) (vref (%byte(vref %buf f) (%info f c)) (vref %widths f))))
(def tfm-height
  (fn (_ f c)
    (vref (int>> (%byte(vref %buf f) (int+ 1 (%info f c))) 4) (vref %heights f))))
(def tfm-depth
  (fn (_ f c)
    (vref (int& (%byte(vref %buf f) (int+ 1 (%info f c))) 15) (vref %depths f))))
(def tfm-italic
  (fn (_ f c)
    (vref (int>> (%byte(vref %buf f) (int+ 2 (%info f c))) 2) (vref %italics f))))

; Character C's tag: 0 for none, 1 when it has a program of ligatures
; and kerns, 2 when a larger character follows it in a list, 3 when it
; is built of pieces; and its remainder, the next in that list or the
; number of its recipe (tex.web 544).
(def tfm-tag (fn (_ f c) (int& (%byte (vref %buf f) (int+ 2 (%info f c))) 3)))
(def tfm-rem (fn (_ f c) (%byte (vref %buf f) (int+ 3 (%info f c)))))

; Recipe N for a character built of pieces: (TOP MID BOT REP), the
; characters at its top, middle and bottom, 0 for none, and the one
; repeated between them (tex.web 546).
(def tfm-exten
  (fn (_ f n)
    ((fn (_ b at) (list (%byte b at) (%byte b (int+ at 1)) (%byte b (int+ at 2)) (%byte b (int+ at 3))))
     (vref %buf f) (int+ (vref %exten f) (int* 4 n)))))

; What the font's program says of LEFT followed by RIGHT, two characters it
; has: nil for nothing, (kern . WIDTH) for space to put between them, or
; (lig OP . CHAR) for a ligature step, OP its kind from 0 to 11 (tex.web
; 545).  A character whose tag is 1 has a program; its remainder says where
; it starts, through one more step when the first step's skip is past 128.
; A step is (skip next op remainder): it applies when next is RIGHT, and a
; skip of 128 or more ends the program.
(def tfm-lig-kern
  (fn (_ f left right)
    (def b (vref %buf f))
    (def i (%info f left))
    (def base (vref %program f))
    (def step
      (fn (self at)
        (def skip (%byte b at))
        (match ((int< 128 skip) ())
               ((int= (%byte b (int+ at 1)) right)
                 ((fn (_ op rem)
                    (match ((int< op 128) (pair (lit lig) (pair op rem)))
                           (#t (pair (lit kern)
                                     (vref (int+ (int* 256 (int- op 128)) rem) (vref %kerns f))))))
                  (%byte b (int+ at 2)) (%byte b (int+ at 3))))
               ((int< skip 128) (self (int+ at (int* 4 (int+ skip 1)))))
               (#t ()))))
    (match ((not (int= (int& (%byte b (int+ i 2)) 3) 1)) ())
           (#t
             ((fn (_ at)
                (match ((int< 128 (%byte b at))
                         (step (int+ base (int* 4 (int+ (int* 256 (%byte b (int+ at 2)))
                                                         (%byte b (int+ at 3)))))))
                       (#t (step at))))
              (int+ base (int* 4 (%byte b (int+ i 3)))))))))

(provide tex/tfm tfm-load tfm-name tfm-check-sum tfm-design-size tfm-size tfm-param tfm-params tfm-params!
         tfm-char? tfm-width tfm-height tfm-depth tfm-italic tfm-lig-kern tfm-tag tfm-rem tfm-exten tfm-first
         tfm-last)
