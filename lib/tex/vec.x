; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/vec.x -- a vector's slots, read and written without the class
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; TeX reads and writes a slot of its tables for every token, and a call
; through the Vector class costs far more than the slot does.  A vector is
; an object whose slot 0 is its length and whose elements follow, so these
; go to the slot.  They check nothing: the index is the caller's to get
; right.  The arguments stand in the order Vector ref and Vector set! take
; them.
(module tex/vec)

(import x/core/doors int+ obj-ref obj-set!)

; Element K of vector V, from 0.
(def vref (fn (_ k v) (obj-ref v (int+ k 1))))

; Element K of vector V is X.
(def vset! (fn (_ k x v) (obj-set! v (int+ k 1) x)))

(provide tex/vec vref vset!)
