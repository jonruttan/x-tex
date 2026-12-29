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

(import x/core/doors int+ int- int* int/ int% int<)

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

(provide tex/arith xn-over-d)
