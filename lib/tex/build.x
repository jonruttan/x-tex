; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/build.x -- the commands obeyed: TeX's chief executive
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; TeX reads a token and does what it says in the mode it is in (tex.web
; parts 45 to 49): in vertical mode it is building a page, in horizontal
; mode a line or the inside of an \hbox.  The lists being built nest, and
; each is a frame, a vector (MODE NODES AUX): TeX's number for the mode,
; negative inside a box, the nodes most recent first, and the space factor
; in horizontal mode.
;
; What is obeyed so far is a run with macros and no paragraphs: the
; assignments of \catcode, \sfcode, the integer parameters and the \count
; registers, with \advance, \multiply and \divide; \def and its kin, \let,
; \futurelet, \chardef and \countdef, after \global, \long and \outer;
; \font and a font's selector; braces, \begingroup and \endgroup;
; \hbox{...} at its natural width, characters with their font's ligatures
; and kerns, spaces, \shipout and \end.  Anything else stops the run
; saying what x-tex does not yet have.
(module tex/build)

(import tex/vec vref vset!)
(import x/type/dict)
(import tex/arith xn-over-d nx-plus-y x-over-n scaled-string)
(import tex/state
  c-relax c-left-brace c-right-brace c-spacer c-letter c-other-char c-par-end c-stop c-char-num
  c-make-box c-leader-ship c-ex-space c-char-given c-max-non-prefixed c-assign-int c-def-code
  c-set-font c-def-font c-begin-group c-end-group c-end-cs-name c-register c-advance c-multiply
  c-divide c-prefix c-let c-shorthand-def c-def c-expand-after c-no-expand c-if-test c-fi-or-else
  c-cs-name c-convert c-the c-call t-expand t-frozen-relax tick! tok=? i-global-defs c-hskip
  c-kern c-assign-dimen c-assign-glue t-dimens g-space-skip g-xspace-skip dimen-par glue-par
  registers spec-make spec-width spec-stretch spec-shrink spec-stretch-order spec-shrink-order
  c-input c-toks-register c-assign-toks k-output k-every-hbox toks-cell c-hmove c-vmove c-un-hbox
  c-un-vbox c-vskip c-vrule c-hrule c-set-aux c-set-box-dimen c-set-box t-boxes d-line-skip-limit
  d-box-max-depth g-line-skip g-baseline-skip k-every-vbox t-cats t-sfs t-ints t-fonts
  t-font-count t-cur-font t-cmd t-chr t-cs t-tok t-nest t-dvi t-find-font t-font-glue t-par
  t-done tx tx! cell-cmd cell-value cell-name tex-error tex-missing group-begin! group-code
  group-end! define! define-global! cs-cell primitive! i-mag i-hang-after int-par sf-code tex-make)
(import tex/mouth get-next back-input! back-token! back-list!)
(import tex/scan get-x-token get-non-blank-non-relax scan-optional-equals scan-left-brace scan-keyword
        scan-int scan-char-num scan-eight-bit-int scan-file-name scan-normal-dimen scan-glue)
(import tex/expand tex-expand scan-toks cs-string)
(import tex/tfm tfm-load tfm-name tfm-design-size tfm-size tfm-param tfm-char? tfm-lig-kern)
(import tex/dvi dvi-make dvi-finish!)
(import tex/box n-hlist n-vlist node-kind char-node ligature-node kern-node glue-spec glue-node rule-node rule-running
        box-height box-depth box-list box-copy box-vtop! hpack vpack ship-out)
(import x/core/doors int+ int- int* int/ int% int< int= str-byte-len str-byte-ref char->int obj-same?)

(def %vmode 1)
(def %hmode 102)

; The kinds of group.
(def %simple-group 1)
(def %hbox-group 2)
(def %vbox-group 4)
(def %vtop-group 5)
(def %semi-simple-group 14)

; Where a finished box goes, as TeX numbers it (tex.web 1071): below
; %box-flag onto the current list, shifted by that much; from %box-flag
; into a box register, 256 further on for every level of grouping; and
; %to-page out as a page.
(def %box-flag 1073741824)
(def %to-page 1073742336)

; A vertical list's depth so far when its next box is to be set close
; under the last, whatever \baselineskip says (tex.web 212).
(def %ignore-depth -65536000)

