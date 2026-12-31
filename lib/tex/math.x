; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/math.x -- a formula made into boxes
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A formula is read into a math list (tex.web part 34): the nodes of any
; list, and noads, which say what a thing is and leave how it is set for
; when the formula is whole.  A noad is a vector
;
;   (KIND NUCLEUS SUPERSCRIPT SUBSCRIPT EXTRA HLIST)
;
; KIND from %ord to %right; the three fields each a vector (TYPE A B),
; TYPE 0 for an empty one, 1 for the character B of family A, 2 for the
; box A, 3 for the math list A and 4 for a character that a character of
; its own text font follows; EXTRA what the kind needs, an operator's
; limits, a delimiter (SMALL-FAMILY SMALL-CHAR LARGE-FAMILY LARGE-CHAR),
; an accent's character as a field; and HLIST the nodes the noad
; becomes.  A fraction is
;
;   (41 THICKNESS NUMERATOR DENOMINATOR (LEFT . RIGHT) HLIST)
;
; its rule's thickness, %default for the font's own, two fields and two
; delimiters.  (30 STYLE) changes the style, and (31 D T S SS) holds a
; list for each of the four.
;
; math-to-hlist makes a math list a horizontal list (part 36): a first
; pass sets each noad's nucleus and scripts in the style current there,
; and a second puts the space and the penalties between them.
(module tex/math)

(import tex/vec vref vset!)
(import tex/state
  dimen-par spec-make spec-width spec-stretch spec-shrink spec-stretch-order spec-shrink-order
  t-fams t-font-ints t-mu-glues i-bin-op-penalty i-rel-penalty i-delimiter-factor
  d-delimiter-shortfall d-null-delimiter-space d-script-space t-fonts tx cell-value tex-error
  tex-missing int-par)
(import x/codec/bytes)
(import tex/arith xn-over-d nx-plus-y x-over-n real-zero)
(import tex/tfm tfm-char? tfm-width tfm-height tfm-depth tfm-italic tfm-lig-kern tfm-tag tfm-rem tfm-exten)
(import tex/scan font-param)
(import tex/box n-hlist n-vlist n-rule n-glue n-kern n-penalty n-char node-kind char-node kern-node glue-node
        rule-node rule-running penalty-node null-box box-width box-depth box-height box-shift box-list hpack
        vpack)
(import x/core/doors int+ int- int* int/ int% int< int= str-byte-sub)

; --- noads -------------------------------------------------------------------
(def n-style 30) (def n-choice 31)
(def n-ord 32) (def n-op 33) (def n-bin 34) (def n-rel 35) (def n-open 36) (def n-close 37)
(def n-punct 38) (def n-inner 39) (def n-radical 40) (def n-fraction 41) (def n-under 42)
(def n-over 43) (def n-accent 44) (def n-vcenter 45) (def n-left 46) (def n-right 47)

; A fraction's rule as thick as the font says (tex.web 683), and the glue
; and kerns measured in math units, and the glue \nonscript leaves
; (tex.web 149, 155).
(def math-default 1073741824)
(def mu-glue 99)
(def cond-math-glue 98)

(def field-make (fn (_) (Vector of 0 () ())))
(def noad-make (fn (_ kind) (Vector of kind (field-make) (field-make) (field-make) (if (int= kind n-op) 0 ()) ())))
(def fraction-make
  (fn (_ thickness numerator left right)
    (Vector of n-fraction thickness (Vector of 3 numerator ()) (field-make) (pair left right) ())))
(def style-node (fn (_ style) (Vector of n-style style)))
(def choice-node (fn (_) (Vector of n-choice () () () ())))
(def null-delimiter (list 0 0 0 0))

(def %type (fn (_ field) (vref 0 field)))
(def %empty? (fn (_ field) (int= 0 (vref 0 field))))
; FIELD is what the field FROM is.
(def field-copy! (fn (_ field from) (vset! 0 (vref 0 from) field) (vset! 1 (vref 1 from) field) (vset! 2 (vref 2 from) field)))

; --- sizes and fonts ---------------------------------------------------------

; The styles are 0 display, 2 text, 4 script and 6 scriptscript, each one
; more when cramped; a style's size is 0 for text, 16 for script and 32
; for scriptscript (tex.web 699, 703).
(def %size (fn (_ style) (if (int< style 4) 0 (int* 16 (int/ (int- style 2) 2)))))
(def %cramped (fn (_ style) (int+ 1 (int* 2 (int/ style 2)))))
(def %sub-style (fn (_ style) (int+ 5 (int* 2 (int/ style 4)))))
(def %sup-style (fn (_ style) (int+ (int+ 4 (int* 2 (int/ style 4))) (int% style 2))))
(def %num-style (fn (_ style) (int- (int+ style 2) (int* 2 (int/ style 6)))))
(def %denom-style (fn (_ style) (int- (int+ 3 (int* 2 (int/ style 2))) (int* 2 (int/ style 6)))))

; The font of family FAM at SIZE, its number.
(def %fam-font (fn (_ t fam size) (cell-value (vref (int+ fam size) (tx t t-fams)))))
(def %font (fn (_ t f) ((tx t t-fonts) get f)))

