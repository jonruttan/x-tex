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
;   (0 WIDTH DEPTH HEIGHT SHIFT LIST SIGN ORDER RATIO)
;                                        a horizontal box, what is in it, and
;                                        how its glue is set
;
; hpack measures a list and makes it a box (part 33), and ship-out writes a
; box to the DVI file as a page (part 32).
(module tex/box)

(import tex/vec vref vset!)
(import tex/state
  t-counts d-hfuzz d-overfull-rule dimen-par spec-width spec-stretch spec-shrink
  spec-stretch-order spec-shrink-order t-fonts t-dvi tx cell-value tex-error tex-missing i-mag
  i-time i-day i-month i-year int-par)
(import tex/arith real-zero real-one real-ratio real-times-round)
(import tex/tfm tfm-width tfm-height tfm-depth)
(import tex/dvi dvi-here dvi-synch-h! dvi-synch-v! dvi-prune! dvi-push! dvi-pop! dvi-place dvi-place! dvi-font! dvi-char!
        dvi-page! dvi-end-page! dvi-size!)
(import x/core/doors int+ int- int* int/ int% int< int= int&)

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

; N as TeX's 32 bits hold it.  A box's stretch and its shrink are summed
; in 32 bits, and where they pass 2^31 the sum wraps and the box's glue is
; set by what is left.
(def %two-31 (int* 32768 65536))
(def %wrap (fn (_ n) (int- (int& (int+ n %two-31) (int- (int* 65536 65536) 1)) %two-31)))

; The highest order of infinity that has any of TOTALS, a vector of four
; amounts, finite first (tex.web 659).
(def %highest
  (fn (_ totals)
    (match ((not (int= 0 (vref 3 totals))) 3) ((not (int= 0 (vref 2 totals))) 2)
           ((not (int= 0 (vref 1 totals))) 1) (#t 0))))

; The list NODES as a horizontal box: as high and as deep as the highest
; and the deepest of its nodes, and WIDTH wide when EXACTLY?, else WIDTH
; wider than they are together.  Its glue stretches or shrinks to make up
; the difference, each piece by the box's ratio times its own stretch or
; shrink, and only glue of the highest order of infinity present moves
; (tex.web 649-667).
(def hpack
  (fn (_ t nodes width exactly?)
    (def stretch (Vector of 0 0 0 0))
    (def shrink (Vector of 0 0 0 0))
    ; (NATURAL HEIGHT DEPTH)
    (def size
      ((fn (self l w h d)
         (match
           ((null? l) (list w h d))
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
                  ((int= kind n-glue)
                    ((fn (_ g)
                       (vset! (spec-stretch-order g) (%wrap (int+ (vref (spec-stretch-order g) stretch) (spec-stretch g))) stretch)
                       (vset! (spec-shrink-order g) (%wrap (int+ (vref (spec-shrink-order g) shrink) (spec-shrink g))) shrink)
                       (self (rest l) (int+ w (spec-width g)) h d))
                     (vref 1 n)))
                  ((int= kind n-hlist)
                    ((fn (_ s)
                       (self (rest l) (int+ w (box-width n))
                             (if (int< h (int- (box-height n) s)) (int- (box-height n) s) h)
                             (if (int< d (int+ (box-depth n) s)) (int+ (box-depth n) s) d)))
                     (box-shift n)))
                  (#t (tex-missing t "every kind of node in a horizontal box"))))
              (first l)))))
       nodes 0 0 0))
    (def natural (first size))
    (def w (if exactly? width (int+ natural width)))
    (def x (int- w natural))
    ; (SIGN ORDER RATIO): the sign 1 for stretching and 2 for shrinking.
    (def set
      (match
        ((int= x 0) (list 0 0 real-zero))
        ((int< 0 x)
          ((fn (_ o)
             (if (int= 0 (vref o stretch)) (list 0 o real-zero) (list 1 o (real-ratio x (vref o stretch)))))
           (%highest stretch)))
        (#t
          ((fn (_ o)
             (match
               ((int= 0 (vref o shrink)) (list 0 o real-zero))
               ((if (int= o 0) (if (int< (vref o shrink) (int- 0 x)) (not (null? nodes)) #f) #f)
                 ; An overfull box: the glue shrinks all it can and no
                 ; more.  With \overfullrule above zero TeX marks it.
                 (do (when (if (int< 0 (dimen-par t d-overfull-rule))
                               (int< (dimen-par t d-hfuzz) (int- (int- 0 x) (vref 0 shrink))) #f)
                       (tex-missing t "the rule that marks an overfull box"))
                     (list 2 o real-one)))
               (#t (list 2 o (real-ratio (int- 0 x) (vref o shrink))))))
           (%highest shrink)))))
    (Vector of n-hlist w (first (rest (rest size))) (first (rest size)) 0 nodes
            (first set) (first (rest set)) (first (rest (rest set))))))

; The horizontal box BOX written out with its left edge at H and its
; baseline at V, S boxes deep (tex.web 619-625).  Glue is placed by the
; whole stretch or shrink so far, times the box's ratio and rounded, less
; what earlier glue was given: the rounding of one piece is made up in the
; next, and never adds up across the box.
(def %hlist-out
  (fn (out t box h v s)
    (def d (tx t t-dvi))
    (when (int< 0 s) (dvi-push! d s))
    (def began (dvi-here d))
    (def sign (vref 6 box))
    (def order (vref 7 box))
    (def ratio (vref 8 box))
    ((fn (self l at given total)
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
                   (self (rest l) (int+ at (tfm-width (%font t f) c)) given total))
                 (vref 1 n) (vref 2 n)))
              ((int= kind n-kern) (self (rest l) (int+ at (vref 1 n)) given total))
              ((int= kind n-glue)
                ((fn (_ g)
                   ; MOVED is the stretch or shrink so far with this glue's,
                   ; or nil when this glue keeps its natural width.
                   ((fn (_ moved)
                      (match ((null? moved) (self (rest l) (int+ at (spec-width g)) given total))
                             (#t ((fn (_ now) (self (rest l) (int+ at (int+ (int- (spec-width g) given) now)) now moved))
                                  (real-times-round ratio moved)))))
                    (match ((if (int= sign 1) (int= (spec-stretch-order g) order) #f) (int+ total (spec-stretch g)))
                           ((if (int= sign 2) (int= (spec-shrink-order g) order) #f) (int- total (spec-shrink g)))
                           (#t ()))))
                 (vref 1 n)))
              ((int= kind n-hlist)
                (do (unless (null? (box-list n))
                      ((fn (_ place)
                         (out t n at (int+ v (box-shift n)) (int+ s 1))
                         (dvi-place! d place))
                       (dvi-place d)))
                    (self (rest l) (int+ at (box-width n)) given total)))
              (#t (tex-missing t "every kind of node on a page"))))
          (first l))))
     (box-list box) h 0 0)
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
