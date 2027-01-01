; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/par.x -- a paragraph broken into lines
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; TeX breaks a paragraph into lines all at once, choosing the breaks that
; make the whole of it least bad (tex.web parts 38 and 39).  A break may
; come at glue that follows something solid, at a kern glue follows, at a
; penalty, and at a discretionary.  The list is walked once, and at each
; such place every line that could end there is weighed: one from each of
; the breaks still active, those a line can still reach from.  A line's
; badness is how far its glue must stretch or shrink, its demerits come of
; that and the penalty at its end, and a break is kept with the fewest
; demerits any way of reaching it has.
;
; TeX keeps the active breaks in a list with the widths between them; here
; each active break has what a line from it measured before the list was
; begun, so that adding what the walk has summed since gives the line.
; The sums are of whole numbers and come to the same.
;
; A width is a vector of six: the natural width, the stretch of each order
; of infinity, and the shrink.
;
; A paragraph is tried without hyphenation, with \pretolerance; then with
; \tolerance; then with \emergencystretch.  Before the second try its
; words are hyphenated, which tex/hyph does: TeX hyphenates each word as
; the try reaches it, and the paragraph that comes of it is the same.
(module tex/par)

(import tex/vec vref vset!)
(import tex/state
  dimen-par glue-par spec-width spec-stretch spec-shrink spec-stretch-order spec-shrink-order
  t-par-shape i-pretolerance i-line-penalty i-hyphen-penalty i-ex-hyphen-penalty i-club-penalty
  i-broken-penalty i-inter-line-penalty i-double-hyphen-demerits i-final-hyphen-demerits
  i-adj-demerits i-looseness d-hsize d-hang-indent d-emergency-stretch g-left-skip g-right-skip
  g-par-fill-skip t-fonts tx cell-value tex-error i-tolerance i-hang-after int-par)
(import tex/tfm tfm-width)
(import tex/hyph hyphenate)
(import tex/box n-rule n-special n-ligature n-glue n-kern n-char n-penalty n-disc n-math node-kind glue-node
        penalty-node disc-node badness hpack box-migrate)
(import x/core/doors int+ int- int* int< int=)

; More demerits than any paragraph has (tex.web 833).
(def %awful-bad 1073741823)
; A line number past every line's.
(def %no-line 1073741823)

; The kinds of fit a line has, from its glue stretched most to shrunk
; (tex.web 817).
(def %very-loose 0) (def %loose 1) (def %decent 2) (def %tight 3)

(def %abs (fn (_ n) (if (int< n 0) (int- 0 n) n)))

