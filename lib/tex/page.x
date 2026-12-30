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
; \box255 is then the output routine's.  This module puts the page in the
; box and calls what it is given to do the rest.
;
; There are no insertions and no marks here yet.
(module tex/page)

(import tex/vec vref vset!)
(import tex/state
  dimen-par glue-par spec-make spec-width spec-stretch spec-shrink spec-stretch-order
  spec-shrink-order t-boxes t-page i-output-penalty d-vsize d-max-depth g-top-skip t-ints t-nest
  tx cell-cmd cell-value tex-error define-global!)
(import tex/box n-glue n-kern n-penalty n-math node-kind glue-node box-height box-depth vpack badness)
(import x/core/doors int+ int- int< int=)

; More than any page costs (tex.web 833), and what a page whose glue
; cannot be set at all costs (tex.web 974).
(def %awful-bad 1073741823)
(def %deplorable 100000)

; What is known of the page being made, a vector.
(def %contents 0)   ; 0 while the page has no box or rule, 2 when it has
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

(def page-make
  (fn (_) (Vector of 0 () (Vector of 0 0 0 0 0 0 0 0) 0 0 %awful-bad 0 () 0 0 0 #f 0 0)))

(def %page (fn (_ t) (tx t t-page)))

; The outermost list, where what is to go on pages waits.
(def %bottom (fn (_ t) ((fn (self l) (if (null? (rest l)) (first l) (self (rest l)))) (tx t t-nest))))

; A page with nothing on it (tex.web 991).
(def %start!
  (fn (_ page)
    (vset! %contents 0 page)
    (vset! %nodes () page)
    (vset! %count 0 page)
    (vset! %last-glue () page)
    (vset! %last-penalty 0 page)
    (vset! %last-kern 0 page)
    (vset! 7 0 (vref %so-far page))
    (vset! %max-depth 0 page)))

; --- what the commands ask ---------------------------------------------------

(def page-output-active? (fn (_ t) (vref %active (%page t))))
(def page-output-active! (fn (_ t on?) (vset! %active on? (%page t))))
(def page-dead-cycles (fn (_ t) (vref %dead (%page t))))
(def page-dead-cycles! (fn (_ t n) (vset! %dead n (%page t))))
(def page-insert-penalties (fn (_ t) (vref %insert-penalties (%page t))))
(def page-insert-penalties! (fn (_ t n) (vset! %insert-penalties n (%page t))))
(def page-empty? (fn (_ t) (null? (vref %nodes (%page t)))))

; \pagegoal, \pagetotal, \pagestretch, \pagefilstretch, \pagefillstretch,
; \pagefilllstretch, \pageshrink and \pagedepth, numbered from 0: a page
; not begun has the greatest goal there is and nothing else (tex.web 421).
(def page-dimen
  (fn (_ t which)
    ((fn (_ page)
       (if (if (int= 0 (vref %contents page)) (not (vref %active page)) #f) (if (int= which 0) 1073741823 0)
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

; The page ends at its cheapest break and goes into \box255; the nodes
; after the break go ahead of WAITING, those not yet moved, the first of
; which is the node the page ended on (tex.web 1012-1017).
(def %fire-up!
  (fn (_ t page waiting)
    (def best (vref %best page))
    (def all (List reverse (vref %nodes page)))
    ; (PAGE . AFTER), the break's own node the first of AFTER.
    (def split
      ((fn (self l k head) (if (if (int= k 0) #t (null? l)) (pair (List reverse head) l) (self (rest l) (int- k 1) (pair (first l) head))))
       all best ()))
    (def at (if (null? (rest split)) (first waiting) (first (rest split))))
    ; \outputpenalty is the penalty broken at, which is then one that
    ; forbids a break; 10000 when the break is at no penalty.
    ((fn (_ cell)
       (if (int= (node-kind at) n-penalty)
           (do (define-global! t cell (cell-cmd cell) (vref 1 at)) (vset! 1 10000 at))
           (define-global! t cell (cell-cmd cell) 10000)))
     (vref i-output-penalty (tx t t-ints)))
    ((fn (_ cell)
       (unless (null? (cell-value cell)) (tex-error t "\\box255 is not void"))
       (vset! 2 (vpack t (first split) (vref %best-size page) #t (vref %max-depth page)) cell))
     (vref 255 (tx t t-boxes)))
    (%start! page)
    (vset! 1 (List reverse (List append (rest split) waiting)) (%bottom t))))

; What waits on the outermost list is moved to the page, until none is
; left or a page is ready (tex.web 994-1008).  A page that is ready is put
; in \box255 and OUTPUT! called: it answers #t when the output routine has
; begun, and nothing more is moved until that ends.
(def page-build!
  (fn (_ t output!)
    (def page (%page t))
    (def bottom (%bottom t))
    (def so-far (vref %so-far page))
    (def add! (fn (_ k x) (vset! k (int+ (vref k so-far) x) so-far)))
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
                          (vset! %least c page)))
                    (match
                      ((if (int= c %awful-bad) #t (int< pi -9999))
                        (do (%fire-up! t page waiting)
                            (unless (output!) (self (List reverse (vref 1 bottom))))))
                      ((if (int= kind n-glue) #t (int= kind n-kern)) (heights!))
                      (#t (contribute!)))))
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
                        ; The page begins: its goal is \vsize, and the glue
                        ; of \topskip, less the height of its first box,
                        ; goes ahead of the box (tex.web 987, 1001).
                        (do (vset! %contents 2 page)
                            (vset! 0 (dimen-par t d-vsize) so-far)
                            (vset! %max-depth (dimen-par t d-max-depth) page)
                            ((fn (clear k) (when (int< k 8) (do (vset! k 0 so-far) (clear (int+ k 1))))) 1)
                            (vset! %least %awful-bad page)
                            ((fn (_ top)
                               (self (pair (glue-node
                                             (spec-make (if (int< (box-height p) (spec-width top)) (int- (spec-width top) (box-height p)) 0)
                                                        (spec-stretch top) (spec-shrink top)
                                                        (spec-stretch-order top) (spec-shrink-order top)))
                                           waiting)))
                             (glue-par t g-top-skip)))))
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
         page-last)