; Parameter N of the symbol font, family 2, and of the extension font,
; family 3, at SIZE (tex.web 700, 701).
(def %sy (fn (_ t size n) (font-param t (%fam-font t 2 size) n)))
(def %ex (fn (_ t size n) (font-param t (%fam-font t 3 size) n)))
(def %x-height (fn (_ t size) (%sy t size 5)))
(def %quad (fn (_ t size) (%sy t size 6)))
(def %axis (fn (_ t size) (%sy t size 22)))
(def %rule (fn (_ t size) (%ex t size 8)))

; A math unit at STYLE's size: an eighteenth of the symbol font's quad.
(def %mu (fn (_ t style) (x-over-n (%quad t (%size style)) 18)))

(def %abs (fn (_ n) (if (int< n 0) (int- 0 n) n)))
(def %half (fn (_ x) (if (int= 0 (int% x 2)) (int/ x 2) (int/ (int+ x 1) 2))))

; X math units as a length, the unit M (tex.web 716).
(def %mu-mult
  (fn (_ x m)
    ((fn (_ n)
       ((fn (_ n f)
          ((fn (_ got) (if (null? got) 0 got))
           (nx-plus-y n x (first (xn-over-d x f 65536)) 1073741823)))
        (if (int< (int- m (int* n 65536)) 0) (int- n 1) n)
        (if (int< (int- m (int* n 65536)) 0) (int+ (int- m (int* n 65536)) 65536) (int- m (int* n 65536)))))
     (x-over-n m 65536))))

; Glue G, given in math units, as glue: what is infinite stays as it is.
(def %math-glue
  (fn (_ g m)
    (spec-make (%mu-mult (spec-width g) m)
               (if (int= 0 (spec-stretch-order g)) (%mu-mult (spec-stretch g) m) (spec-stretch g))
               (if (int= 0 (spec-shrink-order g)) (%mu-mult (spec-shrink g) m) (spec-shrink g))
               (spec-stretch-order g) (spec-shrink-order g))))

; --- boxes -------------------------------------------------------------------

