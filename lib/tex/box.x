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
;   (11 WIDTH SUBTYPE)                   a kern, SUBTYPE 1 when it was asked
;                                        for and 0 when a font made it
;   (7 PRE POST REPLACE)                 a discretionary, three lists
;   (12 PENALTY)                         a penalty
;   (10 SPEC SUBTYPE)                    glue, SPEC (WIDTH STRETCH SHRINK
;                                        STRETCH-ORDER SHRINK-ORDER)
;   (0 WIDTH DEPTH HEIGHT SHIFT LIST SIGN ORDER RATIO)
;                                        a horizontal box, what is in it, and
;                                        how its glue is set
;   (13 WIDTH DEPTH HEIGHT SPAN LIST STRETCH-ORDER STRETCH SHRINK-ORDER SHRINK)
;                                        an entry or a row of an alignment,
;                                        not yet set
;
; hpack measures a list and makes it a box (part 33), and ship-out writes a
; box to the DVI file as a page (part 32).
(module tex/box)

(import tex/vec vref vset!)
(import tex/state
  t-counts d-hfuzz d-overfull-rule dimen-par spec-width spec-stretch spec-shrink
  spec-stretch-order spec-shrink-order d-h-offset d-v-offset t-last-badness i-hbadness i-vbadness
  t-fonts t-dvi tx tx! cell-value tex-error tex-missing i-mag i-time i-day i-month i-year int-par)
(import tex/arith real-zero real-one real-ratio real-times-round)
(import tex/tfm tfm-width tfm-height tfm-depth)
(import tex/dvi dvi-here dvi-synch-h! dvi-synch-v! dvi-prune! dvi-push! dvi-pop! dvi-place dvi-place! dvi-font! dvi-char!
        dvi-rule! dvi-special! dvi-page! dvi-end-page! dvi-size!)
(import x/core/doors int+ int- int* int/ int% int< int= int&)

(def n-hlist 0) (def n-vlist 1) (def n-rule 2) (def n-ligature 6) (def n-glue 10) (def n-kern 11)
(def n-char 16) (def n-penalty 12) (def n-disc 7) (def n-math 9)
; What leaves a line or a box for the vertical list around it: an
; insertion, a mark, and the material of \vadjust.
(def n-ins 3) (def n-mark 4) (def n-adjust 5)
; A box whose size waits for the alignment it is in (tex.web 159).
(def n-unset 13)
; Words for a program that reads the DVI file, which \special leaves where
; they go: they take no room (tex.web 1341).
(def n-special 8)

; A rule's dimension left to run: it takes the size of the box the rule
; is in (tex.web 138).
(def rule-running (int- 0 (int* 16384 65536)))

(def node-kind (fn (_ n) (vref 0 n)))
(def char-node (fn (_ font c) (Vector of n-char font c)))
(def ligature-node (fn (_ font c chars) (Vector of n-ligature font c chars)))
(def kern-node (fn (_ width) (Vector of n-kern width 0)))
; A kern that was asked for, by \kern or \/, and not made by a font: a
; line can break at one that glue follows.
(def explicit-kern-node (fn (_ width) (Vector of n-kern width 1)))
; A place a word may be broken: the nodes PRE end the line when it is,
; POST start the next, and REPLACE stand there when it is not.
(def disc-node (fn (_ pre post replace) (Vector of n-disc pre post replace)))
(def glue-spec (fn (_ width stretch shrink) (Vector of width stretch shrink 0 0)))
(def glue-node (fn (_ spec) (Vector of n-glue spec 0)))
; Glue filled with leaders: KIND is 1 for \leaders, 2 for \cleaders and 3
; for \xleaders, and BOX the box or rule that fills it (tex.web 149).
(def leader-node (fn (_ spec kind box) (Vector of n-glue spec kind box)))
; X, or what glue node N's leaders measure in SLOT when that is more:
; a box is as high, as deep and as wide as the leaders in it (tex.web
; 656, 671).
(def %over
  (fn (_ x n slot)
    (if (int= 0 (vref 2 n)) x ((fn (_ m) (if (int< x m) m x)) (vref slot (vref 3 n))))))
