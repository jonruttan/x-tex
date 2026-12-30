; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/page.x -- the page builder
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; What is put on the outermost vertical list waits there, and from time
; to time TeX moves it to the page being made (tex.web part 45).  A page
; begins with its first box or rule, the glue of \topskip ahead of it,
; and what comes before that is dropped.  As each node moves, the page's
; height, depth, stretch and shrink are kept, and each place the page may
; break, glue after something solid, a kern glue follows and a penalty,
; is given a cost: how bad the page's glue would be set at \vsize, and the
; penalty there.  The cheapest so far is remembered.  When a place costs
; more than can be, or a penalty forces a break, the page ends at the
; cheapest: what is before it becomes \box255, \vsize high, and what is
; after it goes back to wait.
;
; An insertion is material for a box of its own, a footnote's or a
; figure's, that goes with the page it is met on.  As it moves to the
; page the page's goal is made less by its height, times \count n over
; 1000, and by \skip n for the first one for box n.  One that does not
; fit, or would make box n higher than \dimen n, is split as a box is
; split, and what does not fit waits for the next page.  When the page
; ends, the insertions ahead of its break go into their boxes.
;
; A vertical list is split where it is cheapest to (tex.web part 44),
; which is how \vsplit takes the top of a box, and how an insertion is
; split.
;
; \box255 and the insertions' boxes are then the output routine's.  This
; module fills them and calls what it is given to do the rest.
(module tex/page)

(import tex/vec vref vset!)
(import tex/state
  t-counts t-dimen-regs t-skip-regs dimen-par glue-par spec-make spec-width spec-stretch
  spec-shrink spec-stretch-order spec-shrink-order t-boxes t-page i-output-penalty d-vsize
  d-max-depth g-top-skip t-marks d-split-max-depth g-split-top-skip i-holding-inserts t-ints
  t-nest tx cell-cmd cell-value tex-error define-global! int-par)
(import tex/arith x-over-n)
(import tex/box n-vlist n-glue n-kern n-penalty n-math n-ins n-mark node-kind glue-node penalty-node
        ins-node box-height box-depth box-list vpack badness)
(import x/core/doors int+ int- int* int< int= obj-same?)

; More than any page costs (tex.web 833), and what a page whose glue
; cannot be set at all costs (tex.web 974).
(def %awful-bad 1073741823)
(def %deplorable 100000)
; The greatest dimension there is.
(def %max-dimen 1073741823)

; What is known of the page being made, a vector.
(def %contents 0)   ; 0 for an empty page, 1 when it has insertions only, 2 with a box or rule
(def %nodes 1)      ; its nodes, most recent first
(def %so-far 2)     ; (GOAL TOTAL STRETCH FIL FILL FILLL SHRINK DEPTH)
(def %max-depth 3)  ; \maxdepth as it was when the page began
(def %best 4)       ; the nodes ahead of the cheapest break
(def %least 5)      ; what that break costs
(def %best-size 6)  ; the page's goal when it was found
(def %last-glue 7)  ; the glue last moved, or nil
(def %last-penalty 8)
(def %last-kern 9)
(def %insert-penalties 10)
(def %active 11)    ; whether the output routine is at work
(def %dead 12)      ; the output routines run since a page was shipped
(def %count 13)     ; how many nodes the page has
(def %classes 14)   ; the boxes the page has insertions for, a record each
(def %held 15)      ; the insertions held over from the page last ended

; An insertion class's record: its box's NUMBER, whether an insertion has
; been SPLIT? and no more fit, the HEIGHT its box will have, the insertion
; that was last when the cheapest break was found, BEST, and the LAST met,
; and of the one split, where and which: BROKEN-AT the nodes ahead of its
; break, nil for all of them, and BROKEN-INS the insertion.  QUEUE is the
; list its box is being given as the page ends (tex.web 981).
(def %r-number 0) (def %r-split? 1) (def %r-height 2) (def %r-best 3) (def %r-last 4)
(def %r-broken-at 5) (def %r-broken-ins 6) (def %r-queue 7)