; --- the list being built ----------------------------------------------------
(def %frame (fn (_ t) (first (tx t t-nest))))
(def %mode (fn (_ t) (vref 0 (%frame t))))
(def %horizontal? (fn (_ t) ((fn (_ m) (if (int= m %hmode) #t (int= m (int- 0 %hmode)))) (%mode t))))
(def %vertical? (fn (_ t) ((fn (_ m) (if (int= m %vmode) #t (int= m (int- 0 %vmode)))) (%mode t))))
; A vertical list keeps the depth of its last box where a horizontal one
; keeps its space factor.
(def %prev-depth (fn (_ t) (vref 2 (%frame t))))
(def %prev-depth! (fn (_ t d) (vset! 2 d (%frame t))))

; TeX's words for a command the mode does not allow (tex.web 1050).
(def %cant
  (fn (_ t name)
    (tex-error t
      (Str8 append "You can't use `\\" name "' in "
        ((fn (_ m) (match ((int= m %vmode) "vertical") ((int= m (int- 0 %vmode)) "internal vertical")
                          ((int= m %hmode) "horizontal") (#t "restricted horizontal")))
         (%mode t))
        " mode"))))
(def %append! (fn (_ t node) ((fn (_ f) (vset! 1 (pair node (vref 1 f)) f)) (%frame t))))
(def %space-factor (fn (_ t) (vref 2 (%frame t))))
(def %space-factor! (fn (_ t n) (vset! 2 n (%frame t))))

; --- characters --------------------------------------------------------------

; The space factor after character C (tex.web 1034).
(def %adjust-space-factor!
  (fn (_ t c)
    (def s (sf-code t c))
    (match ((int= s 1000) (%space-factor! t 1000))
           ((int< s 1000) (when (int< 0 s) (%space-factor! t s)))
           ((int< (%space-factor t) 1000) (%space-factor! t 1000))
           (#t (%space-factor! t s)))))

; Character C and the characters that follow it, in the current font, put
; on the list with the font's ligatures and kerns between them (tex.web
; 1034-1040).  Only tokens that are characters make a run: the first that
; is not ends it and is read again.  A character the font lacks is left
; out.  Of the ligature steps only the plain one, two characters become
; one, is here.
(def %characters!
  (fn (_ t c)
    (def f (cell-value (tx t t-cur-font)))
    (def font (if (int= f 0) () ((tx t t-fonts) get f)))
    (def has? (fn (_ c) (if (null? font) #f (tfm-char? font c))))
    ; LEFT is the character waiting to be put on the list, (CHAR . CHARS),
    ; CHARS the characters a ligature was made from, most recent first.
    (def put! (fn (_ left)
                (%append! t (match ((null? (rest left)) (char-node f (first left)))
                                   (#t (ligature-node f (first left) (List reverse (rest left))))))))
    ; The next character token's character, or nil when the next token is
    ; not one; that token is then the one last read.
    (def next
      (fn (_)
        (get-x-token t)
        ((fn (_ cmd)
           (match ((if (int= cmd c-letter) #t (if (int= cmd c-other-char) #t (int= cmd c-char-given))) (tx t t-chr))
                  ((int= cmd c-char-num) (scan-char-num t))
                  (#t ())))
         (tx t t-cmd))))
    (%adjust-space-factor! t c)
    ((fn (self left)
       ((fn (_ r)
          (unless (null? r) (%adjust-space-factor! t r))
          (match
            ((null? r) (do (unless (null? left) (put! left)) (back-input! t)))
            ((not (has? r)) (unless (null? left) (put! left)))
            ((null? left) (self (pair r ())))
            (#t
              ((fn (_ step)
                 (match ((null? step) (do (put! left) (self (pair r ()))))
                        ((eq? (first step) (lit kern))
                          (do (put! left) (%append! t (kern-node (rest step))) (self (pair r ()))))
                        ((int= (first (rest step)) 0)
                          (self (pair (rest (rest step))
                                      (pair r (if (null? (rest left)) (list (first left)) (rest left))))))
                        (#t (tex-missing t "every kind of ligature step"))))
               (tfm-lig-kern font (first left) r)))))
        (next)))
     (if (has? c) (pair c ()) ()))))

; The glue between words in the current font (tex.web 1041-1044): the
; font's space, made wider after a full stop and the like by the space
; factor.
(def %zero-glue?
  (fn (_ g) (if (int= 0 (spec-width g)) (if (int= 0 (spec-stretch g)) (int= 0 (spec-shrink g)) #f) #f)))

; The space between words: \spaceskip when it is not zero, else the
; current font's.  A space factor other than 1000 stretches it more and
; shrinks it less, and from 2000 up \xspaceskip takes its place when that
; is not zero (tex.web 1041-1044).
(def %space!
  (fn (_ t)
    (def f (cell-value (tx t t-cur-font)))
    (def font (if (int= f 0) () ((tx t t-fonts) get f)))
    (def param (fn (_ n) (if (null? font) 0 (tfm-param font n))))
    (def glues (tx t t-font-glue))
    (def normal
      (fn (_)
        (match ((not (%zero-glue? (glue-par t g-space-skip))) (glue-par t g-space-skip))
               (#t ((fn (_ got) (match ((null? got) ((fn (_ s) (glues set! f s) s) (glue-spec (param 2) (param 3) (param 4))))
                                       (#t got)))
                    (glues get f))))))
    (def sf (%space-factor t))
    (%append! t
      (glue-node
        (match ((int= sf 1000) (normal))
               ((if (int< sf 2000) #f (not (%zero-glue? (glue-par t g-xspace-skip)))) (glue-par t g-xspace-skip))
               (#t ((fn (_ g)
                      (spec-make (int+ (spec-width g) (if (int< sf 2000) 0 (param 7)))
                                 (first (xn-over-d (spec-stretch g) sf 1000))
                                 (first (xn-over-d (spec-shrink g) 1000 sf))
                                 (spec-stretch-order g) (spec-shrink-order g)))
                    (normal))))))))

; --- boxes -------------------------------------------------------------------

; A box construction begins, its box bound for WHERE: \hbox{ opens a group
; and a list in restricted horizontal mode (tex.web 1079-1083).
; BOX goes on the vertical list being built, after the glue that sets its
; baseline \baselineskip below the last box's: or \lineskip, when that
; would bring them closer than \lineskiplimit (tex.web 679).
(def %append-to-vlist!
  (fn (_ t box)
    (when (int< %ignore-depth (%prev-depth t))
      ((fn (_ skip d)
         (%append! t
           (glue-node
             (match ((int< d (dimen-par t d-line-skip-limit)) (glue-par t g-line-skip))
                    (#t (spec-make d (spec-stretch skip) (spec-shrink skip)
                                   (spec-stretch-order skip) (spec-shrink-order skip)))))))
       (glue-par t g-baseline-skip)
       (int- (int- (spec-width (glue-par t g-baseline-skip)) (%prev-depth t)) (box-height box))))
    (%append! t box)
    (%prev-depth! t (box-depth box))))

; The box BOX, or nil for a void one, is finished and goes WHERE it was
; bound (tex.web 1075).
(def %box-end!
  (fn (_ t where box)
    (match
      ((int< where %box-flag)
        (unless (null? box)
          (do (vset! 4 where box)
              (match ((%vertical? t)
                       (do (when (int< 0 (%mode t)) (tex-missing t "the page builder"))
                           (%append-to-vlist! t box)))
                     (#t (do (%space-factor! t 1000) (%append! t box)))))))
      ((int< where %to-page)
        ((fn (_ n)
           (if (int< n 256) (define! t (vref n (tx t t-boxes)) 0 box)
               (define-global! t (vref (int- n 256) (tx t t-boxes)) 0 box)))
         (int- where %box-flag)))
      ((null? box) ())
      (#t (ship-out t box)))))

; What a paragraph's shape is until something says otherwise, set for the
; group a vertical box makes (tex.web 1070).
(def %normal-paragraph!
  (fn (_ t)
    ((fn (_ looseness hang-after hang-indent)
       (unless (int= 0 (cell-value looseness)) (define! t looseness 0 0))
       (unless (int= 1 (cell-value hang-after)) (define! t hang-after 0 1))
       (unless (int= 0 (cell-value hang-indent)) (define! t hang-indent 0 0)))
     (vref 19 (tx t t-ints)) (vref i-hang-after (tx t t-ints)) (vref 17 (tx t t-dimens)))))

; A box begins, or one is taken from a register, to go WHERE (tex.web
; 1079-1084).  The command's number says which: 0 \box, 1 \copy, 4 \vtop,
; and 4 more than its mode for \vbox and \hbox.
(def %begin-box!
  (fn (_ t where)
    (def which (tx t t-chr))
    (match
      ; \box leaves its register void, and no group puts the box back.
      ((int= which 0)
        ((fn (_ cell) ((fn (_ box) (vset! 2 () cell) (%box-end! t where box)) (cell-value cell)))
         (vref (scan-eight-bit-int t) (tx t t-boxes))))
      ((int= which 1)
        ((fn (_ box) (%box-end! t where (if (null? box) () (box-copy box))))
         (cell-value (vref (scan-eight-bit-int t) (tx t t-boxes)))))
      ((int< which 4) (tex-missing t "\\lastbox and \\vsplit"))
      (#t
        ((fn (_ horizontal?)
           ; (EXACTLY? . SIZE): the box's width or height, or how much
           ; more than its contents' it is to be (tex.web 645).
           (def spec
             (match ((scan-keyword t "to") (pair #t (scan-normal-dimen t)))
                    ((scan-keyword t "spread") (pair #f (scan-normal-dimen t)))
                    (#t (pair #f 0))))
           (group-begin! t (match (horizontal? %hbox-group) ((int= which 4) %vtop-group) (#t %vbox-group))
                         (list where (first spec) (rest spec)))
           (scan-left-brace t)
           (unless horizontal? (%normal-paragraph! t))
           (tx! t t-nest
             (pair (if horizontal? (Vector of (int- 0 %hmode) () 1000) (Vector of (int- 0 %vmode) () %ignore-depth))
                   (tx t t-nest)))
           ; \everyhbox or \everyvbox is read first in the box.
           ((fn (_ every) (unless (null? every) (back-list! t every)))
            (cell-value (toks-cell t (if horizontal? k-every-hbox k-every-vbox)))))
         (int= which (int+ 4 %hmode)))))))

; The box that must come next goes WHERE (tex.web 1084).
(def %scan-box!
  (fn (_ t where)
    (get-non-blank-non-relax t)
    (unless (int= (tx t t-cmd) c-make-box) (tex-error t "A <box> was supposed to be here"))
    (%begin-box! t where)))

; A rule, with the sizes that follow it by name.  What is not named is
; four tenths of a point thick and runs the length of the box the rule
; is in (tex.web 463).
(def %rule-spec
  (fn (_ t upright?)
    ((fn (self w h d)
       (match ((scan-keyword t "width") (self (scan-normal-dimen t) h d))
              ((scan-keyword t "height") (self w (scan-normal-dimen t) d))
              ((scan-keyword t "depth") (self w h (scan-normal-dimen t)))
              (#t (rule-node w d h))))
     (if upright? 26214 rule-running) (if upright? rule-running 26214) (if upright? rule-running 0))))

; The contents of a box register join the current list, a box of KIND:
; with command number 1 the register keeps them (tex.web 1110).
(def %unpackage!
  (fn (_ t kind)
    (def copy? (int= (tx t t-chr) 1))
    (def cell (vref (scan-eight-bit-int t) (tx t t-boxes)))
    (def box (cell-value cell))
    (unless (null? box)
      (do (unless (int= (node-kind box) kind) (tex-error t "Incompatible list can't be unboxed"))
          (unless copy? (vset! 2 () cell))
          ((fn (_ f) (vset! 1 (List append (List reverse (box-list box)) (vref 1 f)) f)) (%frame t))))))

; A right brace ends the innermost group, and the box it closes (tex.web
; 1068, 1086).
(def %right-brace!
  (fn (_ t)
    (def code (group-code t))
    (match ((null? code) (tex-error t "Too many }'s"))
           ((int= code %simple-group) (group-end! t))
           ((int= code %hbox-group)
             ((fn (_ words nodes)
                (tx! t t-nest (rest (tx t t-nest)))
                (%box-end! t (first words) (hpack t nodes (first (rest (rest words))) (first (rest words)))))
              (group-end! t) (List reverse (vref 1 (%frame t)))))
           ; A vertical box is no deeper than \boxmaxdepth as it stands
           ; inside the box (tex.web 1086).
           ((if (int= code %vbox-group) #t (int= code %vtop-group))
             ((fn (_ most)
                ((fn (_ words nodes)
                   (tx! t t-nest (rest (tx t t-nest)))
                   ((fn (_ box) (%box-end! t (first words) (if (int= code %vtop-group) (box-vtop! box) box)))
                    (vpack t nodes (first (rest (rest words))) (first (rest words)) most)))
                 (group-end! t) (List reverse (vref 1 (%frame t)))))
              (dimen-par t d-box-max-depth)))
           ((int= code %semi-simple-group) (tex-error t "Extra }, or forgotten \\endgroup"))
           (#t (tex-missing t "every kind of group")))))

; --- assignments -------------------------------------------------------------

; The control sequence an assignment is to define: its cell (tex.web
; 1215).
(def %r-token
  (fn (self t)
    (get-next t)
    (match ((null? (tx t t-cs))
             (if (int= (tx t t-tok) 2592) (self t) (tex-error t "Missing control sequence inserted")))
           ((obj-same? (tx t t-cs) (tx t t-frozen-relax)) (tex-error t "Missing control sequence inserted"))
           (#t (tx t t-cs)))))

; \font\NAME=FILE: the font is loaded, once for a size, and NAME selects
; it (tex.web 1257-1260).
(def %new-font!
  (fn (_ t def!)
    (def u (%r-token t))
    (def! u c-set-font 0)
    (scan-optional-equals t)
    (def name (scan-file-name t))
    ((fn (self i)
       (when (int< i (str-byte-len name))
         ((fn (_ c)
            (when (if (int= c 47) #t (int= c 46)) (tex-missing t "a font's file named with a directory or an ending"))
            (self (int+ i 1)))
          (char->int (str-byte-ref name i)))))
     0)
    (def size
      (match ((scan-keyword t "at")
               ((fn (_ s)
                  (when (if (int< s 1) #t (int< 134217727 s))
                    (tex-error t (Str8 append "Improper `at' size (" (scaled-string s) "pt), replaced by 10pt")))
                  s)
                (scan-normal-dimen t)))
             ((scan-keyword t "scaled")
               ((fn (_ n)
                  (when (if (int< n 1) #t (int< 32768 n)) (tex-error t "Illegal magnification has been changed to 1000"))
                  (int- 0 n))
                (scan-int t)))
             (#t -1000)))
    (def fonts (tx t t-fonts))
    (def this?
      (fn (_ font)
        (match ((not (str=? (tfm-name font) name)) #f)
               ((int< 0 size) (int= size (tfm-size font)))
               (#t (int= (tfm-size font) (first (xn-over-d (tfm-design-size font) (int- 0 size) 1000)))))))
    (def loaded
      ((fn (self f) (match ((int< (tx t t-font-count) f) ()) ((this? (fonts get f)) f) (#t (self (int+ f 1))))) 1))
    (vset! 2
      (match ((null? loaded)
               ((fn (_ file)
                  (when (null? file)
                    (tex-error t (Str8 append "Font \\" (cell-name u) "=" name " not loadable: Metric (TFM) file not found")))
                  (tx! t t-font-count (int+ 1 (tx t t-font-count)))
                  (fonts set! (tx t t-font-count) (tfm-load name file size))
                  (tx t t-font-count))
                ((tx t t-find-font) name)))
             (#t loaded))
      u)))

; N times X, and X over N, as TeX works them (tex.web 105, 106).
; \advance, \multiply or \divide, OP, of a whole number (tex.web 1236).
(def %overflow (fn (_ t got) (if (null? got) (tex-error t "Arithmetic overflow") got)))

; The cell \advance, \multiply or \divide is to change, and its kind:
; (KIND . CELL), the kind 0 a whole number, 1 a dimension, 2 glue.
(def %variable
  (fn (_ t)
    (get-x-token t)
    (def cmd (tx t t-cmd))
    (match ((int= cmd c-assign-int) (pair 0 (tx t t-chr)))
           ((int= cmd c-assign-dimen) (pair 1 (tx t t-chr)))
           ((int= cmd c-assign-glue) (pair 2 (tx t t-chr)))
           ((int= cmd c-register)
             ((fn (_ kind) (pair kind (vref (scan-eight-bit-int t) (registers t kind)))) (tx t t-chr)))
           (#t (tex-missing t "arithmetic on what is not a number, a dimension or glue")))))

; Glue G and glue OLD added: the widths add, and of the stretch and of
; the shrink the higher order of infinity wins (tex.web 1239).
(def %glue-sum
  (fn (_ g old)
    (def part
      (fn (_ amount order old-amount old-order)
        ((fn (_ order)
           (match ((int= order old-order) (pair (int+ amount old-amount) order))
                  ((if (int< order old-order) (not (int= old-amount 0)) #f) (pair old-amount old-order))
                  (#t (pair amount order))))
         (if (int= amount 0) 0 order))))
    ((fn (_ stretch shrink)
       (spec-make (int+ (spec-width g) (spec-width old)) (first stretch) (first shrink) (rest stretch) (rest shrink)))
     (part (spec-stretch g) (spec-stretch-order g) (spec-stretch old) (spec-stretch-order old))
     (part (spec-shrink g) (spec-shrink-order g) (spec-shrink old) (spec-shrink-order old)))))

; \advance, \multiply and \divide (tex.web 1236-1240).  A product or a
; quotient past what its kind can hold is TeX's arithmetic overflow, and
; so is a dimension's sum; a whole number's sum is not checked.
(def %arithmetic!
  (fn (_ t op def!)
    (def variable (%variable t))
    (def kind (first variable))
    (def cell (rest variable))
    (def old (cell-value cell))
    (scan-keyword t "by")
    (def! cell (cell-cmd cell)
      (match
        ((int= op c-advance)
          (match ((int= kind 0) (int+ old (scan-int t)))
                 ((int= kind 1)
                   ((fn (_ sum)
                      (when (if (int< 1073741823 sum) #t (int< sum -1073741823)) (tex-error t "Arithmetic overflow"))
                      sum)
                    (int+ old (scan-normal-dimen t))))
                 (#t (%glue-sum (scan-glue t) old))))
        (#t
          ((fn (_ n)
             (def one
               (fn (_ x most)
                 (%overflow t (if (int= op c-multiply) (nx-plus-y x n 0 most) (x-over-n x n)))))
             (match ((int= kind 0) (one old 2147483647))
                    ((int= kind 1) (one old 1073741823))
                    (#t (spec-make (one (spec-width old) 1073741823) (one (spec-stretch old) 1073741823)
                                   (one (spec-shrink old) 1073741823)
                                   (spec-stretch-order old) (spec-shrink-order old)))))
           (scan-int t)))))))

; The glue \hfil, \hfill, \hss and \hfilneg add, by the command's number,
; and with 4 the glue that follows \hskip (tex.web 1058-1060).
(def %fil-glue (spec-make 0 65536 0 1 0))
(def %fill-glue (spec-make 0 65536 0 2 0))
(def %ss-glue (spec-make 0 65536 65536 1 1))
(def %fil-neg-glue (spec-make 0 -65536 0 1 0))
(def %hskip-glue
  (fn (_ t which)
    (match ((int= which 0) %fil-glue) ((int= which 1) %fill-glue) ((int= which 2) %ss-glue)
           ((int= which 3) %fil-neg-glue) (#t (scan-glue t)))))

; \catcode, \sfcode: a character's code is set (tex.web 1232).
(def %code!
  (fn (_ t def!)
    (def table (tx t t-chr))
    (def c (scan-char-num t))
    (scan-optional-equals t)
    (def n (scan-int t))
    (def most (if (eq? table (lit cat)) 15 32767))
    (when (if (int< n 0) #t (int< most n))
      (tex-error t (Str8 append "Invalid code (" (Str8 str n) "), should be in the range 0.." (Str8 str most))))
    (def! (vref c (tx t (if (eq? table (lit cat)) t-cats t-sfs))) 0 n)))

; \def, \gdef, \edef or \xdef, KIND 0 to 3, with the prefixes PREFIXES
; (tex.web 1218).
(def %def!
  (fn (_ t kind prefixes global?)
    (def cell (%r-token t))
    (def toks (scan-toks t #t (not (int< kind 2)) (cs-string t cell)))
    (def cmd (int+ c-call (int% prefixes 4)))
    (match ((if global? #t (if (int= 1 (int% kind 2)) (not (int< (int-par t i-global-defs) 0)) #f))
             (define-global! t cell cmd toks))
           (#t (define! t cell cmd toks)))))

; \let, and \futurelet when FUTURE?: a control sequence is given the
; meaning of a token (tex.web 1221).
(def %let!
  (fn (_ t future? def!)
    (def cell (%r-token t))
    (match
      (future?
        (do (get-next t)
            ((fn (_ tok) (get-next t) (back-input! t) (back-token! t tok)) (tx t t-tok))))
      (#t
        (do ((fn (self) (get-next t) (when (int= (tx t t-cmd) c-spacer) (self))))
            (when (tok=? (tx t t-tok) 3133)
              (do (get-next t) (when (int= (tx t t-cmd) c-spacer) (get-next t)))))))
    (def! cell (tx t t-cmd) (tx t t-chr))))

; \chardef and \countdef: a control sequence is a character's number or a
; register (tex.web 1224).
(def %shorthand!
  (fn (_ t def!)
    (def kind (tx t t-chr))
    (def cell (%r-token t))
    (def! cell c-relax 256)
    (scan-optional-equals t)
    (match ((int= kind 0) (def! cell c-char-given (scan-char-num t)))
           ((int= kind 2) (def! cell c-assign-int (vref (scan-eight-bit-int t) (registers t 0))))
           ((int= kind 3) (def! cell c-assign-dimen (vref (scan-eight-bit-int t) (registers t 1))))
           ((int= kind 4) (def! cell c-assign-glue (vref (scan-eight-bit-int t) (registers t 2))))
           ((int= kind 6) (def! cell c-assign-toks (vref (scan-eight-bit-int t) (registers t 3))))
           (#t (tex-missing t "\\mathchardef and \\muskipdef")))))

; A token list is given to CELL: another register's or parameter's, or
; the tokens in braces that follow.  \output keeps its list in braces of
; its own (tex.web 1226).
(def %toks!
  (fn (_ t cell def!)
    (scan-optional-equals t)
    (get-non-blank-non-relax t)
    (def cmd (tx t t-cmd))
    (def from
      (match ((int= cmd c-toks-register) (vref (scan-eight-bit-int t) (registers t 3)))
             ((int= cmd c-assign-toks) (tx t t-chr))
             (#t ())))
    (match
      ((not (null? from)) (def! cell 0 (cell-value from)))
      (#t
        (do (back-input! t)
            ((fn (_ body)
               (def! cell 0
                 (match ((null? body) ())
                        ((obj-same? cell (toks-cell t k-output)) (pair 379 (List append body (list 637))))
                        (#t body))))
             (scan-toks t #f #f "")))))))

; The assignment the token last read begins, after \global, \long and
; \outer, which are 4, 1 and 2 (tex.web 1211).
(def %prefixed!
  (fn (_ t)
    (def prefixes
      ((fn (self a)
         (match
           ((int= (tx t t-cmd) c-prefix)
             ((fn (_ a)
                (get-non-blank-non-relax t)
                (unless (int< c-max-non-prefixed (tx t t-cmd)) (tex-error t "You can't use a prefix with that"))
                (self a))
              (if (int= 0 (int% (int/ a (tx t t-chr)) 2)) (int+ a (tx t t-chr)) a)))
           (#t a)))
       0))
    (def cmd (tx t t-cmd))
    (when (if (int= cmd c-def) #f (not (int= 0 (int% prefixes 4))))
      (tex-error t "You can't use \\long or \\outer with that"))
    (def global?
      ((fn (_ g) (if (int< g 0) #f (if (int< 0 g) #t (not (int< prefixes 4))))) (int-par t i-global-defs)))
    (def def!
      (fn (_ cell cmd value) (if global? (define-global! t cell cmd value) (define! t cell cmd value))))
    (match
      ((int= cmd c-assign-int)
        ((fn (_ cell) (scan-optional-equals t) (def! cell 0 (scan-int t))) (tx t t-chr)))
      ((int= cmd c-assign-toks) (%toks! t (tx t t-chr) def!))
      ((int= cmd c-toks-register) ((fn (_ cell) (%toks! t cell def!)) (vref (scan-eight-bit-int t) (registers t 3))))
      ((int= cmd c-assign-dimen)
        ((fn (_ cell) (scan-optional-equals t) (def! cell 0 (scan-normal-dimen t))) (tx t t-chr)))
      ((int= cmd c-set-box)
        ((fn (_ n) (scan-optional-equals t) (%scan-box! t (int+ %box-flag (if global? (int+ n 256) n))))
         (scan-eight-bit-int t)))
      ; \wd, \ht and \dp change the box itself, whatever the group, and a
      ; void register stays void (tex.web 1247).
      ((int= cmd c-set-box-dimen)
        ((fn (_ which)
           ((fn (_ cell)
              (scan-optional-equals t)
              ((fn (_ size) (unless (null? (cell-value cell)) (vset! which size (cell-value cell))))
               (scan-normal-dimen t)))
            (vref (scan-eight-bit-int t) (tx t t-boxes))))
         (tx t t-chr)))
      ; \prevdepth and \spacefactor belong to the list being built (tex.web
      ; 1243).
      ((int= cmd c-set-aux)
        ((fn (_ which)
           (unless (int= which (if (%vertical? t) %vmode %hmode))
             (%cant t (if (int= which %vmode) "prevdepth" "spacefactor")))
           (scan-optional-equals t)
           (match ((int= which %vmode) (%prev-depth! t (scan-normal-dimen t)))
                  (#t ((fn (_ n)
                         (when (if (int< n 1) #t (int< 32767 n)) (tex-error t "Bad space factor"))
                         (%space-factor! t n))
                       (scan-int t)))))
         (tx t t-chr)))
      ((int= cmd c-assign-glue)
        ((fn (_ cell) (scan-optional-equals t) (def! cell 0 (scan-glue t))) (tx t t-chr)))
      ((int= cmd c-register)
        ((fn (_ kind)
           ((fn (_ cell)
              (scan-optional-equals t)
              (def! cell 0
                (match ((int= kind 0) (scan-int t)) ((int= kind 1) (scan-normal-dimen t)) (#t (scan-glue t)))))
            (vref (scan-eight-bit-int t) (registers t kind))))
         (tx t t-chr)))
      ((if (int< cmd c-advance) #f (not (int< c-divide cmd))) (%arithmetic! t cmd def!))
      ((int= cmd c-def-code) (%code! t def!))
      ((int= cmd c-set-font) (def! (tx t t-cur-font) 0 (tx t t-chr)))
      ((int= cmd c-def-font) (%new-font! t def!))
      ((int= cmd c-def) (%def! t (tx t t-chr) prefixes global?))
      ((int= cmd c-let) (%let! t (int= (tx t t-chr) 1) def!))
      ((int= cmd c-shorthand-def) (%shorthand! t def!))
      (#t (tex-missing t "every assignment")))))

; --- the commands ------------------------------------------------------------

; One command read and obeyed (tex.web 1045).
(def %step!
  (fn (_ t)
    (tick! t)
    (get-x-token t)
    (def cmd (tx t t-cmd))
    (def character? (if (int= cmd c-letter) #t (if (int= cmd c-other-char) #t (int= cmd c-char-given))))
    (match
      ((int= cmd c-relax) ())
      ((int= cmd c-spacer) (when (%horizontal? t) (%space! t)))
      (character? (if (%horizontal? t) (%characters! t (tx t t-chr)) (tex-missing t "paragraphs")))
      ((int= cmd c-char-num) (if (%horizontal? t) (%characters! t (scan-char-num t)) (tex-missing t "paragraphs")))
      ((int= cmd c-ex-space)
        (if (%horizontal? t) ((fn (_ sf) (%space-factor! t 1000) (%space! t) (%space-factor! t sf)) (%space-factor t))
            (tex-missing t "paragraphs")))
      ((int= cmd c-left-brace) (group-begin! t %simple-group ()))
      ((int= cmd c-right-brace) (%right-brace! t))
      ((int= cmd c-begin-group) (group-begin! t %semi-simple-group ()))
      ((int= cmd c-end-group)
        (match ((null? (group-code t)) (tex-error t "Extra \\endgroup"))
               ((int= (group-code t) %semi-simple-group) (group-end! t))
               (#t (tex-error t "Extra \\endgroup"))))
      ((int= cmd c-end-cs-name) (tex-error t "Extra \\endcsname"))
      ((int= cmd c-kern)
        (if (if (%horizontal? t) #t (%vertical? t)) (%append! t (kern-node (scan-normal-dimen t)))
            (tex-missing t "math")))
      ((int= cmd c-vskip)
        (if (%vertical? t) ((fn (_ g) (%append! t (glue-node g))) (%hskip-glue t (tx t t-chr)))
            (tex-error t "Missing } inserted")))
      ((int= cmd c-hrule)
        (if (%vertical? t) (do (%append! t (%rule-spec t #f)) (%prev-depth! t %ignore-depth))
            (tex-error t "You can't use `\\hrule' here except with leaders")))
      ((int= cmd c-vrule)
        (if (%horizontal? t) (do (%append! t (%rule-spec t #t)) (%space-factor! t 1000))
            (tex-missing t "paragraphs")))
      ; \moveleft and \moveright shift a box in a vertical list, \raise
      ; and \lower one in a horizontal list (tex.web 1073).
      ((int= cmd c-hmove)
        ((fn (_ left?)
           (unless (%vertical? t) (%cant t (if left? "moveleft" "moveright")))
           ((fn (_ by) (%scan-box! t (if left? (int- 0 by) by))) (scan-normal-dimen t)))
         (int= (tx t t-chr) 1)))
      ((int= cmd c-vmove)
        ((fn (_ up?)
           (unless (%horizontal? t) (%cant t (if up? "raise" "lower")))
           ((fn (_ by) (%scan-box! t (if up? (int- 0 by) by))) (scan-normal-dimen t)))
         (int= (tx t t-chr) 1)))
      ((int= cmd c-un-hbox) (if (%horizontal? t) (%unpackage! t n-hlist) (tex-missing t "paragraphs")))
      ((int= cmd c-un-vbox) (if (%vertical? t) (%unpackage! t n-vlist) (tex-error t "Missing } inserted")))
      ((int= cmd c-hskip)
        (if (%horizontal? t) ((fn (_ g) (%append! t (glue-node g))) (%hskip-glue t (tx t t-chr)))
            (tex-missing t "paragraphs")))
      ; \par ends no paragraph inside an \hbox, and between paragraphs
      ; there is none to end.
      ((if (int= cmd c-par-end) (not (null? (tx t t-cs))) #f) ())
      ((if (int= cmd c-stop) (not (null? (tx t t-cs))) #f)
        (match ((int= (%mode t) %vmode) (tx! t t-done #t))
               (#t (tex-error t "Missing } inserted"))))
      ((int= cmd c-make-box) (%begin-box! t 0))
      ((int= cmd c-leader-ship)
        (do (unless (int= (tx t t-chr) 99) (tex-missing t "leaders"))
            (get-non-blank-non-relax t)
            (unless (int= (tx t t-cmd) c-make-box) (tex-error t "A <box> was supposed to be here"))
            (%begin-box! t %to-page)))
      ((int< c-max-non-prefixed cmd) (%prefixed! t))
      (#t (tex-missing t (Str8 append "the command numbered " (Str8 str cmd)))))))

; --- a run -------------------------------------------------------------------

; A run of IniTeX, its primitives defined: FIND-FONT, DATE and OPEN-INPUT as
; tex-make takes them, and SINK the function the DVI file's bytes are given to.
(def tex-new
  (fn (_ find-font date sink open-input)
    (def t (tex-make find-font date open-input))
    (primitive! t "relax" c-relax 256)
    (primitive! t "par" c-par-end 256)
    (tx! t t-par (cs-cell t "par"))
    (primitive! t "end" c-stop 0)
    (primitive! t " " c-ex-space 0)
    (primitive! t "char" c-char-num 0)
    (primitive! t "catcode" c-def-code (lit cat))
    (primitive! t "font" c-def-font 0)
    (primitive! t "nullfont" c-set-font 0)
    (primitive! t "shipout" c-leader-ship 99)
    (primitive! t "hbox" c-make-box (int+ 4 %hmode))
    (primitive! t "vbox" c-make-box (int+ 4 %vmode))
    (primitive! t "vtop" c-make-box 4)
    (primitive! t "box" c-make-box 0)
    (primitive! t "copy" c-make-box 1)
    (primitive! t "lastbox" c-make-box 2)
    (primitive! t "vsplit" c-make-box 3)
    (primitive! t "setbox" c-set-box 0)
    (primitive! t "wd" c-set-box-dimen 1)
    (primitive! t "dp" c-set-box-dimen 2)
    (primitive! t "ht" c-set-box-dimen 3)
    (primitive! t "moveleft" c-hmove 1)
    (primitive! t "moveright" c-hmove 0)
    (primitive! t "raise" c-vmove 1)
    (primitive! t "lower" c-vmove 0)
    (primitive! t "unhbox" c-un-hbox 0)
    (primitive! t "unhcopy" c-un-hbox 1)
    (primitive! t "unvbox" c-un-vbox 0)
    (primitive! t "unvcopy" c-un-vbox 1)
    (primitive! t "vfil" c-vskip 0)
    (primitive! t "vfill" c-vskip 1)
    (primitive! t "vss" c-vskip 2)
    (primitive! t "vfilneg" c-vskip 3)
    (primitive! t "vskip" c-vskip 4)
    (primitive! t "hrule" c-hrule 0)
    (primitive! t "vrule" c-vrule 0)
    (primitive! t "prevdepth" c-set-aux %vmode)
    (primitive! t "spacefactor" c-set-aux %hmode)
    (primitive! t "sfcode" c-def-code (lit sf))
    (primitive! t "count" c-register 0)
    (primitive! t "dimen" c-register 1)
    (primitive! t "skip" c-register 2)
    (primitive! t "toks" c-toks-register 0)
    (primitive! t "input" c-input 0)
    (primitive! t "endinput" c-input 1)
    (primitive! t "kern" c-kern 1)
    (primitive! t "hfil" c-hskip 0)
    (primitive! t "hfill" c-hskip 1)
    (primitive! t "hss" c-hskip 2)
    (primitive! t "hfilneg" c-hskip 3)
    (primitive! t "hskip" c-hskip 4)
    (primitive! t "advance" c-advance 0)
    (primitive! t "multiply" c-multiply 0)
    (primitive! t "divide" c-divide 0)
    (primitive! t "begingroup" c-begin-group 0)
    (primitive! t "endgroup" c-end-group 0)
    (primitive! t "endcsname" c-end-cs-name 0)
    (primitive! t "expandafter" c-expand-after 0)
    (primitive! t "noexpand" c-no-expand 0)
    (primitive! t "csname" c-cs-name 0)
    (primitive! t "the" c-the 0)
    ; The value is the place in the list, from 0, where that matters.
    (def all!
      (fn (_ cmd from names)
        ((fn (self l n) (unless (null? l) (do (primitive! t (first l) cmd n) (self (rest l) (int+ n 1))))) names from)))
    (all! c-prefix 1 (list "long" "outer"))
    (primitive! t "global" c-prefix 4)
    (all! c-def 0 (list "def" "gdef" "edef" "xdef"))
    (all! c-let 0 (list "let" "futurelet"))
    (all! c-shorthand-def 0 (list "chardef" "mathchardef" "countdef" "dimendef" "skipdef" "muskipdef" "toksdef"))
    (all! c-convert 0 (list "number" "romannumeral" "string" "meaning" "fontname" "jobname"))
    (all! c-if-test 0
      (list "if" "ifcat" "ifnum" "ifdim" "ifodd" "ifvmode" "ifhmode" "ifmmode" "ifinner" "ifvoid" "ifhbox"
            "ifvbox" "ifx" "ifeof" "iftrue" "iffalse" "ifcase"))
    (all! c-fi-or-else 2 (list "fi" "else" "or"))
    (tx! t t-expand tex-expand)
    (tx! t t-nest (list (Vector of %vmode () %ignore-depth)))
    (tx! t t-dvi (dvi-make sink))
    t))

; The run T obeys its input to \end, and the DVI file is finished: #t when
; there is one, #f when no page was shipped.
(def tex-run!
  (fn (_ t)
    ((fn (self) (unless (tx t t-done) (do (%step! t) (self)))))
    (dvi-finish! (tx t t-dvi) (int-par t i-mag))))

(provide tex/build tex-new tex-run!)