(def %vbox (fn (_ width depth height nodes) (Vector of n-vlist width depth height 0 nodes 0 0 real-zero)))
(def %natural (fn (_ t nodes) (hpack t nodes 0 #f)))
(def %vnatural (fn (_ t nodes) (vpack t nodes 0 #f 1073741823)))

; A rule T thick that runs the width of its box, and the box B under one,
; K above it and T above the rule (tex.web 704, 705).
(def %fraction-rule (fn (_ thick) (rule-node rule-running 0 thick)))
(def %overbar
  (fn (_ t b k thick) (%vnatural t (list (kern-node thick) (%fraction-rule thick) (kern-node k) b))))

; Character C of font F in a box as wide as it and its italic correction
; (tex.web 709).
(def %char-box
  (fn (_ t f c)
    ((fn (_ font)
       (Vector of n-hlist (int+ (tfm-width font c) (tfm-italic font c)) (tfm-depth font c) (tfm-height font c) 0
               (list (char-node f c)) 0 0 real-zero))
     (%font t f))))

(def %height-plus-depth (fn (_ t f c) ((fn (_ font) (int+ (tfm-height font c) (tfm-depth font c))) (%font t f))))

; A delimiter built of pieces by recipe R of font F, at least V high: its
; bottom, the repeated piece as often as is needed, its middle and as
; many again when it has one, and its top (tex.web 713, 714).
(def %extensible
  (fn (_ t f r v)
    (def top (first r))
    (def mid (first (rest r)))
    (def bot (first (rest (rest r))))
    (def rep (first (rest (rest (rest r)))))
    (def font (%font t f))
    (def u (%height-plus-depth t f rep))
    (def fixed
      (int+ (if (int= bot 0) 0 (%height-plus-depth t f bot))
            (int+ (if (int= mid 0) 0 (%height-plus-depth t f mid)) (if (int= top 0) 0 (%height-plus-depth t f top)))))
    ; (HEIGHT . STEPS)
    (def need
      ((fn (self w n)
         (if (if (int< 0 u) (int< w v) #f) (self (int+ w (if (int= mid 0) u (int+ u u))) (int+ n 1)) (pair w n)))
       fixed 0))
    (def reps (fn (self k l) (if (int< k 1) l (self (int- k 1) (pair (%char-box t f rep) l)))))
    ; The pieces are stacked from the bottom up, so the list is built from
    ; its end.
    (def nodes
      ((fn (_ l) (if (int= top 0) l (pair (%char-box t f top) l)))
       ((fn (_ l) (if (int= mid 0) l (reps (rest need) (pair (%char-box t f mid) l))))
        (reps (rest need) (if (int= bot 0) () (list (%char-box t f bot)))))))
    ((fn (_ h)
       (%vbox (int+ (tfm-width font rep) (tfm-italic font rep)) (int- (first need) h) h nodes))
     (if (null? nodes) 0 (box-height (first nodes))))))

; The delimiter D at least V high for SIZE: the first character large
; enough of those that follow its small character and then its large
; one, in the fonts of the family from SIZE up to text size; a character
; built of pieces when one is reached; else the largest met.  It is
; centred on the axis (tex.web 706-710).
(def %var-delimiter
  (fn (_ t d size v)
    ; (FONT CHAR HEIGHT): the best so far.
    (def best (Vector of 0 0 0))
    ; The characters from Y in font G: #t when one will do.
    (def chain
      (fn (self g y)
        ((fn (_ font)
           (match
             ((not (tfm-char? font y)) #f)
             ((int= (tfm-tag font y) 3) (do (vset! 0 g best) (vset! 1 y best) #t))
             (#t
               ((fn (_ u)
                  (def better? (int< (vref 2 best) u))
                  (when better? (do (vset! 0 g best) (vset! 1 y best) (vset! 2 u best)))
                  (match ((if better? (not (int< u v)) #f) #t)
                         ((int= (tfm-tag font y) 2) (self g (tfm-rem font y)))
                         (#t #f)))
                (int+ (tfm-height font y) (tfm-depth font y))))))
         (%font t g))))
    (def look
      (fn (_ fam x)
        (if (if (int= fam 0) (int= x 0) #f) #f
            ((fn (self z)
               (if (int< z 0) #f
                   ((fn (_ g) (if (if (int= g 0) #f (chain g x)) #t (self (int- z 16)))) (%fam-font t fam z))))
             size))))
    (unless (look (first d) (first (rest d))) (look (first (rest (rest d))) (first (rest (rest (rest d))))))
    (def f (vref 0 best))
    (def c (vref 1 best))
    (def b
      (match ((int= f 0) (null-box (dimen-par t d-null-delimiter-space)))
             ((int= (tfm-tag (%font t f) c) 3) (%extensible t f (tfm-exten (%font t f) (tfm-rem (%font t f) c)) v))
             (#t (%char-box t f c))))
    (vset! 4 (int- (%half (int- (box-height b) (box-depth b))) (%axis t size)) b)
    b))

; The box B made W wide, what is in it centred (tex.web 715).
(def %rebox
  (fn (_ t b w)
    (match
      ((if (int= (box-width b) w) #t (null? (box-list b))) (do (vset! 1 w b) b))
      (#t
        ((fn (_ b)
           ((fn (_ nodes)
              (hpack t
                (pair (glue-node %ss-glue)
                      (List append
                        ; A lone character is as wide as its box was, its
                        ; italic correction with it.
                        ((fn (_ p)
                           (if (if (int= (node-kind p) n-char) (null? (rest nodes)) #f)
                               ((fn (_ cw) (if (int= cw (box-width b)) nodes (list p (kern-node (int- (box-width b) cw)))))
                                (tfm-width (%font t (vref 1 p)) (vref 2 p)))
                               nodes))
                         (first nodes))
                        (list (glue-node %ss-glue))))
                w #t))
            (box-list b)))
         (if (int= (node-kind b) n-vlist) (%natural t (list b)) b))))))
(def %ss-glue (spec-make 0 65536 65536 1 1))

; The character of FIELD at SIZE: (FONT . CHAR), or nil, and the field
; empty, when its font lacks it.  A family with no font stops the run
; (tex.web 722, 723).
(def %fetch
  (fn (_ t field size)
    ((fn (_ f c)
       (match
         ((int= f 0)
           (tex-error t
             (Str8 append (match ((int= size 0) "\\textfont") ((int= size 16) "\\scriptfont") (#t "\\scriptscriptfont"))
                          " " (Str8 str (vref 1 field)) " is undefined (character "
                          ((fn (_ w) (Bytes put-u8 w c)
                             ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written w)))
                           (Bytes writer))
                          ")")))
         ((tfm-char? (%font t f) c) (pair f c))
         (#t (do (vset! 0 0 field) ()))))
     (%fam-font t (vref 1 field) size) (vref 2 field))))

; --- a math list as a horizontal list ----------------------------------------

; The spacing between two noads by their kinds, the left one's row: 0
; none, 1 a thin space in display and text styles, 2 a thin space, 3 a
; medium space and 4 a thick one in those styles (tex.web 764).
(def %spacing
  (Vector of
    (Vector of 0 2 3 4 0 0 0 1)
    (Vector of 2 2 0 4 0 0 0 1)
    (Vector of 3 3 0 0 3 0 0 3)
    (Vector of 4 4 0 0 4 0 0 4)
    (Vector of 0 0 0 0 0 0 0 0)
    (Vector of 0 2 3 4 0 0 0 1)
    (Vector of 1 1 0 1 1 1 1 1)
    (Vector of 1 2 3 4 1 0 1 1)))

; The math list MLIST, first item first, as a horizontal list in STYLE,
; with penalties after its binary operations and relations when
; PENALTIES? (tex.web 726).
(def math-to-hlist
  (fn (mlist-to-hlist t mlist style penalties?)
    ; (STYLE MAX-HEIGHT MAX-DEPTH): the style as it stands, and the
    ; height and depth of the tallest noad so far.
    (def s (Vector of style 0 0))
    (def cur (fn (_) (vref 0 s)))
    (def size (fn (_) (%size (vref 0 s))))
    (def display? (fn (_) (int< (vref 0 s) 2)))

    ; What FIELD holds, set in STYLE, as a box (tex.web 720).
    (def clean-box
      (fn (_ field style)
        (def q
          (match ((int= (%type field) 1)
                   ((fn (_ n) (field-copy! (vref 1 n) field) (mlist-to-hlist t (list n) style #f)) (noad-make n-ord)))
                 ((int= (%type field) 2) (list (vref 1 field)))
                 ((int= (%type field) 3) (mlist-to-hlist t (vref 1 field) style #f))
                 (#t (list (null-box 0)))))
        (def x
          (match ((null? q) (%natural t q))
                 ((int= (node-kind (first q)) n-char) (%natural t q))
                 ((if (null? (rest q)) (if (int< (node-kind (first q)) 2) (int= 0 (box-shift (first q))) #f) #f) (first q))
                 (#t (%natural t q))))
        ; A character's italic correction after it is not wanted.
        ((fn (_ l)
           (when (if (null? l) #f (if (int= (node-kind (first l)) n-char)
                                      (if (null? (rest l)) #f
                                          (if (null? (rest (rest l))) (int= (node-kind (first (rest l))) n-kern) #f))
                                      #f))
             (vset! 5 (list (first l)) x)))
         (box-list x))
        x))

    ; --- the noads, each made its box ---

    (def make-over
      (fn (_ q)
        ((fn (_ thick)
           (vset! 1 (Vector of 2 (%overbar t (clean-box (vref 1 q) (%cramped (cur))) (int* 3 thick) thick) ()) q))
         (%rule t (size)))))

    (def make-under
      (fn (_ q)
        (def thick (%rule t (size)))
        (def x (clean-box (vref 1 q) (cur)))
        (def y (%vnatural t (list x (kern-node (int* 3 thick)) (%fraction-rule thick))))
        (def delta (int+ (int+ (box-height y) (box-depth y)) thick))
        (vset! 3 (box-height x) y)
        (vset! 2 (int- delta (box-height x)) y)
        (vset! 1 (Vector of 2 y ()) q)))

    (def make-vcenter
      (fn (_ q)
        ((fn (_ v)
           ((fn (_ delta)
              (vset! 3 (int+ (%axis t (size)) (%half delta)) v)
              (vset! 2 (int- delta (box-height v)) v))
            (int+ (box-height v) (box-depth v))))
         (vref 1 (vref 1 q)))))

    (def make-radical
      (fn (_ q)
        (def thick (%rule t (size)))
        (def x (clean-box (vref 1 q) (%cramped (cur))))
        (def clr0 (if (display?) (int+ thick (int/ (%abs (%x-height t (size))) 4)) (int+ thick (int/ (%abs thick) 4))))
        (def y (%var-delimiter t (vref 4 q) (size) (int+ (int+ (int+ (box-height x) (box-depth x)) clr0) thick)))
        (def delta (int- (box-depth y) (int+ (int+ (box-height x) (box-depth x)) clr0)))
        (def clr (if (int< 0 delta) (int+ clr0 (%half delta)) clr0))
        (vset! 4 (int- 0 (int+ (box-height x) clr)) y)
        (vset! 1 (Vector of 2 (%natural t (list y (%overbar t x clr (box-height y)))) ()) q)))

    (def make-accent
      (fn (_ q)
        ((fn (_ got)
           (unless (null? got)
             ((fn (_ f font)
                ; The accent is moved right by the kern between the
                ; nucleus and the font's \skewchar (tex.web 741).
                (def skew
                  (if (int= (%type (vref 1 q)) 1)
                      ((fn (_ nuc)
                         (if (null? nuc) 0
                             ((fn (_ step) (if (null? step) 0 (if (eq? (first step) (lit kern)) (rest step) 0)))
                              (tfm-lig-kern (%font t (first nuc)) (rest nuc) (vref 1 ((tx t t-font-ints) get (first nuc)))))))
                       (%fetch t (vref 1 q) (size)))
                      0))
                (def x0 (clean-box (vref 1 q) (%cramped (cur))))
                (def w (box-width x0))
                ; A wider accent, when the font has one no wider than
                ; what it goes over (tex.web 740).
                (def c
                  ((fn (self c)
                     (if (int= (tfm-tag font c) 2)
                         ((fn (_ y) (if (if (tfm-char? font y) (not (int< w (tfm-width font y))) #f) (self y) c))
                          (tfm-rem font c))
                         c))
                   (rest got)))
                (def xh (font-param t f 5))
                (def delta0 (if (int< (box-height x0) xh) (box-height x0) xh))
                ; A character with scripts is accented before they are
                ; attached (tex.web 742).
                (def swap?
                  (if (if (%empty? (vref 2 q)) (not (%empty? (vref 3 q))) #t) (int= (%type (vref 1 q)) 1) #f))
                (def x
                  (if swap?
                      ((fn (_ n)
                         (field-copy! (vref 1 n) (vref 1 q))
                         (field-copy! (vref 2 n) (vref 2 q))
                         (field-copy! (vref 3 n) (vref 3 q))
                         (vset! 0 0 (vref 2 q))
                         (vset! 0 0 (vref 3 q))
                         (vset! 0 3 (vref 1 q))
                         (vset! 1 (list n) (vref 1 q))
                         (clean-box (vref 1 q) (cur)))
                       (noad-make n-ord))
                      x0))
                (def delta (if swap? (int- (int+ delta0 (box-height x)) (box-height x0)) delta0))
                (def h (box-height x))
                (def a (%char-box t f c))
                (vset! 4 (int+ skew (%half (int- w (box-width a)))) a)
                (vset! 1 0 a)
                (def y (%vnatural t (list a (kern-node (int- 0 delta)) x)))
                (vset! 1 (box-width x) y)
                (when (int< (box-height y) h)
                  (do (vset! 5 (pair (kern-node (int- h (box-height y))) (box-list y)) y)
                      (vset! 3 h y)))
                (vset! 0 2 (vref 1 q))
                (vset! 1 y (vref 1 q)))
              (first got) (%font t (first got)))))
         (%fetch t (vref 4 q) (size)))))

    (def make-fraction
      (fn (_ q)
        (def thick (if (int= (vref 1 q) math-default) (%rule t (size)) (vref 1 q)))
        (def x0 (clean-box (vref 2 q) (%num-style (cur))))
        (def z0 (clean-box (vref 3 q) (%denom-style (cur))))
        (def x (if (int< (box-width x0) (box-width z0)) (%rebox t x0 (box-width z0)) x0))
        (def z (if (int< (box-width x0) (box-width z0)) z0 (%rebox t z0 (box-width x0))))
        (def up0 (if (display?) (%sy t (size) 8) (if (int= thick 0) (%sy t (size) 10) (%sy t (size) 9))))
        (def down0 (if (display?) (%sy t (size) 11) (%sy t (size) 12)))
        (def axis (%axis t (size)))
        (def delta (%half thick))
        ; (UP . DOWN): how far the numerator is raised and the
        ; denominator lowered (tex.web 745, 746).
        (def shifts
          (if (int= thick 0)
              ((fn (_ clr)
                 ((fn (_ d) (if (int< 0 d) (pair (int+ up0 d) (int+ down0 d)) (pair up0 down0)))
                  (%half (int- clr (int- (int- up0 (box-depth x)) (int- (box-height z) down0))))))
               (if (display?) (int* 7 (%rule t (size))) (int* 3 (%rule t (size)))))
              ((fn (_ clr)
                 ((fn (_ d1 d2) (pair (if (int< 0 d1) (int+ up0 d1) up0) (if (int< 0 d2) (int+ down0 d2) down0)))
                  (int- clr (int- (int- up0 (box-depth x)) (int+ axis delta)))
                  (int- clr (int- (int- axis delta) (int- (box-height z) down0)))))
               (if (display?) (int* 3 thick) thick))))
        (def up (first shifts))
        (def down (rest shifts))
        (def v
          (%vbox (box-width x) (int+ (box-depth z) down) (int+ up (box-height x))
            (if (int= thick 0)
                (list x (kern-node (int- (int- up (box-depth x)) (int- (box-height z) down))) z)
                (list x (kern-node (int- (int- up (box-depth x)) (int+ axis delta))) (%fraction-rule thick)
                      (kern-node (int- (int- axis delta) (int- (box-height z) down))) z))))
        ((fn (_ high)
           (vset! 5
             (list (%natural t (list (%var-delimiter t (first (vref 4 q)) (size) high) v
                                     (%var-delimiter t (rest (vref 4 q)) (size) high))))
             q))
         (if (display?) (%sy t (size) 20) (%sy t (size) 21)))))

    ; An operator: larger in display style, centred on the axis, and with
    ; its limits above and below it when it takes them so.  The answer is
    ; its italic correction (tex.web 749-751).
    (def make-op
      (fn (_ q)
        (when (if (int= (vref 4 q) 0) (display?) #f) (vset! 4 1 q))
        (def limits? (int= (vref 4 q) 1))
        (def delta
          (if (int= (%type (vref 1 q)) 1)
              ((fn (_ got)
                 (if (null? got) 0
                     ((fn (_ f font)
                        (def c
                          ((fn (_ c)
                             (if (if (display?) (int= (tfm-tag font c) 2) #f)
                                 ((fn (_ y) (if (tfm-char? font y) (do (vset! 2 y (vref 1 q)) y) c)) (tfm-rem font c))
                                 c))
                           (rest got)))
                        (def delta (tfm-italic font c))
                        (def x (clean-box (vref 1 q) (cur)))
                        (when (if (%empty? (vref 3 q)) #f (not limits?)) (vset! 1 (int- (box-width x) delta) x))
                        (vset! 4 (int- (%half (int- (box-height x) (box-depth x))) (%axis t (size))) x)
                        (vset! 0 2 (vref 1 q))
                        (vset! 1 x (vref 1 q))
                        delta)
                      (first got) (%font t (first got)))))
               (%fetch t (vref 1 q) (size)))
              0))
        (when limits?
          ((fn (_ x0 y0 z0)
             (def w ((fn (_ a b) (if (int< a b) b a)) ((fn (_ a b) (if (int< a b) b a)) (box-width y0) (box-width x0)) (box-width z0)))
             (def x (%rebox t x0 w))
             (def y (%rebox t y0 w))
             (def z (%rebox t z0 w))
             (vset! 4 (%half delta) x)
             (vset! 4 (int- 0 (%half delta)) z)
             (def sp (fn (_ n) (%ex t (size) n)))
             (def top
               (if (%empty? (vref 2 q)) ()
                   ((fn (_ up) (list up (int+ (int+ (int+ (sp 13) (box-height x)) (box-depth x)) up)))
                    ((fn (_ up) (if (int< up (sp 9)) (sp 9) up)) (int- (sp 11) (box-depth x))))))
             (def bottom
               (if (%empty? (vref 3 q)) ()
                   ((fn (_ down) (list down (int+ (int+ (int+ (sp 13) (box-height z)) (box-depth z)) down)))
                    ((fn (_ down) (if (int< down (sp 10)) (sp 10) down)) (int- (sp 12) (box-height z))))))
             (vset! 5
               (list (%vbox w (int+ (box-depth y) (if (null? bottom) 0 (first (rest bottom))))
                            (int+ (box-height y) (if (null? top) 0 (first (rest top))))
                       (List append
                         (if (null? top) () (list (kern-node (sp 13)) x (kern-node (first top))))
                         (pair y (if (null? bottom) () (list (kern-node (first bottom)) z (kern-node (sp 13))))))))
               q))
           (clean-box (vref 2 q) (%sup-style (cur))) (clean-box (vref 1 q) (cur))
           (clean-box (vref 3 q) (%sub-style (cur)))))
        delta))

    ; An ordinary character and the one after it, of the same family, are
    ; a word of a text font: its ligatures and kerns are theirs.  The
    ; answer is the rest of the list, which a kern may now begin (tex.web
    ; 752, 753).
    (def make-ord
      (fn (self q after)
        (match
          ((not (if (%empty? (vref 3 q)) (if (%empty? (vref 2 q)) (int= (%type (vref 1 q)) 1) #f) #f)) after)
          ((null? after) after)
          (#t
            ((fn (_ p)
               (match
                 ((not (if (int< (node-kind p) n-ord) #f (int< (node-kind p) n-inner))) after)
                 ((not (int= (%type (vref 1 p)) 1)) after)
                 ((not (int= (vref 1 (vref 1 p)) (vref 1 (vref 1 q)))) after)
                 (#t
                   (do (vset! 0 4 (vref 1 q))
                       ((fn (_ got)
                          (if (null? got) after
                              ((fn (_ step)
                                 (match
                                   ((null? step) after)
                                   ((eq? (first step) (lit kern)) (pair (kern-node (rest step)) after))
                                   ((int= (first (rest step)) 0)
                                     (do (vset! 2 (rest (rest step)) (vref 1 q))
                                         (field-copy! (vref 2 q) (vref 2 p))
                                         (field-copy! (vref 3 q) (vref 3 p))
                                         (vset! 0 1 (vref 1 q))
                                         (self q (rest after))))
                                   (#t (tex-missing t "every kind of ligature step"))))
                               (tfm-lig-kern (%font t (first got)) (rest got) (vref 2 (vref 1 p))))))
                        (%fetch t (vref 1 q) (size)))))))
             (first after))))))

    ; The scripts of Q are attached to its nodes, the superscript DELTA
    ; right of the subscript (tex.web 756-759).
    (def make-scripts
      (fn (_ q delta)
        (def p (vref 5 q))
        (def char? (if (null? p) #f (int= (node-kind (first p)) n-char)))
        (def script-size (if (int< (cur) 4) 16 32))
        (def z (if char? () (%natural t p)))
        (def up0 (if char? 0 (int- (box-height z) (%sy t script-size 18))))
        (def down0 (if char? 0 (int+ (box-depth z) (%sy t script-size 19))))
        (def xh (%abs (%x-height t (size))))
        (def space (dimen-par t d-script-space))
        (def most (fn (_ a b) (if (int< a b) b a)))
        (def x
          (match
            ((%empty? (vref 2 q))
              ((fn (_ x)
                 (vset! 1 (int+ (box-width x) space) x)
                 (vset! 4 (most (most down0 (%sy t (size) 16)) (int- (box-height x) (int/ (int* xh 4) 5))) x)
                 x)
               (clean-box (vref 3 q) (%sub-style (cur)))))
            (#t
              ((fn (_ x)
                 (vset! 1 (int+ (box-width x) space) x)
                 ((fn (_ up)
                    (match
                      ((%empty? (vref 3 q)) (do (vset! 4 (int- 0 up) x) x))
                      (#t
                        ((fn (_ y)
                           (vset! 1 (int+ (box-width y) space) y)
                           ((fn (_ down)
                              ((fn (_ clr)
                                 ((fn (_ shifts)
                                    (vset! 4 delta x)
                                    ((fn (_ v) (vset! 4 (rest shifts) v) v)
                                     (%vnatural t
                                       (list x
                                             (kern-node (int- (int- (first shifts) (box-depth x))
                                                              (int- (box-height y) (rest shifts))))
                                             y))))
                                  (if (int< 0 clr)
                                      ((fn (_ down)
                                         ((fn (_ c2) (if (int< 0 c2) (pair (int+ up c2) (int- down c2)) (pair up down)))
                                          (int- (int/ (int* xh 4) 5) (int- up (box-depth x)))))
                                       (int+ down clr))
                                      (pair up down))))
                               (int- (int* 4 (%rule t (size)))
                                     (int- (int- up (box-depth x)) (int- (box-height y) down)))))
                            (most down0 (%sy t (size) 17))))
                         (clean-box (vref 3 q) (%sub-style (cur)))))))
                  (most (most up0 (match ((int= 1 (int% (cur) 2)) (%sy t (size) 15))
                                         ((display?) (%sy t (size) 13))
                                         (#t (%sy t (size) 14))))
                        (int+ (box-depth x) (int/ xh 4)))))
               (clean-box (vref 2 q) (%sup-style (cur)))))))
        (vset! 5 (List append p (list x)) q)))

    ; The nucleus of Q becomes its nodes, and its scripts are attached;
    ; DELTA is an operator's italic correction (tex.web 754, 755).
    (def finish
      (fn (_ q delta)
        (def nucleus (vref 1 q))
        (def kind (%type nucleus))
        ; (NODES . DELTA)
        (def made
          (match
            ((if (int= kind 1) #t (int= kind 4))
              ((fn (_ got)
                 (if (null? got) (pair () delta)
                     ((fn (_ italic)
                        (if (if (%empty? (vref 3 q)) (not (int= italic 0)) #f)
                            (pair (list (char-node (first got) (rest got)) (kern-node italic)) 0)
                            (pair (list (char-node (first got) (rest got))) italic)))
                      (if (if (int= kind 4) (not (int= 0 (font-param t (first got) 2))) #f) 0
                          (tfm-italic (%font t (first got)) (rest got))))))
               (%fetch t nucleus (size))))
            ((int= kind 2) (pair (list (vref 1 nucleus)) delta))
            ((int= kind 3) (pair (list (%natural t (mlist-to-hlist t (vref 1 nucleus) (cur) #f))) delta))
            (#t (pair () delta))))
        (vset! 5 (first made) q)
        (unless (if (%empty? (vref 3 q)) (%empty? (vref 2 q)) #f) (make-scripts q (rest made)))))

    ; The height and depth of Q's nodes count toward what \left and
    ; \right must reach.
    (def measure!
      (fn (_ q)
        ((fn (_ z)
           (when (int< (vref 1 s) (box-height z)) (vset! 1 (box-height z) s))
           (when (int< (vref 2 s) (box-depth z)) (vset! 2 (box-depth z) s)))
         (%natural t (vref 5 q)))))

    ; --- the first pass (tex.web 727-733) ---
    ; R is the noad before, nil at the list's start, where a binary
    ; operation is an ordinary symbol as it is after an operator.
    (def bin-before? (fn (_ r) (if (null? r) #f (int= (node-kind r) n-bin))))
    (def first-pass
      (fn (self l r out)
        (match
          ((null? l) (do (when (bin-before? r) (vset! 0 n-ord r)) (List reverse out)))
          (#t
            ((fn (_ q kind)
               (match
                 ((int= kind n-style) (do (vset! 0 (vref 1 q) s) (self (rest l) r (pair q out))))
                 ((int= kind n-choice)
                   (self (List append (vref (int+ 1 (int/ (cur) 2)) q) (rest l)) r (pair (style-node (cur)) out)))
                 ((int= kind n-rule)
                   (do (when (int< (vref 1 s) (box-height q)) (vset! 1 (box-height q) s))
                       (when (int< (vref 2 s) (box-depth q)) (vset! 2 (box-depth q) s))
                       (self (rest l) r (pair q out))))
                 ((int= kind n-glue)
                   (match
                     ((int= (vref 2 q) mu-glue)
                       (self (rest l) r (pair (glue-node (%math-glue (vref 1 q) (%mu t (cur)))) out)))
                     ; After \nonscript in a script, glue or a kern is
                     ; left out (tex.web 732).
                     ((int= (vref 2 q) cond-math-glue)
                       (self (if (if (int= 0 (size)) #f
                                     (if (null? (rest l)) #f
                                         ((fn (_ k) (if (int= k n-glue) #t (int= k n-kern))) (node-kind (first (rest l))))))
                                 (rest (rest l)) (rest l))
                             r (pair (glue-node (vref 1 q)) out)))
                     (#t (self (rest l) r (pair q out)))))
                 ((int= kind n-kern)
                   (self (rest l) r
                         (pair (if (int= (vref 2 q) mu-glue) (Vector of n-kern (%mu-mult (vref 1 q) (%mu t (cur))) 1) q) out)))
                 ((int< kind n-style) (self (rest l) r (pair q out)))
                 (#t
                   (do
                     ; A binary operation is one only between two things
                     ; it can join (tex.web 728, 729).
                     (when (int= kind n-bin)
                       (when (if (null? r) #t
                                 ((fn (_ k) (if (int= k n-bin) #t (if (int= k n-op) #t (if (int= k n-rel) #t
                                              (if (int= k n-open) #t (if (int= k n-punct) #t (int= k n-left)))))))
                                  (node-kind r)))
                         (vset! 0 n-ord q)))
                     (when (if (int= kind n-rel) #t (if (int= kind n-close) #t (if (int= kind n-punct) #t (int= kind n-right))))
                       (when (bin-before? r) (vset! 0 n-ord r)))
                     ((fn (_ kind)
                        (match
                          ((if (int= kind n-left) #t (int= kind n-right)) (self (rest l) q (pair q out)))
                          ((int= kind n-fraction) (do (make-fraction q) (measure! q) (self (rest l) q (pair q out))))
                          ((int= kind n-op)
                            ((fn (_ delta)
                               (unless (int= (vref 4 q) 1) (finish q delta))
                               (measure! q)
                               (self (rest l) q (pair q out)))
                             (make-op q)))
                          ((int= kind n-ord)
                            ((fn (_ after) (finish q 0) (measure! q) (self after q (pair q out))) (make-ord q (rest l))))
                          (#t
                            (do (match ((int= kind n-radical) (make-radical q))
                                       ((int= kind n-over) (make-over q))
                                       ((int= kind n-under) (make-under q))
                                       ((int= kind n-accent) (make-accent q))
                                       ((int= kind n-vcenter) (make-vcenter q))
                                       (#t ()))
                                (finish q 0)
                                (measure! q)
                                (self (rest l) q (pair q out))))))
                      (node-kind q))))))
             (first l) (node-kind (first l)))))))

    (def items (first-pass mlist () ()))

    ; --- the second pass (tex.web 760-767) ---
    (vset! 0 style s)
    ; \left and \right reach as far from the axis as the tallest noad
    ; does, less what \delimiterfactor and \delimitershortfall allow
    ; (tex.web 762).
    (def make-left-right
      (fn (_ q)
        ((fn (_ size)
           ((fn (_ delta2)
              ((fn (_ delta1)
                 ((fn (_ a b)
                    (vset! 5 (list (%var-delimiter t (vref 4 q) size (if (int< a b) b a))) q))
                  (int* (int/ delta1 500) (int-par t i-delimiter-factor))
                  (int- (int+ delta1 delta1) (dimen-par t d-delimiter-shortfall))))
               ((fn (_ d1) (if (int< d1 delta2) delta2 d1)) (int- (int+ (vref 1 s) (vref 2 s)) delta2))))
            (int+ (vref 2 s) (%axis t size))))
         (%size style))))
    ((fn (self l r-type out)
       (match
         ((null? l) (List reverse out))
         (#t
           ((fn (_ q kind)
              (match
                ((int= kind n-style) (do (vset! 0 (vref 1 q) s) (self (rest l) r-type out)))
                ((int< kind n-style) (self (rest l) r-type (pair q out)))
                (#t
                  ((fn (_ kt)
                     ; The space between this noad and the last.
                     (def spaced
                       (if (int< r-type 0) out
                           ((fn (_ code)
                              ((fn (_ which)
                                 (if (int< which 0) out
                                     (pair (glue-node (%math-glue (cell-value (vref which (tx t t-mu-glues))) (%mu t (cur)))) out)))
                               (match ((int= code 0) -1)
                                      ((int= code 2) 0)
                                      ((not (int< (cur) 4)) -1)
                                      ((int= code 1) 0)
                                      ((int= code 3) 1)
                                      (#t 2))))
                            (vref (int- kt n-ord) (vref (int- r-type n-ord) %spacing)))))
                     (def with ((fn (add p o) (if (null? p) o (add (rest p) (pair (first p) o)))) (vref 5 q) spaced))
                     (def pen
                       (match ((int= kind n-bin) (int-par t i-bin-op-penalty))
                              ((int= kind n-rel) (int-par t i-rel-penalty))
                              (#t 10000)))
                     (self (rest l) kt
                           (if (if penalties? (if (null? (rest l)) #f (int< pen 10000)) #f)
                               ((fn (_ next) (if (if (int= next n-penalty) #t (int= next n-rel)) with (pair (penalty-node pen) with)))
                                (node-kind (first (rest l))))
                               with)))
                   (match ((if (int= kind n-op) #t (if (int= kind n-open) #t (if (int= kind n-close) #t
                              (if (int= kind n-punct) #t (if (int= kind n-inner) #t (if (int= kind n-bin) #t (int= kind n-rel)))))))
                            kind)
                          ((int= kind n-fraction) n-inner)
                          ((int= kind n-left) (do (make-left-right q) n-open))
                          ((int= kind n-right) (do (make-left-right q) n-close))
                          (#t n-ord))))))
            (first l) (node-kind (first l))))))
     items -1 ())))

(provide tex/math math-to-hlist noad-make field-make field-copy! fraction-make style-node choice-node null-delimiter
         math-default mu-glue cond-math-glue n-style n-choice n-ord n-op n-bin n-rel n-open n-close n-punct n-inner
         n-radical n-fraction n-under n-over n-accent n-vcenter n-left n-right)