(def page-make
  (fn (_) (Vector of 0 () (Vector of 0 0 0 0 0 0 0 0) 0 0 %awful-bad 0 () 0 0 0 #f 0 0 () ())))

(def %page (fn (_ t) (tx t t-page)))

; The outermost list, where what is to go on pages waits.
(def %bottom (fn (_ t) ((fn (self l) (if (null? (rest l)) (first l) (self (rest l)))) (tx t t-nest))))

; A page with nothing on it (tex.web 991).
(def %start!
  (fn (_ page)
    (vset! %contents 0 page)
    (vset! %nodes () page)
    (vset! %count 0 page)
    (vset! %classes () page)
    (vset! %last-glue () page)
    (vset! %last-penalty 0 page)
    (vset! %last-kern 0 page)
    (vset! 7 0 (vref %so-far page))
    (vset! %max-depth 0 page)))

(def %length (fn (_ l) ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) l 0)))
; The first K of L and the rest: (HEAD . TAIL).
(def %split-at
  (fn (_ l k)
    ((fn (self l k head) (if (if (int= k 0) #t (null? l)) (pair (List reverse head) l) (self (rest l) (int- k 1) (pair (first l) head))))
     l k ())))
(def %register (fn (_ t slot n) (cell-value (vref n (tx t slot)))))
(def %box-cell (fn (_ t n) (vref n (tx t t-boxes))))

; --- a vertical list split ---------------------------------------------------

; Where the vertical list NODES is best broken to make a box H high and
; no deeper than D: (PLACE . HEIGHT), PLACE the nodes ahead of the break,
; nil when it is the end of the list, and HEIGHT the height and depth
; together of what is ahead of it (tex.web 970-976).
(def vert-break
  (fn (_ t nodes h d)
    ; (- HEIGHT STRETCH FIL FILL FILLL SHRINK)
    (def active (Vector of 0 0 0 0 0 0 0))
    (def add! (fn (_ k x) (vset! k (int+ (vref k active) x) active)))
    ((fn (self l k prev prev-dp least best best-height)
       (def p (if (null? l) () (first l)))
       (def kind (if (null? p) -1 (node-kind p)))
       ; On to the next node, the depth no more than D.
       (def next
         (fn (_ prev-dp least best best-height)
           (when (int< d prev-dp) (add! 1 (int- prev-dp d)))
           (self (rest l) (int+ k 1) p (if (int< d prev-dp) d prev-dp) least best best-height)))
       (def heights
         (fn (_ least best best-height)
           (if (int= kind n-kern) (add! 1 (int+ prev-dp (vref 1 p)))
               ((fn (_ g)
                  (add! (int+ 2 (spec-stretch-order g)) (spec-stretch g))
                  (add! 6 (spec-shrink g))
                  (unless (int= 0 (spec-shrink-order g))
                    (unless (int= 0 (spec-shrink g)) (tex-error t "Infinite glue shrinkage found in box being split")))
                  (add! 1 (int+ prev-dp (spec-width g))))
                (vref 1 p)))
           (next 0 least best best-height)))
       (def on
         (fn (_ least best best-height)
           (if (if (int= kind n-glue) #t (int= kind n-kern)) (heights least best best-height)
               (next prev-dp least best best-height))))
       (def check
         (fn (_ pi)
           (if (not (int< pi 10000)) (on least best best-height)
               ((fn (_ cur)
                  ((fn (_ b)
                     ((fn (_ cost)
                        ((fn (_ better?)
                           ((fn (_ least best best-height)
                              (if (if (int= cost %awful-bad) #t (int< pi -9999)) (pair best best-height)
                                  (on least best best-height)))
                            (if better? cost least) (if better? (if (null? p) () k) best)
                            (if better? (int+ cur prev-dp) best-height)))
                         (not (int< least cost))))
                      (match ((not (int< b %awful-bad)) b)
                             ((int< pi -9999) pi)
                             ((int< b 10000) (int+ b pi))
                             (#t %deplorable))))
                   (match ((int< cur h)
                            (if (if (int= 0 (vref 3 active)) (if (int= 0 (vref 4 active)) (int= 0 (vref 5 active)) #f) #f)
                                (badness (int- h cur) (vref 2 active))
                                0))
                          ((int< (vref 6 active) (int- cur h)) %awful-bad)
                          (#t (badness (int- cur h) (vref 6 active))))))
                (vref 1 active)))))
       (match
         ((null? p) (check -10000))
         ((int< kind 3) (do (add! 1 (int+ prev-dp (box-height p))) (next (box-depth p) least best best-height)))
         ((int= kind n-glue)
           (if (if (null? prev) #f (int< (node-kind prev) n-math)) (check 0) (heights least best best-height)))
         ((int= kind n-kern)
           (if (if (null? (rest l)) #f (int= (node-kind (first (rest l))) n-glue)) (check 0)
               (heights least best best-height)))
         ((int= kind n-penalty) (check (vref 1 p)))
         (#t (next prev-dp least best best-height))))
     nodes 0 () 0 %awful-bad () 0)))

; The vertical list NODES made the top of a box: the glue, kerns and
; penalties ahead of its first box or rule are dropped, and glue TOP-SKIP,
; less that box's height, is put before it (tex.web 968).
(def prune-page-top
  (fn (_ nodes top-skip)
    ((fn (self l kept)
       (match
         ((null? l) (List reverse kept))
         ((int< (node-kind (first l)) 3)
           ((fn (_ h)
              (List append (List reverse kept)
                (pair (glue-node (spec-make (if (int< h (spec-width top-skip)) (int- (spec-width top-skip) h) 0)
                                            (spec-stretch top-skip) (spec-shrink top-skip)
                                            (spec-stretch-order top-skip) (spec-shrink-order top-skip)))
                      l)))
            (box-height (first l))))
         ((if (int= (node-kind (first l)) n-glue) #t
              (if (int= (node-kind (first l)) n-kern) #t (int= (node-kind (first l)) n-penalty)))
           (self (rest l) kept))
         (#t (self (rest l) (pair (first l) kept)))))
     nodes ())))

; A list as a box of its natural size.
(def %natural (fn (_ t nodes) (vpack t nodes 0 #f %max-dimen)))

; \vsplit: the top of box N, H high, which keeps the rest; nil when the
; box is void.  \splitfirstmark and \splitbotmark are the first and the
; last mark of what is taken (tex.web 977-979).
(def page-vsplit!
  (fn (_ t n h)
    (def cell (%box-cell t n))
    (def box (cell-value cell))
    (def marks (tx t t-marks))
    (vset! 3 () marks)
    (vset! 4 () marks)
    (match
      ((null? box) ())
      ((not (int= (node-kind box) n-vlist)) (tex-error t "\\vsplit needs a \\vbox"))
      (#t
        ((fn (_ parts)
           ((fn (self l)
              (unless (null? l)
                (do (when (int= (node-kind (first l)) n-mark)
                      (do (when (null? (vref 3 marks)) (vset! 3 (vref 1 (first l)) marks))
                          (vset! 4 (vref 1 (first l)) marks)))
                    (self (rest l)))))
            (first parts))
           ((fn (_ left) (vset! 2 (if (null? left) () (%natural t left)) cell))
            (prune-page-top (rest parts) (glue-par t g-split-top-skip)))
           (vpack t (first parts) h #t (dimen-par t d-split-max-depth)))
         ((fn (_ place) (if (null? place) (pair (box-list box) ()) (%split-at (box-list box) place)))
          (first (vert-break t (box-list box) h (dimen-par t d-split-max-depth)))))))))

; --- what the commands ask ---------------------------------------------------

(def page-output-active? (fn (_ t) (vref %active (%page t))))
(def page-output-active! (fn (_ t on?) (vset! %active on? (%page t))))
(def page-dead-cycles (fn (_ t) (vref %dead (%page t))))
(def page-dead-cycles! (fn (_ t n) (vset! %dead n (%page t))))
(def page-insert-penalties (fn (_ t) (vref %insert-penalties (%page t))))
(def page-insert-penalties! (fn (_ t n) (vset! %insert-penalties n (%page t))))
(def page-empty? (fn (_ t) (null? (vref %nodes (%page t)))))

; The insertions held over from the page last ended, which are then held
; no longer.
(def page-take-held! (fn (_ t) ((fn (_ held) (vset! %held () (%page t)) held) (vref %held (%page t)))))

; \pagegoal, \pagetotal, \pagestretch, \pagefilstretch, \pagefillstretch,
; \pagefilllstretch, \pageshrink and \pagedepth, numbered from 0: a page
; not begun has the greatest goal there is and nothing else (tex.web 421).
(def page-dimen
  (fn (_ t which)
    ((fn (_ page)
       (if (if (int= 0 (vref %contents page)) (not (vref %active page)) #f) (if (int= which 0) %max-dimen 0)
           (vref which (vref %so-far page))))
     (%page t))))
(def page-dimen! (fn (_ t which d) (vset! which d (vref %so-far (%page t)))))

; What was last moved to the page: 0 its penalty, 1 its kern, 2 its glue,
; nothing when it was of another kind (tex.web 424).
(def page-last
  (fn (_ t which)
    ((fn (_ page)
       (match ((int= which 0) (vref %last-penalty page))
              ((int= which 1) (vref %last-kern page))
              (#t (vref %last-glue page))))
     (%page t))))

; --- the page built ----------------------------------------------------------

(def %class
  (fn (_ page n)
    ((fn (self l) (match ((null? l) ()) ((int= n (vref %r-number (first l))) (first l)) (#t (self (rest l)))))
     (vref %classes page))))

; An insertion's box holds a vertical list (tex.web 993).
(def %ensure-vbox!
  (fn (_ t n)
    ((fn (_ box)
       (unless (null? box)
         (unless (int= (node-kind box) n-vlist) (tex-error t "Insertions can only be added to a vbox"))))
     (cell-value (%box-cell t n)))))

; H times \count N over 1000 (tex.web 1008).
(def %scaled
  (fn (_ t n h) ((fn (_ count) (if (int= count 1000) h (int* (x-over-n h 1000) count))) (%register t t-counts n))))

; The page ends at its cheapest break and goes into \box255; the nodes
; after the break go ahead of WAITING, those not yet moved, the first of
; which is the node the page ended on.  The insertions ahead of the break
; go into their boxes, but for those that do not fit, which are held
; over, and the marks ahead of it are \firstmark and \botmark (tex.web
; 1012-1022).
(def %fire-up!
  (fn (_ t page waiting)
    (def split (%split-at (List reverse (vref %nodes page)) (vref %best page)))
    ; What waits again: the break's own node is the first.
    (def after (List append (rest split) waiting))
    (def at (first after))
    ; \outputpenalty is the penalty broken at, which is then one that
    ; forbids a break; 10000 when the break is at no penalty.
    ((fn (_ cell)
       (define-global! t cell (cell-cmd cell) (if (int= (node-kind at) n-penalty) (vref 1 at) 10000)))
     (vref i-output-penalty (tx t t-ints)))
    (def marks (tx t t-marks))
    (unless (null? (vref 2 marks)) (do (vset! 0 (vref 2 marks) marks) (vset! 1 () marks)))
    (unless (null? (cell-value (%box-cell t 255))) (tex-error t "\\box255 is not void"))
    (def holding? (int< 0 (int-par t i-holding-inserts)))
    ; Each box that takes insertions is first the list it has.
    (unless holding?
      ((fn (self l)
         (unless (null? l)
           (do (unless (null? (vref %r-best (first l)))
                 (do (%ensure-vbox! t (vref %r-number (first l)))
                     (vset! %r-queue
                       ((fn (_ box) (if (null? box) () (box-list box))) (cell-value (%box-cell t (vref %r-number (first l)))))
                       (first l))))
               (self (rest l)))))
       (vref %classes page)))
    ; (KEPT . HELD), both most recent first.
    (def sorted
      ((fn (self l kept held)
         (if (null? l) (pair kept held)
             ((fn (_ p kind)
                (match
                  ((if (int= kind n-ins) (not holding?) #f)
                    ((fn (_ r)
                       (match
                         ((null? (vref %r-best r)) (self (rest l) kept (pair p held)))
                         ((not (obj-same? (vref %r-best r) p))
                           (do (vset! %r-queue (List append (vref %r-queue r) (vref 6 p)) r)
                               (self (rest l) kept held)))
                         (#t
                           ; The last insertion the box takes: the box is
                           ; made, and of one that was split, what is
                           ; after its break is held over (tex.web 1021).
                           ((fn (_ parts)
                              (vset! %r-queue (List append (vref %r-queue r) (first parts)) r)
                              (vset! %r-best () r)
                              (vset! 2 (%natural t (vref %r-queue r)) (%box-cell t (vref %r-number r)))
                              ((fn (_ left)
                                 (if (null? left) (self (rest l) kept held)
                                     (self (rest l) kept
                                           (pair ((fn (_ box)
                                                    (ins-node (vref 1 p) (int+ (box-height box) (box-depth box))
                                                              (vref 3 p) (vref 4 p) (vref 5 p) left))
                                                  (%natural t left))
                                                 held))))
                               (prune-page-top (rest parts) (vref 4 p))))
                            (if (if (vref %r-split? r)
                                    (if (obj-same? (vref %r-broken-ins r) p) (not (null? (vref %r-broken-at r))) #f)
                                    #f)
                                (%split-at (vref 6 p) (vref %r-broken-at r))
                                (pair (vref 6 p) ()))))))
                     (%class page (vref 1 p))))
                  ((int= kind n-mark)
                    (do (when (null? (vref 1 marks)) (vset! 1 (vref 1 p) marks))
                        (vset! 2 (vref 1 p) marks)
                        (self (rest l) (pair p kept) held)))
                  (#t (self (rest l) (pair p kept) held))))
              (first l) (node-kind (first l)))))
       (first split) () ()))
    (vset! 2 (vpack t (List reverse (first sorted)) (vref %best-size page) #t (vref %max-depth page)) (%box-cell t 255))
    (when (null? (vref 1 marks)) (unless (null? (vref 0 marks)) (vset! 1 (vref 0 marks) marks)))
    (%start! page)
    (vset! %held (List reverse (rest sorted)) page)
    (vset! %insert-penalties (%length (rest sorted)) page)
    (vset! 1 (List reverse (if (int= (node-kind at) n-penalty) (pair (penalty-node 10000) (rest after)) after))
           (%bottom t))))

; What waits on the outermost list is moved to the page, until none is
; left or a page is ready (tex.web 994-1010).  A page that is ready is put
; in \box255 and OUTPUT! called: it answers #t when the output routine has
; begun, and nothing more is moved until that ends.
(def page-build!
  (fn (_ t output!)
    (def page (%page t))
    (def bottom (%bottom t))
    (def so-far (vref %so-far page))
    (def add! (fn (_ k x) (vset! k (int+ (vref k so-far) x) so-far)))
    ; The page's sizes are taken as it begins (tex.web 987).
    (def freeze!
      (fn (_ contents)
        (vset! %contents contents page)
        (vset! 0 (dimen-par t d-vsize) so-far)
        (vset! %max-depth (dimen-par t d-max-depth) page)
        ((fn (clear k) (when (int< k 8) (do (vset! k 0 so-far) (clear (int+ k 1))))) 1)
        (vset! %least %awful-bad page)))
    (unless (vref %active page)
      ((fn (self waiting)
         (if (null? waiting) (vset! 1 () bottom)
             ((fn (_ p kind)
                ; The node is the page's: it is no deeper than \maxdepth
                ; (tex.web 998, 1003).
                (def contribute!
                  (fn (_)
                    (when (int< (vref %max-depth page) (vref 7 so-far))
                      (do (add! 1 (int- (vref 7 so-far) (vref %max-depth page)))
                          (vset! 7 (vref %max-depth page) so-far)))
                    (vset! %nodes (pair p (vref %nodes page)) page)
                    (vset! %count (int+ (vref %count page) 1) page)
                    (self (rest waiting))))
                ; Glue or a kern moves: the page is that much higher
                ; (tex.web 1004).
                (def heights!
                  (fn (_)
                    (if (int= kind n-kern) (add! 1 (int+ (vref 7 so-far) (vref 1 p)))
                        ((fn (_ g)
                           (add! (int+ 2 (spec-stretch-order g)) (spec-stretch g))
                           (add! 6 (spec-shrink g))
                           (unless (int= 0 (spec-shrink-order g))
                             (unless (int= 0 (spec-shrink g))
                               (tex-error t "Infinite glue shrinkage found on current page")))
                           (add! 1 (int+ (vref 7 so-far) (spec-width g))))
                         (vref 1 p)))
                    (vset! 7 0 so-far)
                    (contribute!)))
                ; A place the page may break, its penalty PI (tex.web
                ; 1005-1007).
                (def break!
                  (fn (_ pi)
                    (def goal (vref 0 so-far))
                    (def total (vref 1 so-far))
                    (def b
                      (match ((int< total goal)
                               (if (if (int= 0 (vref 3 so-far)) (if (int= 0 (vref 4 so-far)) (int= 0 (vref 5 so-far)) #f) #f)
                                   (badness (int- goal total) (vref 2 so-far))
                                   0))
                             ((int< (vref 6 so-far) (int- total goal)) %awful-bad)
                             (#t (badness (int- total goal) (vref 6 so-far)))))
                    (def c
                      (match ((not (int< (vref %insert-penalties page) 10000)) %awful-bad)
                             ((not (int< b %awful-bad)) b)
                             ((int< pi -9999) pi)
                             ((int< b 10000) (int+ (int+ b pi) (vref %insert-penalties page)))
                             (#t %deplorable)))
                    (unless (int< (vref %least page) c)
                      (do (vset! %best (vref %count page) page)
                          (vset! %best-size goal page)
                          (vset! %least c page)
                          ((fn (each l) (unless (null? l) (do (vset! %r-best (vref %r-last (first l)) (first l)) (each (rest l)))))
                           (vref %classes page))))
                    (match
                      ((if (int= c %awful-bad) #t (int< pi -9999))
                        (do (%fire-up! t page waiting)
                            (unless (output!)
                              (do (vset! 1 (List append (vref 1 bottom) (List reverse (page-take-held! t))) bottom)
                                  (self (List reverse (vref 1 bottom)))))))
                      ((if (int= kind n-glue) #t (int= kind n-kern)) (heights!))
                      (#t (contribute!)))))
                ; An insertion moves to the page (tex.web 1008-1010).
                (def insertion!
                  (fn (_)
                    (def n (vref 1 p))
                    (when (int= 0 (vref %contents page)) (freeze! 1))
                    (def r
                      ((fn (_ had)
                         (if (not (null? had)) had
                             ; The first for its box: the box as it stands
                             ; and \skip n come off the page's goal.
                             ((fn (_ made skip)
                                (%ensure-vbox! t n)
                                (vset! %r-height
                                  ((fn (_ box) (if (null? box) 0 (int+ (box-height box) (box-depth box)))) (cell-value (%box-cell t n)))
                                  made)
                                (vset! 0 (int- (int- (vref 0 so-far) (%scaled t n (vref %r-height made))) (spec-width skip)) so-far)
                                (add! (int+ 2 (spec-stretch-order skip)) (spec-stretch skip))
                                (add! 6 (spec-shrink skip))
                                (unless (int= 0 (spec-shrink-order skip))
                                  (unless (int= 0 (spec-shrink skip))
                                    (tex-error t (Str8 append "Infinite glue shrinkage inserted from \\skip" (Str8 str n)))))
                                (vset! %classes (pair made (vref %classes page)) page)
                                made)
                              (Vector of n #f 0 () () () () ()) (%register t t-skip-regs n))))
                       (%class page n)))
                    (if (vref %r-split? r)
                        (vset! %insert-penalties (int+ (vref %insert-penalties page) (vref 5 p)) page)
                        ((fn (_ delta h)
                           (vset! %r-last p r)
                           (if (if (if (int< 0 h) (not (int< delta h)) #t)
                                   (not (int< (%register t t-dimen-regs n) (int+ (vref 2 p) (vref %r-height r))))
                                   #f)
                               (do (vset! 0 (int- (vref 0 so-far) h) so-far)
                                   (vset! %r-height (int+ (vref %r-height r) (vref 2 p)) r))
                               ; It does not fit: it is split, and no more
                               ; go in its box on this page (tex.web 1010).
                               ((fn (_ found)
                                  (vset! %r-height (int+ (vref %r-height r) (rest found)) r)
                                  (vset! 0 (int- (vref 0 so-far) (%scaled t n (rest found))) so-far)
                                  (vset! %r-split? #t r)
                                  (vset! %r-broken-at (first found) r)
                                  (vset! %r-broken-ins p r)
                                  (vset! %insert-penalties
                                    (int+ (vref %insert-penalties page)
                                          ((fn (_ at)
                                             (match ((null? at) -10000)
                                                    ((int= (node-kind at) n-penalty) (vref 1 at))
                                                    (#t 0)))
                                           (if (null? (first found)) ()
                                               ((fn (_ tail) (if (null? tail) () (first tail)))
                                                (rest (%split-at (vref 6 p) (first found)))))))
                                    page))
                                (vert-break t (vref 6 p)
                                  ((fn (_ w room) (if (int< room w) room w))
                                   ((fn (_ count)
                                      (if (int< 0 count)
                                          ((fn (_ w) (if (int= count 1000) w (int* (x-over-n w count) 1000)))
                                           (int- (int- (vref 0 so-far) (vref 1 so-far)) (vref 7 so-far)))
                                          %max-dimen))
                                    (%register t t-counts n))
                                   (int- (%register t t-dimen-regs n) (vref %r-height r)))
                                  (vref 3 p)))))
                         (int+ (int- (int- (vref 0 so-far) (vref 1 so-far)) (vref 7 so-far)) (vref 6 so-far))
                         (%scaled t n (vref 2 p))))
                    (contribute!)))
                (def begun? (int= 2 (vref %contents page)))
                ; What \lastpenalty, \lastkern and \lastskip find when
                ; nothing waits (tex.web 996).
                (vset! %last-glue (if (int= kind n-glue) (vref 1 p) ()) page)
                (vset! %last-penalty (if (int= kind n-penalty) (vref 1 p) 0) page)
                (vset! %last-kern (if (int= kind n-kern) (vref 1 p) 0) page)
                (match
                  ((int< kind 3)
                    (if begun?
                        (do (add! 1 (int+ (vref 7 so-far) (box-height p)))
                            (vset! 7 (box-depth p) so-far)
                            (contribute!))
                        ; The page has its first box: the glue of
                        ; \topskip, less the box's height, goes ahead of
                        ; it (tex.web 1001).
                        (do (if (int= 0 (vref %contents page)) (freeze! 2) (vset! %contents 2 page))
                            ((fn (_ top)
                               (self (pair (glue-node
                                             (spec-make (if (int< (box-height p) (spec-width top)) (int- (spec-width top) (box-height p)) 0)
                                                        (spec-stretch top) (spec-shrink top)
                                                        (spec-stretch-order top) (spec-shrink-order top)))
                                           waiting)))
                             (glue-par t g-top-skip)))))
                  ((int= kind n-ins) (insertion!))
                  ((not begun?)
                    (if (if (int= kind n-glue) #t (if (int= kind n-kern) #t (int= kind n-penalty)))
                        (self (rest waiting))
                        (contribute!)))
                  ((int= kind n-glue)
                    (if ((fn (_ l) (if (null? l) #f (int< (node-kind (first l)) n-math))) (vref %nodes page))
                        (break! 0)
                        (heights!)))
                  ((int= kind n-kern)
                    (match ((null? (rest waiting)) (vset! 1 (List reverse waiting) bottom))
                           ((int= (node-kind (first (rest waiting))) n-glue) (break! 0))
                           (#t (heights!))))
                  ((int= kind n-penalty) (if (int< (vref 1 p) 10000) (break! (vref 1 p)) (contribute!)))
                  (#t (contribute!))))
              (first waiting) (node-kind (first waiting)))))
       (List reverse (vref 1 bottom))))))

(provide tex/page page-make page-build! page-output-active? page-output-active! page-dead-cycles
         page-dead-cycles! page-insert-penalties page-insert-penalties! page-empty? page-dimen page-dimen!
         page-last page-take-held! page-vsplit! vert-break prune-page-top)