; A rule has a box's first slots, so its size is read as a box's is.
(def rule-node (fn (_ width depth height) (Vector of n-rule width depth height)))
; A penalty says how bad a place is to break at; in a box it takes no room.
(def penalty-node (fn (_ n) (Vector of n-penalty n)))
; Where a formula begins in a paragraph, and where it ends when AFTER?:
; WIDTH is \mathsurround (tex.web 147).
(def math-node (fn (_ width after?) (Vector of n-math width (if after? 1 0))))
; An insertion for box NUMBER: LIST is its material, HEIGHT that
; material's height and depth together, and DEPTH, TOP-SKIP and COST
; \splitmaxdepth, \splittopskip and \floatingpenalty as they were in it
; (tex.web 140).
(def ins-node (fn (_ number height depth top-skip cost nodes) (Vector of n-ins number height depth top-skip cost nodes)))
; A mark, its tokens, and the material of \vadjust (tex.web 141, 142).
(def mark-node (fn (_ tokens) (Vector of n-mark tokens)))
(def adjust-node (fn (_ nodes) (Vector of n-adjust nodes)))
; A \special: WORDS answers them, and is asked when its box is written.
(def special-node (fn (_ words) (Vector of n-special words)))
; The horizontal list NODES without its insertions, marks and material
; of \vadjust, and those in the order they came, the material itself in
; place of its node: (KEPT . MOVED).  They leave a line of a paragraph,
; and an \hbox in a vertical list, for the list around it (tex.web 655).
(def box-migrate
  (fn (_ nodes)
    ((fn (self l kept moved)
       (match ((null? l) (pair (List reverse kept) (List reverse moved)))
              ((int= (node-kind (first l)) n-adjust)
                (self (rest l) kept (List append (List reverse (vref 1 (first l))) moved)))
              ((if (int< 2 (node-kind (first l))) (int< (node-kind (first l)) 6) #f)
                (self (rest l) kept (pair (first l) moved)))
              (#t (self (rest l) (pair (first l) kept) moved))))
     nodes () ())))
; An empty horizontal box WIDTH wide.
(def null-box (fn (_ width) (Vector of n-hlist width 0 0 0 () 0 0 real-zero)))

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

; How bad it is to stretch or shrink glue that has S of give by T: about
; 100 (T/S)^3, and 10000 past any sense (tex.web 108).
(def badness
  (fn (_ t s)
    (match ((int= t 0) 0)
           ((int< s 1) 10000)
           (#t ((fn (_ r) (if (int< 1290 r) 10000 (int/ (int+ (int* r (int* r r)) 131072) 262144)))
                (match ((int< t 7230585) (int/ (int* t 297) s))
                       ((int< 1663496 s) (int/ t (int/ s 297)))
                       (#t t)))))))

; How a box's glue is set to make up X, what the box is to measure less
; what its nodes do: (SIGN ORDER RATIO RULE?), the sign 1 for stretching
; and 2 for shrinking.  STRETCH and SHRINK are the totals by order of
; infinity, and only glue of the highest order present moves.  A box with
; finite shrink too little for it is overfull: the glue shrinks all it can
; and no more, and RULE? says TeX marks the box with a rule, which it does
; when HORIZONTAL?, \overfullrule is above zero and the box is over by
; more than \hfuzz.  How bad the glue's setting is is left for \badness:
; stretched glue's only when BAD, \hbadness or \vbadness, is under 10000,
; for above that TeX does not look (tex.web 657-667, 672-678).
(def %glue-set
  (fn (_ t x stretch shrink nodes horizontal? bad)
    (def finite? (fn (_ o) (if (int= o 0) (not (null? nodes)) #f)))
    (tx! t t-last-badness 0)
    (match
      ((int= x 0) (list 0 0 real-zero #f))
      ((int< 0 x)
        ((fn (_ o)
           (when (if (int< bad 10000) (finite? o) #f) (tx! t t-last-badness (badness x (vref 0 stretch))))
           (if (int= 0 (vref o stretch)) (list 0 o real-zero #f) (list 1 o (real-ratio x (vref o stretch)) #f)))
         (%highest stretch)))
      (#t
        ((fn (_ o)
           (def over? (if (finite? o) (int< (vref 0 shrink) (int- 0 x)) #f))
           (def rule?
             (if over?
                 (if horizontal?
                     (if (int< 0 (dimen-par t d-overfull-rule))
                         (int< (dimen-par t d-hfuzz) (int- (int- 0 x) (vref 0 shrink))) #f)
                     #f)
                 #f))
           (match (over? (tx! t t-last-badness 1000000))
                  ((finite? o) (tx! t t-last-badness (badness (int- 0 x) (vref 0 shrink)))))
           (match ((int= 0 (vref o shrink)) (list 0 o real-zero rule?))
                  (over? (list 2 o real-one rule?))
                  (#t (list 2 o (real-ratio (int- 0 x) (vref o shrink)) #f))))
         (%highest shrink))))))

; The stretch and the shrink of glue G are added to the totals.
(def %total!
  (fn (_ g stretch shrink)
    (vset! (spec-stretch-order g) (%wrap (int+ (vref (spec-stretch-order g) stretch) (spec-stretch g))) stretch)
    (vset! (spec-shrink-order g) (%wrap (int+ (vref (spec-shrink-order g) shrink) (spec-shrink g))) shrink)))

; How far box or rule N is shifted: a rule is not.
(def %shift (fn (_ n) (if (int< (node-kind n) n-rule) (box-shift n) 0)))

; The list NODES as a horizontal box: as high and as deep as the highest
; and the deepest of its nodes, and WIDTH wide when EXACTLY?, else WIDTH
; wider than they are together (tex.web 649-656).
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
                  ((if (int= kind n-kern) #t (int= kind n-math)) (self (rest l) (int+ w (vref 1 n)) h d))
                  ((int= kind n-glue)
                    (do (%total! (vref 1 n) stretch shrink)
                        (self (rest l) (int+ w (spec-width (vref 1 n))) (%over h n 3) (%over d n 2))))
                  ((if (int< kind 3) #t (int= kind n-unset))
                    ((fn (_ s)
                       (self (rest l) (int+ w (box-width n))
                             (if (int< h (int- (box-height n) s)) (int- (box-height n) s) h)
                             (if (int< d (int+ (box-depth n) s)) (int+ (box-depth n) s) d)))
                     (%shift n)))
                  ((int= kind n-penalty) (self (rest l) w h d))
                  ((int< kind 6) (self (rest l) w h d))
                  ((int= kind n-special) (self (rest l) w h d))
                  ; A word not broken at a discretionary has what stands
                  ; there when it is whole.
                  ((int= kind n-disc) (self (List append (vref 3 n) (rest l)) w h d))
                  (#t (tex-missing t "every kind of node in a horizontal box"))))
              (first l)))))
       nodes 0 0 0))
    (def natural (first size))
    (def w (if exactly? width (int+ natural width)))
    (def set (%glue-set t (int- w natural) stretch shrink nodes #t (int-par t i-hbadness)))
    ; An overfull box is marked with a rule at its end, as high and as
    ; deep as the box (tex.web 666).
    (Vector of n-hlist w (first (rest (rest size))) (first (rest size)) 0
            (if (first (rest (rest (rest set))))
                (List append nodes (list (rule-node (dimen-par t d-overfull-rule) rule-running rule-running)))
                nodes)
            (first set) (first (rest set)) (first (rest (rest set))))))

; The list NODES as a vertical box: as wide as the widest of its nodes,
; HEIGHT high when EXACTLY?, else HEIGHT higher than they are together,
; and as deep as its last box or rule, but no deeper than MOST: what is
; over goes into the height (tex.web 668-671).
(def vpack
  (fn (_ t nodes height exactly? most)
    (def stretch (Vector of 0 0 0 0))
    (def shrink (Vector of 0 0 0 0))
    ; (NATURAL DEPTH WIDTH)
    (def size
      ((fn (self l x d w)
         (match
           ((null? l) (list x d w))
           (#t
             ((fn (_ n)
                (def kind (node-kind n))
                (match
                  ((if (int< kind 3) #t (int= kind n-unset))
                    ((fn (_ across) (self (rest l) (int+ x (int+ d (box-height n))) (box-depth n) (if (int< w across) across w)))
                     (int+ (box-width n) (%shift n))))
                  ((int= kind n-glue)
                    (do (%total! (vref 1 n) stretch shrink)
                        (self (rest l) (int+ x (int+ d (spec-width (vref 1 n)))) 0 (%over w n 1))))
                  ((int= kind n-kern) (self (rest l) (int+ x (int+ d (vref 1 n))) 0 w))
                  ((int= kind n-penalty) (self (rest l) x d w))
                  ((int< kind 6) (self (rest l) x d w))
                  ((int= kind n-special) (self (rest l) x d w))
                  (#t (tex-missing t "every kind of node in a vertical box"))))
              (first l)))))
       nodes 0 0 0))
    (def d (first (rest size)))
    (def natural (if (int< most d) (int- (int+ (first size) d) most) (first size)))
    (def h (if exactly? height (int+ natural height)))
    (def set (%glue-set t (int- h natural) stretch shrink nodes #f (int-par t i-vbadness)))
    (Vector of n-vlist (first (rest (rest size))) (if (int< most d) most d) h 0 nodes
            (first set) (first (rest set)) (first (rest (rest set))))))

; BOX, just made of an entry of an alignment or of a row of one, as a
; box not yet set that spans SPAN columns more than its own.  It keeps
; how much its glue of the highest order can stretch and shrink (tex.web
; 796).
(def box-unset
  (fn (_ box span)
    (def stretch (Vector of 0 0 0 0))
    (def shrink (Vector of 0 0 0 0))
    ((fn (self l)
       (unless (null? l)
         (do (when (int= (node-kind (first l)) n-glue) (%total! (vref 1 (first l)) stretch shrink))
             (self (rest l)))))
     (box-list box))
    (Vector of n-unset (box-width box) (box-depth box) (box-height box) span (box-list box)
            (%highest stretch) (vref (%highest stretch) stretch) (%highest shrink) (vref (%highest shrink) shrink))))

; The entry U, not yet set, as a box: SIZE wide when HORIZONTAL?, its
; glue set as if it were AS wide, and as high and as deep as ROW, the
; row it is in; else SIZE high and as wide as ROW (tex.web 810, 811).
(def box-set
  (fn (_ u horizontal? size as row)
    (def natural (if horizontal? (box-width u) (box-height u)))
    (def set
      (match ((int= as natural) (list 0 0 real-zero))
             ((int< natural as)
               (list 1 (vref 6 u) (if (int= 0 (vref 7 u)) real-zero (real-ratio (int- as natural) (vref 7 u)))))
             (#t
               (list 2 (vref 8 u)
                     (match ((int= 0 (vref 9 u)) real-zero)
                            ((if (int= 0 (vref 8 u)) (int< (vref 9 u) (int- natural as)) #f) real-one)
                            (#t (real-ratio (int- natural as) (vref 9 u))))))))
    (if horizontal?
        (Vector of n-hlist size (box-depth row) (box-height row) 0 (box-list u)
                (first set) (first (rest set)) (first (rest (rest set))))
        (Vector of n-vlist (box-width row) (box-depth u) size 0 (box-list u)
                (first set) (first (rest set)) (first (rest (rest set)))))))

; A \vbox made a \vtop: its height is its first node's, when that is a
; box or a rule, and the rest is depth (tex.web 1087).
(def box-vtop!
  (fn (_ box)
    (def h ((fn (_ l) (if (null? l) 0 (if (int< (node-kind (first l)) 3) (box-height (first l)) 0))) (box-list box)))
    (vset! 2 (int+ (int- (box-depth box) h) (box-height box)) box)
    (vset! 3 h box)
    box))

; A box like BOX that can be put on a list in its own right.
(def box-copy
  (fn (_ b)
    (Vector of (vref 0 b) (vref 1 b) (vref 2 b) (vref 3 b) (vref 4 b) (vref 5 b) (vref 6 b) (vref 7 b) (vref 8 b))))

; The width glue G takes in a box whose glue is set by SIGN, ORDER and
; RATIO, and what the box's glue has then been given: (WIDTH GIVEN TOTAL).
; Glue is placed by the whole stretch or shrink so far, TOTAL, times the
; ratio and rounded, less what earlier glue was GIVEN: the rounding of one
; piece is made up in the next, and never adds up across the box (tex.web
; 625, 634).
(def %glue-width
  (fn (_ g sign order ratio given total)
    ((fn (_ moved)
       (match ((null? moved) (list (spec-width g) given total))
              (#t ((fn (_ now) (list (int+ (int- (spec-width g) given) now) now moved))
                   (real-times-round ratio moved)))))
     (match ((if (int= sign 1) (int= (spec-stretch-order g) order) #f) (int+ total (spec-stretch g)))
            ((if (int= sign 2) (int= (spec-shrink-order g) order) #f) (int- total (spec-shrink g)))
            (#t ())))))

; BOX written out, S boxes deep, with its reference point at H and V.
(def %box-out
  (fn (_ t box h v s) (if (int= (node-kind box) n-vlist) (%vlist-out t box h v s) (%hlist-out t box h v s))))

; Where the first of the leaders goes in glue that begins at AT and is
; ROOM long, the leaders each SIZE long, and how far apart they are:
; (START . BETWEEN).  \leaders are where they would be had they been
; laid from the box's EDGE on, \cleaders are packed in the middle, and
; \xleaders are spread evenly, the room left over between them and at
; both ends (tex.web 627).
(def %leader-places
  (fn (_ kind at edge room size)
    ((fn (_ count left)
       (match
         ((int= kind 1)
           ((fn (_ x) (pair (if (int< x at) (int+ x size) x) 0))
            (int+ edge (int* size (int/ (int- at edge) size)))))
         ((int= kind 2) (pair (int+ at (int/ left 2)) 0))
         (#t
           ((fn (_ between) (pair (int+ at (int/ (int- left (int* (int- count 1) between)) 2)) between))
            (int/ left (int+ count 1))))))
     (int/ room size) (int% room size))))

; The leaders of glue node G, which is WD wide in the horizontal box BOX
; and begins at AT, are written out: a rule fills the glue, and a box is
; repeated as often as it fits.  The 10 units more are TeX's allowance
; for the rounding of the glue (tex.web 626-628).
(def %hleaders!
  (fn (_ t box g wd at h v s)
    (def d (tx t t-dvi))
    (def lead (vref 3 g))
    (match
      ((int= (node-kind lead) n-rule)
        ((fn (_ ht dp)
           (when (if (int< 0 (int+ ht dp)) (int< 0 wd) #f)
             (do (dvi-synch-h! d at)
                 (dvi-synch-v! d (int+ v dp))
                 (dvi-rule! d #t (int+ ht dp) wd))))
         (if (int= (box-height lead) rule-running) (box-height box) (box-height lead))
         (if (int= (box-depth lead) rule-running) (box-depth box) (box-depth lead))))
      ((if (int< 0 (box-width lead)) (int< 0 wd) #f)
        ((fn (_ size end)
           ((fn (_ places)
              ((fn (self x)
                 (unless (int< end (int+ x size))
                   (do (dvi-synch-v! d (int+ v (box-shift lead)))
                       (dvi-synch-h! d x)
                       ((fn (_ place)
                          (%box-out t lead x (int+ v (box-shift lead)) (int+ s 1))
                          (dvi-place! d place))
                        (dvi-place d))
                       (self (int+ (int+ x size) (rest places))))))
               (first places)))
            (%leader-places (vref 2 g) at h (int+ wd 10) size)))
         (box-width lead) (int+ at (int+ wd 10))))
      (#t ()))))

; The leaders of glue node G, which is HT high in the vertical box BOX
; and begins at AT, the box's left edge at H and its top at TOP (tex.web
; 635-637).
(def %vleaders!
  (fn (_ t box g ht at h top s)
    (def d (tx t t-dvi))
    (def lead (vref 3 g))
    (match
      ((int= (node-kind lead) n-rule)
        ((fn (_ wd)
           (when (if (int< 0 ht) (int< 0 wd) #f)
             (do (dvi-synch-h! d h)
                 (dvi-synch-v! d (int+ at ht))
                 (dvi-rule! d #f ht wd))))
         (if (int= (box-width lead) rule-running) (box-width box) (box-width lead))))
      ((if (int< 0 (int+ (box-height lead) (box-depth lead))) (int< 0 ht) #f)
        ((fn (_ size end)
           ((fn (_ places)
              ((fn (self y)
                 (unless (int< end (int+ y size))
                   (do (dvi-synch-h! d (int+ h (box-shift lead)))
                       (dvi-synch-v! d (int+ y (box-height lead)))
                       ((fn (_ place)
                          (%box-out t lead (int+ h (box-shift lead)) (int+ y (box-height lead)) (int+ s 1))
                          (dvi-place! d place))
                        (dvi-place d))
                       (self (int+ (int+ y size) (rest places))))))
               (first places)))
            (%leader-places (vref 2 g) at top (int+ ht 10) size)))
         (int+ (box-height lead) (box-depth lead)) (int+ at (int+ ht 10))))
      (#t ()))))

; The words of the \special N written at H and V (tex.web 1368).
(def %special!
  (fn (_ t n h v)
    (def d (tx t t-dvi))
    (dvi-synch-h! d h)
    (dvi-synch-v! d v)
    (dvi-special! d ((vref 1 n)))))

; The horizontal box BOX written out with its left edge at H and its
; baseline at V, S boxes deep (tex.web 619-625).
(def %hlist-out
  (fn (_ t box h v s)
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
              ((if (int= kind n-kern) #t (int= kind n-math)) (self (rest l) (int+ at (vref 1 n)) given total))
              ((int= kind n-glue)
                ((fn (_ got)
                   (unless (int= 0 (vref 2 n)) (%hleaders! t box n (first got) at h v s))
                   (self (rest l) (int+ at (first got)) (first (rest got)) (first (rest (rest got)))))
                 (%glue-width (vref 1 n) sign order ratio given total)))
              ((int= kind n-rule)
                ; A rule's height and depth are the box's where they were
                ; left to run, and a rule with no area is not written.
                ((fn (_ ht dp wd)
                   (when (if (int< 0 (int+ ht dp)) (int< 0 wd) #f)
                     (do (dvi-synch-h! d at)
                         (dvi-synch-v! d (int+ v dp))
                         (dvi-rule! d #t (int+ ht dp) wd)))
                   (self (rest l) (int+ at wd) given total))
                 (if (int= (box-height n) rule-running) (box-height box) (box-height n))
                 (if (int= (box-depth n) rule-running) (box-depth box) (box-depth n))
                 (box-width n)))
              ((int< kind 2)
                (do (unless (null? (box-list n))
                      ((fn (_ place)
                         (%box-out t n at (int+ v (box-shift n)) (int+ s 1))
                         (dvi-place! d place))
                       (dvi-place d)))
                    (self (rest l) (int+ at (box-width n)) given total)))
              ((int= kind n-penalty) (self (rest l) at given total))
              ((int< kind 6) (self (rest l) at given total))
              ((int= kind n-special)
                (do (%special! t n at v) (self (rest l) at given total)))
              ((int= kind n-disc) (self (List append (vref 3 n) (rest l)) at given total))
              (#t (tex-missing t "every kind of node on a page"))))
          (first l))))
     (box-list box) h 0 0)
    (dvi-prune! d began)
    (when (int< 0 s) (dvi-pop! d began))))

; The vertical box BOX written out with its left edge at H and its
; baseline at V, S boxes deep (tex.web 629-637).
(def %vlist-out
  (fn (_ t box h v s)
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
              ((int= kind n-kern) (self (rest l) (int+ at (vref 1 n)) given total))
              ((int= kind n-glue)
                ((fn (_ got)
                   (unless (int= 0 (vref 2 n)) (%vleaders! t box n (first got) at h (int- v (box-height box)) s))
                   (self (rest l) (int+ at (first got)) (first (rest got)) (first (rest (rest got)))))
                 (%glue-width (vref 1 n) sign order ratio given total)))
              ((int= kind n-rule)
                ((fn (_ thick wd)
                   (when (if (int< 0 thick) (int< 0 wd) #f)
                     (do (dvi-synch-h! d h)
                         (dvi-synch-v! d (int+ at thick))
                         (dvi-rule! d #f thick wd)))
                   (self (rest l) (int+ at thick) given total))
                 (int+ (box-height n) (box-depth n))
                 (if (int= (box-width n) rule-running) (box-width box) (box-width n))))
              ((int< kind 2)
                (match
                  ((null? (box-list n)) (self (rest l) (int+ at (int+ (box-height n) (box-depth n))) given total))
                  (#t
                    ((fn (_ base)
                       (dvi-synch-v! d base)
                       ((fn (_ place)
                          (%box-out t n (int+ h (box-shift n)) base (int+ s 1))
                          (dvi-place! d place))
                        (dvi-place d))
                       (self (rest l) (int+ base (box-depth n)) given total))
                     (int+ at (box-height n))))))
              ((int= kind n-penalty) (self (rest l) at given total))
              ((int< kind 6) (self (rest l) at given total))
              ((int= kind n-special)
                (do (%special! t n h at) (self (rest l) at given total)))
              (#t (tex-missing t "every kind of node on a page"))))
          (first l))))
     (box-list box) (int- v (box-height box)) 0 0)
    (dvi-prune! d began)
    (when (int< 0 s) (dvi-pop! d began))))

; The comment a DVI file's preamble carries: the time of the run.
(def %stamp
  (fn (_ t)
    (def two (fn (_ n) ((fn (_ m) (Str8 append (Str8 str (int/ m 10)) (Str8 str (int% m 10))))
                        (int% (if (int< n 0) (int- 0 n) n) 100))))
    (Str8 append " TeX output " (Str8 str (int-par t i-year)) "." (two (int-par t i-month)) "."
                 (two (int-par t i-day)) ":" (two (int/ (int-par t i-time) 60)) (two (int% (int-par t i-time) 60)))))

; BOX is a page of the DVI file, set \hoffset to the right and \voffset
; down (tex.web 638-640).
(def ship-out
  (fn (_ t box)
    (def d (tx t t-dvi))
    (def mag (int-par t i-mag))
    (when (if (int< mag 1) #t (int< 32768 mag)) (tex-error t "Illegal magnification has been changed to 1000"))
    (dvi-size! d (int+ (int+ (box-height box) (box-depth box)) (dimen-par t d-v-offset))
               (int+ (box-width box) (dimen-par t d-h-offset)))
    ; A page carries \count0 to \count9 as they stand.
    (dvi-page! d
      ((fn (self i) (if (int< 9 i) () (pair (cell-value (vref i (tx t t-counts))) (self (int+ i 1))))) 0)
      mag (%stamp t))
    (%box-out t box (dimen-par t d-h-offset) (int+ (box-height box) (dimen-par t d-v-offset)) 0)
    (dvi-end-page! d)))

(provide tex/box n-hlist n-vlist n-rule n-ligature n-glue n-kern n-char node-kind char-node ligature-node
         kern-node glue-spec glue-node leader-node rule-node rule-running box-width box-depth box-height box-shift n-penalty penalty-node null-box
         box-list box-copy box-vtop! hpack vpack ship-out n-disc n-math explicit-kern-node disc-node badness
         n-ins n-mark n-adjust n-special special-node ins-node mark-node adjust-node box-migrate n-unset box-unset box-set math-node)
