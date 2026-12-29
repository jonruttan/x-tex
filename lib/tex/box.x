; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/box.x -- boxes: their nodes, their sizes, and their pages
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; What TeX sets is a list of nodes (tex.web part 10), each a vector whose
; first slot is TeX's number for its kind:
;
;   (16 FONT CHAR)                       a character
;   (6 FONT CHAR CHARS)                  a ligature and the characters it is of
;   (11 WIDTH SUBTYPE)                   a kern
;   (10 SPEC SUBTYPE)                    glue, SPEC (WIDTH STRETCH SHRINK
;                                        STRETCH-ORDER SHRINK-ORDER)
;   (0 WIDTH DEPTH HEIGHT SHIFT LIST)    a horizontal box and what is in it
;
; hpack measures a list and makes it a box (part 33), and ship-out writes a
; box to the DVI file as a page (part 32).
(module tex/box)

(import tex/vec vref vset!)
(import tex/state
  t-fonts t-dvi t-counts i-mag i-time i-day i-month i-year tx tx! cell-value tex-error tex-missing int-par)
(import tex/tfm tfm-width tfm-height tfm-depth)
(import tex/dvi dvi-here dvi-synch-h! dvi-synch-v! dvi-prune! dvi-push! dvi-pop! dvi-place dvi-place! dvi-font! dvi-char!
        dvi-page! dvi-end-page! dvi-size!)
(import x/core/doors int+ int- int* int/ int% int< int=)

(def n-hlist 0) (def n-ligature 6) (def n-glue 10) (def n-kern 11) (def n-char 16)

(def node-kind (fn (_ n) (vref 0 n)))
(def char-node (fn (_ font c) (Vector of n-char font c)))
(def ligature-node (fn (_ font c chars) (Vector of n-ligature font c chars)))
(def kern-node (fn (_ width) (Vector of n-kern width 0)))
(def glue-spec (fn (_ width stretch shrink) (Vector of width stretch shrink 0 0)))
(def glue-node (fn (_ spec) (Vector of n-glue spec 0)))

(def box-width (fn (_ b) (vref 1 b)))
(def box-depth (fn (_ b) (vref 2 b)))
(def box-height (fn (_ b) (vref 3 b)))
(def box-shift (fn (_ b) (vref 4 b)))
(def box-list (fn (_ b) (vref 5 b)))

; The font numbered F.
(def %font (fn (_ t f) ((tx t t-fonts) get f)))

; The list NODES at its natural width, as a horizontal box: as wide as its
; nodes together, as high and as deep as the highest and the deepest
; (tex.web 649-655).
(def hpack
  (fn (_ t nodes)
    ((fn (self l w h d)
       (match
         ((null? l) (Vector of n-hlist w d h 0 nodes))
         (#t
           ((fn (_ n)
              (def kind (node-kind n))
              (match
                ((if (int= kind n-char) #t (int= kind n-ligature))
                  ((fn (_ font c)
                     (self (rest l) (int+ w (tfm-width font c))
                           (if (int< h (tfm-height font c)) (tfm-height font c) h)
                           (if (int< d (tfm-depth font c)) (tfm-depth font c) d)))
                   (%font t (vref 1 n)) (vref 2 n)))
                ((int= kind n-kern) (self (rest l) (int+ w (vref 1 n)) h d))
                ((int= kind n-glue) (self (rest l) (int+ w (vref 0 (vref 1 n))) h d))
                ((int= kind n-hlist)
                  ((fn (_ s)
                     (self (rest l) (int+ w (box-width n))
                           (if (int< h (int- (box-height n) s)) (int- (box-height n) s) h)
                           (if (int< d (int+ (box-depth n) s)) (int+ (box-depth n) s) d)))
                   (box-shift n)))
                (#t (tex-missing t "every kind of node in a horizontal box"))))
            (first l)))))
     nodes 0 0 0)))

; The horizontal box BOX written out with its left edge at H and its
; baseline at V, S boxes deep (tex.web 619-625).
(def %hlist-out
  (fn (out t box h v s)
    (def d (tx t t-dvi))
    (when (int< 0 s) (dvi-push! d s))
    (def began (dvi-here d))
    ((fn (self l at)
       (unless (null? l)
         ((fn (_ n)
            (def kind (node-kind n))
            (match
              ((if (int= kind n-char) #t (int= kind n-ligature))
                ((fn (_ f c)
                   (dvi-synch-h! d at)
                   (dvi-synch-v! d v)
                   (dvi-font! d f (%font t f))
                   (dvi-char! d c (tfm-width (%font t f) c))
                   (self (rest l) (int+ at (tfm-width (%font t f) c))))
                 (vref 1 n) (vref 2 n)))
              ((int= kind n-kern) (self (rest l) (int+ at (vref 1 n))))
              ((int= kind n-glue) (self (rest l) (int+ at (vref 0 (vref 1 n)))))
              ((int= kind n-hlist)
                (do (unless (null? (box-list n))
                      ((fn (_ place)
                         (out t n at (int+ v (box-shift n)) (int+ s 1))
                         (dvi-place! d place))
                       (dvi-place d)))
                    (self (rest l) (int+ at (box-width n)))))
              (#t (tex-missing t "every kind of node on a page"))))
          (first l))))
     (box-list box) h)
    (dvi-prune! d began)
    (when (int< 0 s) (dvi-pop! d began))))

; The comment a DVI file's preamble carries: the time of the run.
(def %stamp
  (fn (_ t)
    (def two (fn (_ n) ((fn (_ m) (Str8 append (Str8 str (int/ m 10)) (Str8 str (int% m 10))))
                        (int% (if (int< n 0) (int- 0 n) n) 100))))
    (Str8 append " TeX output " (Str8 str (int-par t i-year)) "." (two (int-par t i-month)) "."
                 (two (int-par t i-day)) ":" (two (int/ (int-par t i-time) 60)) (two (int% (int-par t i-time) 60)))))

; BOX is a page of the DVI file (tex.web 638-640).
(def ship-out
  (fn (_ t box)
    (def d (tx t t-dvi))
    (def mag (int-par t i-mag))
    (when (if (int< mag 1) #t (int< 32768 mag)) (tex-error t "Illegal magnification has been changed to 1000"))
    (dvi-size! d (int+ (box-height box) (box-depth box)) (box-width box))
    ; A page carries \count0 to \count9 as they stand.
    (dvi-page! d
      ((fn (self i) (if (int< 9 i) () (pair (cell-value (vref i (tx t t-counts))) (self (int+ i 1))))) 0)
      mag (%stamp t))
    (%hlist-out t box 0 (box-height box) 0)
    (dvi-end-page! d)))

(provide tex/box n-hlist n-ligature n-glue n-kern n-char node-kind char-node ligature-node kern-node
         glue-spec glue-node box-width box-depth box-height box-shift box-list hpack ship-out)