; The width of NODE, one of those a discretionary can hold.
(def %width
  (fn (_ t node)
    ((fn (_ kind)
       (if (if (int= kind n-char) #t (int= kind n-ligature))
           (tfm-width ((tx t t-fonts) get (vref 1 node)) (vref 2 node))
           (vref 1 node)))
     (node-kind node))))
(def %widths (fn (_ t l) ((fn (self l w) (if (null? l) w (self (rest l) (int+ w (%width t (first l)))))) l 0)))

; Glue in a paragraph may not shrink without limit, or every line would
; fit (tex.web 825).
(def %check-shrinkage
  (fn (_ t g)
    (unless (int= 0 (spec-shrink-order g))
      (unless (int= 0 (spec-shrink g)) (tex-error t "Infinite glue shrinkage found in a paragraph")))))

; The shape of the paragraph: (LAST-SPECIAL . LINE), LINE a function of a
; line's number giving its (INDENT . WIDTH), and LAST-SPECIAL the last
; line that is not as all those after it are (tex.web 847-849).
(def %shape
  (fn (_ t)
    (def shape (cell-value (tx t t-par-shape)))
    (def hsize (dimen-par t d-hsize))
    (def hang (dimen-par t d-hang-indent))
    (def after (int-par t i-hang-after))
    (def plain (pair 0 hsize))
    (def hung (pair (if (int< hang 0) 0 hang) (int- hsize (%abs hang))))
    (match
      ((not (null? shape))
        ((fn (_ count)
           (pair (int- count 1)
                 (fn (_ l)
                   ((fn (self s k) (if (if (int= k 1) #t (null? (rest s))) (first s) (self (rest s) (int- k 1))))
                    shape l))))
         ((fn (self s k) (if (null? s) k (self (rest s) (int+ k 1)))) shape 0)))
      ((int= hang 0) (pair 0 (fn (_ l) plain)))
      ((int< after 0) (pair (%abs after) (fn (_ l) (if (int< (%abs after) l) plain hung))))
      (#t (pair after (fn (_ l) (if (int< after l) hung plain)))))))

; The paragraph whose nodes are ALL, first node first, is broken into
; lines, as line-break says.  HYPHENATED? when its words have been
; hyphenated: the tries then begin with the second.
(def %lines
  (fn (again t all widow prev-graf hyph line! hyphenated?)
    (def n ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) all 0))
    (def v (Vector make n ()))
    ((fn (self l k) (unless (null? l) (do (vset! k (first l) v) (self (rest l) (int+ k 1))))) all 0)
    (def left (glue-par t g-left-skip))
    (def right (glue-par t g-right-skip))
    (%check-shrinkage t left)
    (%check-shrinkage t right)
    ; What every line has: \leftskip and \rightskip.
    (def background (Vector make 6 0))
    (def add-glue!
      (fn (_ to g)
        (vset! 0 (int+ (vref 0 to) (spec-width g)) to)
        ((fn (_ k) (vset! k (int+ (vref k to) (spec-stretch g)) to)) (int+ 1 (spec-stretch-order g)))
        (vset! 5 (int+ (vref 5 to) (spec-shrink g)) to)))
    (add-glue! background left)
    (add-glue! background right)
    (def shape (%shape t))
    (def last-special (first shape))
    (def line-shape (rest shape))
    (def looseness (int-par t i-looseness))
    ; From this line on every line is as wide as the next.
    (def easy-line (if (int= looseness 0) last-special %no-line))
    (def line-penalty (int-par t i-line-penalty))
    (def adj-demerits (int-par t i-adj-demerits))

    ; One try at the whole paragraph, a line no worse than THRESHOLD: the
    ; active break that ends it best, or nil when no way through was found.
    ; On the last try, FINAL?, a way is found whatever it costs.
    (def pass
      (fn (_ threshold final?)
        ; What the walk has summed.
        (def sum (Vector make 6 0))
        ; An active break is (HYPHENATED? FITNESS LINE DEMERITS PASSIVE
        ; BEFORE): the line that begins at it, the demerits to it, the
        ; breaks that led to it, (PLACE . EARLIER), and what a line from it
        ; measured before the walk began.
        (def active (Vector of (list (Vector of 0 %decent (int+ prev-graf 1) 0 () background))))

        ; A break at node I, N for the paragraph's end, is tried against
        ; every active break (tex.web 829).  PI is its penalty and KIND 1
        ; at a discretionary, whose text before the break is DISC-WIDTH
        ; wide and already in the sum.
        (def try-break
          (fn (_ penalty kind i disc-width)
            (def pi (if (int< penalty -9999) -10000 penalty))
            (def minimal (Vector make 4 %awful-bad))
            (def place (Vector make 4 ()))
            (def place-line (Vector make 4 0))
            (def minimum (Vector of %awful-bad))
            (def break-width (Vector of ()))
            ; What a line that begins at this break measures here: the
            ; background, less the glue, penalties and kerns that follow
            ; the break and are dropped from the head of a line; at a
            ; discretionary, with what it puts after the break in place of
            ; what stands there unbroken (tex.web 837-844).
            (def break-width!
              (fn (_)
                (def bw (Vector build 6 (fn (_ k) (vref k background))))
                (def sub! (fn (_ k x) (vset! k (int- (vref k bw) x) bw)))
                (def from
                  (if (if (int= kind 1) (int< i n) #f)
                      ((fn (_ disc)
                         (sub! 0 (%widths t (vref 3 disc)))
                         (sub! 0 (int- 0 (int+ (%widths t (vref 2 disc)) disc-width)))
                         (if (null? (vref 2 disc)) (int+ i 1) n))
                       (vref i v))
                      i))
                ((fn (self s)
                   (when (int< s n)
                     ((fn (_ node kind)
                        (match
                          ((int= kind n-glue)
                            ((fn (_ g)
                               (sub! 0 (spec-width g))
                               (sub! (int+ 1 (spec-stretch-order g)) (spec-stretch g))
                               (sub! 5 (spec-shrink g))
                               (self (int+ s 1)))
                             (vref 1 node)))
                          ((int= kind n-penalty) (self (int+ s 1)))
                          ((if (int= kind n-math) #t (if (int= kind n-kern) (int= (vref 2 node) 1) #f))
                            (do (sub! 0 (vref 1 node)) (self (int+ s 1))))
                          (#t ())))
                      (vref s v) (node-kind (vref s v)))))
                 from)
                (vset! 0 bw break-width)))
            ; The breaks found feasible for the lines just weighed become
            ; active, the best of each fitness that is near enough the
            ; best of all, ahead of OUT (tex.web 836, 845).
            (def flush
              (fn (_ out)
                (when (null? (vref 0 break-width)) (break-width!))
                (def before (Vector build 6 (fn (_ k) (int- (vref k (vref 0 break-width)) (vref k sum)))))
                (def limit
                  ((fn (_ a m) (if (int< a (int- %awful-bad m)) (int+ m a) (int- %awful-bad 1)))
                   (%abs adj-demerits) (vref 0 minimum)))
                (vset! 0 %awful-bad minimum)
                ((fn (self fit out)
                   (match ((int< %tight fit) out)
                          (#t ((fn (_ d)
                                 (vset! fit %awful-bad minimal)
                                 (self (int+ fit 1)
                                       (if (int< limit d) out
                                           (pair (Vector of kind fit (int+ (vref fit place-line) 1) d
                                                            (pair i (vref fit place)) before)
                                                 out))))
                               (vref fit minimal)))))
                 %very-loose out)))
            ; A line from the active break R to here, WIDTH wide and
            ; numbered L, is weighed (tex.web 851-855).  R is dropped when
            ; the line is too long for any later break to do better, or
            ; the break here is forced; the line is kept as a way here when
            ; it is no worse than the threshold.
            (def weigh
              (fn (_ self in r l out old-l width)
                (def cur (fn (_ k) (int+ (vref k (vref 5 r)) (vref k sum))))
                (def shortfall (int- width (cur 0)))
                ; (BADNESS . FITNESS)
                (def fit
                  (match
                    ((int< 0 shortfall)
                      (match ((not (if (int= 0 (cur 2)) (if (int= 0 (cur 3)) (int= 0 (cur 4)) #f) #f)) (pair 0 %decent))
                             ((if (int< 7230584 shortfall) (int< (cur 1) 1663497) #f) (pair 10000 %very-loose))
                             (#t ((fn (_ b) (pair b (match ((int< 99 b) %very-loose) ((int< 12 b) %loose) (#t %decent))))
                                  (badness shortfall (cur 1))))))
                    (#t ((fn (_ b) (pair b (if (int< 12 b) %tight %decent)))
                         (if (int< (cur 5) (int- 0 shortfall)) 10001 (badness (int- 0 shortfall) (cur 5)))))))
                (def b (first fit))
                (def last? (if (int< 10000 b) #t (int= pi -10000)))
                ; On the last try the only break left is not let go with
                ; nothing to take its place.
                (def forced?
                  (if last?
                      (if final? (if (int= (vref 0 minimum) %awful-bad) (if (null? (rest in)) (null? out) #f) #f) #f)
                      #f))
                (when (if forced? #t (not (int< threshold b)))
                  ((fn (_ d)
                     (unless (int< (vref (rest fit) minimal) d)
                       (do (vset! (rest fit) d minimal)
                           (vset! (rest fit) (vref 4 r) place)
                           (vset! (rest fit) l place-line)
                           (when (int< d (vref 0 minimum)) (vset! 0 d minimum)))))
                   (int+ (vref 3 r)
                     (if forced? 0
                         ((fn (_ d)
                            (int+ (int+ (int+ (if (int< 9999 (%abs d)) 100000000 (int* d d))
                                              (match ((int< 0 pi) (int* pi pi))
                                                     ((if (int< pi 0) (int< -10000 pi) #f) (int- 0 (int* pi pi)))
                                                     (#t 0)))
                                        (if (if (int= kind 1) (int= (vref 0 r) 1) #f)
                                            (int-par t (if (int< i n) i-double-hyphen-demerits i-final-hyphen-demerits))
                                            0))
                                  (if (int< 1 (%abs (int- (rest fit) (vref 1 r)))) adj-demerits 0)))
                          (int+ line-penalty b))))))
                (self (rest in) (if last? out (pair r out)) old-l width)))
            (def walk
              (fn (self in out old-l width)
                (match
                  ((null? in)
                    (vset! 0 (List reverse (if (int< (vref 0 minimum) %awful-bad) (flush out) out)) active))
                  (#t
                    ((fn (_ r l)
                       (match
                         ; The lines of one number have all been weighed.
                         ((int< old-l l)
                           ((fn (_ out)
                              (if (int< easy-line l) (weigh self in r l out (int- %no-line 1) (rest (line-shape l)))
                                  (weigh self in r l out l (rest (line-shape l)))))
                            (if (if (int< (vref 0 minimum) %awful-bad) (not (int= old-l easy-line)) #f) (flush out) out)))
                         (#t (weigh self in r l out old-l width))))
                     (first in) (vref 2 (first in)))))))
            ; A penalty of 10000 forbids the break, and one of -10000 forces it.
            (unless (int< 9999 pi) (walk (vref 0 active) () 0 0))))

        (def add! (fn (_ k x) (vset! k (int+ (vref k sum) x) sum)))
        ; Inside a formula a line breaks only at a penalty or a
        ; discretionary (tex.web 866).
        (def formula (Vector of #f))
        ; Glue is a break when what is before it is solid: a character, a
        ; box, a rule, a discretionary, or a kern the font made.
        (def solid?
          (fn (_ node)
            ((fn (_ kind)
               (match ((int= kind n-char) #t) ((int< kind n-math) #t) ((int= kind n-kern) (not (int= (vref 2 node) 1)))
                      (#t #f)))
             (node-kind node))))
        ((fn (self i prev)
           (when (if (int< i n) (not (null? (vref 0 active))) #f)
             ((fn (_ node kind)
                (match
                  ((if (int= kind n-char) #t (int= kind n-ligature)) (add! 0 (%width t node)))
                  ((int= kind n-glue)
                    (do (when (if (vref 0 formula) #f (solid? (vref prev v))) (try-break 0 0 i 0))
                        (%check-shrinkage t (vref 1 node))
                        (add-glue! sum (vref 1 node))))
                  ((int= kind n-kern)
                    (do (when (if (vref 0 formula) #f (if (int= (vref 2 node) 1) (int= (node-kind (vref (int+ i 1) v)) n-glue) #f))
                          (try-break 0 0 i 0))
                        (add! 0 (vref 1 node))))
                  ((int= kind n-disc)
                    (do ((fn (_ pre)
                           (if (null? pre) (try-break (int-par t i-ex-hyphen-penalty) 1 i 0)
                               ((fn (_ w) (add! 0 w) (try-break (int-par t i-hyphen-penalty) 1 i w) (add! 0 (int- 0 w)))
                                (%widths t pre))))
                         (vref 1 node))
                        (add! 0 (%widths t (vref 3 node)))))
                  ; A formula's end is a break when glue follows it.
                  ((int= kind n-math)
                    (do (vset! 0 (int= (vref 2 node) 0) formula)
                        (when (if (vref 0 formula) #f (int= (node-kind (vref (int+ i 1) v)) n-glue)) (try-break 0 0 i 0))
                        (add! 0 (vref 1 node))))
                  ((int= kind n-penalty) (try-break (vref 1 node) 0 i 0))
                  ; An insertion, a mark, \vadjust and \special take no room.
                  ((if (int< 2 kind) (if (int< kind 6) #t (int= kind n-special)) #f) ())
                  (#t (add! 0 (vref 1 node))))
                (self (int+ i 1) i))
              (vref i v) (node-kind (vref i v)))))
         0 0)
        ; The end of the paragraph is a break (tex.web 873-875): the active
        ; break with the fewest demerits ends it, or with \looseness, the
        ; one whose lines are nearest in number to those asked for.
        (unless (null? (vref 0 active)) (try-break -10000 1 n 0))
        (if (null? (vref 0 active)) ()
                ((fn (_ best)
                   (if (int= looseness 0) best
                       ((fn (self l best actual fewest)
                          (if (null? l) (if (if final? #t (int= actual looseness)) best ())
                              ((fn (_ r diff)
                                 (match
                                   ((if (if (int< diff actual) (not (int< diff looseness)) #f) #t
                                        (if (int< actual diff) (not (int< looseness diff)) #f))
                                     (self (rest l) r diff (vref 3 r)))
                                   ((if (int= diff actual) (int< (vref 3 r) fewest) #f) (self (rest l) r actual (vref 3 r)))
                                   (#t (self (rest l) best actual fewest))))
                               (first l) (int- (vref 2 (first l)) (vref 2 best)))))
                        (vref 0 active) best 0 (vref 3 best))))
                 ((fn (self l best)
                    (match ((null? l) best)
                           ((int< (vref 3 (first l)) (vref 3 best)) (self (rest l) (first l)))
                           (#t (self (rest l) best))))
                  (rest (vref 0 active)) (first (vref 0 active)))))))

    (def tolerance (int-par t i-tolerance))
    (def emergency (dimen-par t d-emergency-stretch))
    ; The first try is left out when \pretolerance is negative.
    (def first? (if hyphenated? #f (not (int< (int-par t i-pretolerance) 0))))
    ; The break that ends the paragraph best, or nil when the second try
    ; is due and the words are not yet hyphenated.
    (def best
      ((fn (self threshold second? final?)
         (if (if second? (not hyphenated?) #f) ()
             ((fn (_ best)
                (match ((not (null? best)) best)
                       ((not second?) (self tolerance #t (not (int< 0 emergency))))
                       (#t (do (vset! 1 (int+ (vref 1 background) emergency) background) (self threshold #t #t)))))
              (pass (if (int< 10000 threshold) 10000 threshold) final?))))
       (if first? (int-par t i-pretolerance) tolerance)
       (not first?)
       (if first? #f (not (int< 0 emergency)))))
    (if (null? best)
        (again t (hyphenate t all (first hyph) (first (rest hyph)) (first (rest (rest hyph))))
               widow prev-graf hyph line! #t)
        (%break t v n best widow prev-graf line! left right line-shape))))

; The lines of a paragraph whose N nodes are V, when BEST is the break
; that ends it (tex.web 877-890).  LEFT and RIGHT are \leftskip and
; \rightskip, and LINE-SHAPE gives a line's (INDENT . WIDTH).
(def %break
  (fn (_ t v n best widow prev-graf line! left right line-shape)
    (def best-line (vref 2 best))
    (def right-glue (fn (_) (glue-node right)))
    ; Nodes FROM up to TO of the paragraph, ahead of TAIL.
    (def slice (fn (_ from to tail) ((fn (self k l) (if (int< k from) l (self (int- k 1) (pair (vref k v) l)))) (int- to 1) tail)))
    ; Where the line after a break at B begins: the glue, penalties and
    ; kerns after the break are dropped, up to the next break, NEXT.
    (def prune
      (fn (self k next)
        (if (int= k next) k
            ((fn (_ kind)
               (match ((int= kind n-glue) (self (int+ k 1) next))
                      ((int= kind n-penalty) (self (int+ k 1) next))
                      ((int= kind n-math) (self (int+ k 1) next))
                      ((if (int= kind n-kern) (int= (vref 2 (vref k v)) 1) #f) (self (int+ k 1) next))
                      (#t k)))
             (node-kind (vref k v))))))
    ((fn (self breaks start carry line)
       (def b (first breaks))
       (def q (if (int< b n) (vref b v) ()))
       (def kind (if (null? q) -1 (node-kind q)))
       ; What ends the line: glue broken at becomes \rightskip, a
       ; discretionary leaves what it puts before the break, and a kern
       ; broken at takes no room.
       (def ending
         (match ((null? q) (list (right-glue)))
                ((int= kind n-glue) (list (right-glue)))
                ((int= kind n-disc) (pair (disc-node () () ()) (List append (vref 1 q) (list (right-glue)))))
                ((int= kind n-kern) (list (Vector of n-kern 0 (vref 2 q)) (right-glue)))
                ((int= kind n-math) (list (Vector of n-math 0 (vref 2 q)) (right-glue)))
                (#t (list q (right-glue)))))
       (def after (if (int= kind n-disc) (vref 2 q) ()))
       (def nodes
         ((fn (_ l)
            (if (if (int= 0 (spec-width left)) (if (int= 0 (spec-stretch left)) (int= 0 (spec-shrink left)) #f) #f) l
                (pair (glue-node left) l)))
          (List append carry (slice start b ending))))
       ; Insertions, marks and the material of \vadjust leave the line
       ; and follow it (tex.web 889).
       (def moved (box-migrate nodes))
       (def box (hpack t (first moved) (rest (line-shape line)) #t))
       (vset! 4 (first (line-shape line)) box)
       (line! box (rest moved)
         (if (int= (int+ line 1) best-line) 0
             (int+ (int+ (int+ (int-par t i-inter-line-penalty)
                               (if (int= line (int+ prev-graf 1)) (int-par t i-club-penalty) 0))
                         (if (int= (int+ line 2) best-line) widow 0))
                   (if (int= kind n-disc) (int-par t i-broken-penalty) 0))))
       (unless (null? (rest breaks))
         (self (rest breaks) (if (null? after) (prune (int+ b 1) (first (rest breaks))) (int+ b 1)) after (int+ line 1))))
     ((fn (self p l) (if (null? p) l (self (rest p) (pair (first p) l)))) (vref 4 best) ())
     0 () (int+ prev-graf 1))
    (int- best-line 1)))

; The paragraph whose nodes are RECENT, most recent first and not empty,
; is broken into lines.  Each line is given to LINE! as its box, what
; left the line to follow it, and the
; penalty that follows it, 0 for none; WIDOW is the penalty added before
; the paragraph's last line, and PREV-GRAF the lines before its first.
; HYPH is what the paragraph is hyphenated by, (LANGUAGE LEFT RIGHT).
; The answer is the number of the paragraph's last line.
(def line-break
  (fn (_ t recent widow prev-graf hyph line!)
    ; The list ends with glue no line breaks at and \parfillskip: glue at
    ; the end of the paragraph is left out (tex.web 816).
    (%lines t
      (List reverse
        (pair (glue-node (glue-par t g-par-fill-skip))
              (pair (penalty-node 10000)
                    (if (int= (node-kind (first recent)) n-glue) (rest recent) recent))))
      widow prev-graf hyph line! #f)))

(provide tex/par line-break)
