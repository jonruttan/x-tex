; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/arith.x -- TeX's arithmetic on scaled numbers
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A dimension is a whole number of scaled points, 65536 to the point, kept
; below 2^30 so that two can be added in 32 bits.  TeX's results are the
; same on every machine because each routine says how it rounds and never
; holds a product past 31 bits; these are those routines (tex.web part 7),
; so a file set here is the file TeX sets.
(module tex/arith)

(import x/core/doors int+ int- int* int/ int% int< int= int<< int>>)

; x times n over d, for x of either sign, n up to 2^16 and d up to 2^16:
; (QUOTIENT . REMAINDER), the quotient truncated toward zero and the
; remainder with x's sign.  The product is taken in two 15-bit halves.
(def xn-over-d
  (fn (_ x n d)
    (def a (if (int< x 0) (int- 0 x) x))
    (def t (int* (int% a 32768) n))
    (def u (int+ (int* (int/ a 32768) n) (int/ t 32768)))
    (def v (int+ (int* (int% u d) 32768) (int% t 32768)))
    (def q (int+ (int* (int/ u d) 32768) (int/ v d)))
    (def r (int% v d))
    (if (int< x 0) (pair (int- 0 q) (int- 0 r)) (pair q r))))


; The fraction a decimal point is followed by, in 65536ths: DIGITS are its
; digits, the last first, at most 17 of them (tex.web 102).
(def round-decimals
  (fn (_ digits)
    ((fn (self l a)
       (match ((null? l) (int/ (int+ a 1) 2))
              (#t (self (rest l) (int/ (int+ a (int* (first l) 131072)) 10)))))
     digits 0)))

; n times x plus y, or nil when that is past MOST in size (tex.web 105).
(def nx-plus-y
  (fn (_ n x y most)
    (def a (if (int< n 0) (int- 0 n) n))
    (def b (if (int< n 0) (int- 0 x) x))
    (match ((int= a 0) y)
           ((if (int< (int/ (int- most y) a) b) #t (int< (int/ (int+ most y) a) (int- 0 b))) ())
           (#t (int+ (int* a b) y)))))

; x over n, truncated toward zero, or nil when n is 0 (tex.web 106).
(def x-over-n
  (fn (_ x n)
    (def a (if (int< n 0) (int- 0 x) x))
    (def b (if (int< n 0) (int- 0 n) n))
    (match ((int= b 0) ())
           ((int< a 0) (int- 0 (int/ (int- 0 a) b)))
           (#t (int/ a b)))))

; --- glue ratios -------------------------------------------------------------
; How far a box's glue is stretched or shrunk is the one number TeX keeps
; in floating point (tex.web 109), and a page's bytes depend on how its
; products round.  A ratio here is that floating-point number worked in
; whole numbers: (SIGN MANTISSA EXPONENT) for SIGN * MANTISSA * 2^EXPONENT,
; the mantissa of 53 bits as a C double's is, with a double's rounding, to
; nearest and to even at a tie.  Words of 64 bits are assumed.

(def %bits (fn (_ n) ((fn (self n k) (if (int= n 0) k (self (int>> n 1) (int+ k 1)))) n 0)))

; KEPT, one more when the bits LOST below it are past HALF, or are HALF
; with nothing lost below them and KEPT odd: to nearest, and to even.
(def %nearest
  (fn (_ kept lost half sticky?)
    (match ((int< half lost) (int+ kept 1))
           ((int< lost half) kept)
           (sticky? (int+ kept 1))
           ((int= 1 (int% kept 2)) (int+ kept 1))
           (#t kept))))

; N with its low D bits dropped, D at least 1; STICKY? says that bits
; below N were already lost.
(def %drop
  (fn (_ n d sticky?)
    ((fn (_ kept) (%nearest kept (int- n (int<< kept d)) (int<< 1 (int- d 1)) sticky?)) (int>> n d))))

(def real-zero (list 1 0 0))
(def real-one (list 1 (int<< 1 52) -52))

; X over Y as a ratio, neither of them 0.
(def real-ratio
  (fn (_ x y)
    (def a (if (int< x 0) (int- 0 x) x))
    (def b (if (int< y 0) (int- 0 y) y))
    (def top (int<< 1 52))
    ; Long division a bit at a time until the quotient has 53 bits.
    ((fn (self q r e)
       (match
         ((int< q top)
           ((fn (_ r2) (if (int< r2 b) (self (int* q 2) r2 (int- e 1)) (self (int+ (int* q 2) 1) (int- r2 b) (int- e 1))))
            (int* r 2)))
         (#t
           (list (if (int< x 0) (if (int< y 0) 1 -1) (if (int< y 0) -1 1))
                 (match ((int< b (int* r 2)) (int+ q 1))
                        ((int< (int* r 2) b) q)
                        ((int= 1 (int% q 2)) (int+ q 1))
                        (#t q))
                 e))))
     (int/ a b) (int% a b) 0)))

; The ratio G times the whole number N, rounded as TeX rounds a real: the
; product is a double's, held within a thousand million either way, and
; half is added to its size, in floating point, before the fraction is
; dropped (tex.web 3, 625; web2c's zround).  N is below 2^36 in size.
(def real-times-round
  (fn (_ g n)
    (def m (first (rest g)))
    (def e (first (rest (rest g))))
    (def a (if (int< n 0) (int- 0 n) n))
    (def sign (if (int< n 0) (int- 0 (first g)) (first g)))
    (def size
      (match
        ((if (int= m 0) #t (int= a 0)) 0)
        (#t
          ((fn (_ low)
             ; The product is HIGH * 2^26 + BELOW, more bits than a word has.
             (def high (int+ (int* (int>> m 26) a) (int>> low 26)))
             (def below (int- low (int<< (int>> low 26) 26)))
             (def shift (int- (%bits high) 27))
             ; Its leading 53 bits, rounded, and the place they stand at.
             (def p
               (match ((int< shift 1) (int+ (int<< high 26) below))
                      ((int< shift 27)
                        ((fn (_ top) (%nearest (int+ (int<< high (int- 26 shift)) top) (int- below (int<< top shift))
                                               (int<< 1 (int- shift 1)) #f))
                         (int>> below shift)))
                      (#t (%drop high (int- shift 26) (int< 0 below)))))
             (def f (int- 0 (int+ e (if (int< shift 1) 0 shift))))
             (match
               ((int< f 1) 1000000000)
               ((int< 61 f) 0)
               (#t
                 ((fn (_ s)
                    ((fn (_ d) (int>> (if (int< d 1) s (int<< (%drop s d #f) d)) f))
                     (int- (%bits s) 53)))
                  (int+ p (int<< 1 (int- f 1)))))))
           (int* (int- m (int<< (int>> m 26) 26)) a)))))
    (def most (if (int< 1000000000 size) 1000000000 size))
    (if (int< sign 0) (int- 0 most) most)))

; --- printing ----------------------------------------------------------------

; The dimension S as TeX prints it, in points with as many decimals as
; tell it from its neighbours (tex.web 103).
(def scaled-string
  (fn (_ s)
    (def a (if (int< s 0) (int- 0 s) s))
    (Str8 append (if (int< s 0) "-" "") (Str8 str (int/ a 65536)) "."
      ((fn (self s delta)
         ((fn (_ s)
            ((fn (_ digit next)
               (if (int< (int* delta 10) next) (Str8 append digit (self next (int* delta 10))) digit))
             (Str8 str (int/ s 65536)) (int* 10 (int% s 65536))))
          (if (int< 65536 delta) (int- (int+ s 32768) 50000) s)))
       (int+ (int* 10 (int% a 65536)) 5) 10))))

(provide tex/arith xn-over-d round-decimals nx-plus-y x-over-n real-zero real-one real-ratio real-times-round
         scaled-string)
