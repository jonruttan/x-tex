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
; mode a paragraph or the inside of an \hbox.  The lists being built nest,
; and each is a frame, a vector (MODE NODES AUX PREV-GRAF): TeX's number
; for the mode, negative inside a box, the nodes most recent first, the
; space factor in horizontal mode, and the lines of the last paragraph.
;
; What is obeyed so far is what builds boxes and paragraphs in them, and
; what plain.tex does as it is read: assignments of every kind but those
; of math's own, boxes and rules, glue, kerns, penalties and
; discretionaries, the words a run says, and \end.  What is put on the
; outermost list goes to the page builder, tex/page, and a page it has
; ready to the output routine, which is begun and ended here.  A command
; not written yet stops the run saying what x-tex does not yet have.
(module tex/build)

(import tex/vec vref vset!)
(import x/type/dict)
(import tex/arith xn-over-d nx-plus-y x-over-n scaled-string real-times-round)
(import tex/state
  c-relax c-left-brace c-right-brace c-math-shift c-tab-mark c-car-ret c-mac-param c-sup-mark
  c-sub-mark c-spacer c-letter c-other-char c-par-end c-stop c-char-num c-make-box c-leader-ship
  c-ex-space c-char-given c-max-non-prefixed c-assign-int c-def-code c-set-font c-def-font
  c-max-command c-begin-group c-end-group c-end-cs-name c-register c-advance c-multiply c-divide
  c-prefix c-let c-shorthand-def c-def c-expand-after c-no-expand c-if-test c-fi-or-else
  c-cs-name c-convert c-the c-call t-expand t-frozen-relax tick! tok=? i-global-defs c-hskip
  c-kern c-assign-dimen c-assign-glue t-dimens t-glues g-space-skip g-xspace-skip dimen-par
  glue-par registers spec-make spec-width spec-stretch spec-shrink spec-stretch-order
  spec-shrink-order spec-zero c-input c-toks-register c-assign-toks k-output k-every-hbox
  toks-cell c-hmove c-vmove c-un-hbox c-un-vbox c-vskip c-vrule c-hrule c-set-aux c-set-box-dimen
  c-set-box t-boxes d-line-skip-limit d-box-max-depth g-line-skip g-baseline-skip k-every-vbox
  c-remove-item c-ignore-spaces c-penalty c-start-par c-ital-corr c-case-shift c-message
  c-extension c-math-given c-last-item c-assign-mu-glue c-assign-font-dimen c-assign-font-int
  c-def-family c-hyph-data t-fams t-font-ids t-font-ints t-terminal code-table code-of
  i-default-hyphen-char i-default-skew-char c-after-assignment c-after-group t-after-token
  t-after-group i-new-line-char d-par-indent group-after! c-discretionary c-set-prev-graf
  c-set-shape t-par-shape i-widow-penalty i-looseness i-left-hyphen-min i-right-hyphen-min
  d-hsize d-hang-indent g-par-skip k-every-par c-set-page-dimen c-set-page-int c-mark c-insert
  c-vadjust t-page c-top-bot-mark d-split-max-depth g-split-top-skip i-floating-penalty c-endv
  c-halign c-valign c-no-align c-omit t-aligns t-endv g-tab-skip k-every-cr c-delim-num
  c-math-char-num c-mskip c-mkern c-math-accent c-eq-no c-left-right c-math-comp c-limit-switch
  c-above c-math-style c-math-choice c-non-script c-vcenter c-radical i-display-widow-penalty
  i-pre-display-penalty i-post-display-penalty i-fam d-math-surround d-pre-display-size
  d-display-width d-display-indent g-above-display-skip g-below-display-skip
  g-above-display-short-skip g-below-display-short-skip k-every-math k-every-display t-ints
  t-null-cs t-fonts t-font-count t-cur-font t-cmd t-chr t-cs t-tok t-align t-nest t-dvi
  t-find-font t-font-glue t-par t-done tx tx! cell-make cell-cmd cell-value cell-name cell-code
  tex-error tex-missing group-begin! group-code group-end! define! define-global! cs-cell
  active-cell primitive! i-mag i-max-dead-cycles i-hang-after int-par sf-code tex-make)
(import tex/mouth get-next back-input! back-token! back-list! template-input!)
(import x/codec/bytes)
(import tex/scan get-x-token get-non-blank get-non-blank-non-relax scan-optional-equals scan-left-brace scan-keyword
        scan-four-bit-int scan-fifteen-bit-int scan-font-ident scan-font-dimen font-param
        scan-int scan-char-num scan-eight-bit-int scan-file-name scan-normal-dimen scan-glue scan-dimen
        font-param-count)
(import tex/expand tex-expand scan-toks cs-string tokens-string)
(import tex/tfm tfm-load tfm-name tfm-design-size tfm-size tfm-char? tfm-italic tfm-lig-kern tfm-width)
(import tex/dvi dvi-make dvi-finish!)
(import tex/box n-hlist n-vlist n-char n-ligature n-glue n-kern n-penalty node-kind char-node ligature-node kern-node
        glue-spec glue-node rule-node rule-running penalty-node null-box
        box-height box-depth box-list box-copy box-vtop! hpack vpack ship-out n-disc explicit-kern-node disc-node
        ins-node mark-node adjust-node special-node box-migrate leader-node n-rule n-unset box-width box-unset box-set math-node
        n-math)
(import tex/par line-break)
(import tex/math math-to-hlist noad-make field-make field-copy! fraction-make style-node choice-node null-delimiter
        math-default mu-glue cond-math-glue n-ord n-op n-inner n-radical n-under n-over n-accent n-vcenter n-left
        n-right)
(import tex/hyph hyph-ready? hyph-language hyph-pattern! hyph-exception!)
(import tex/page page-make page-build! page-output-active! page-dead-cycles page-dead-cycles!
        page-insert-penalties! page-empty? page-dimen! page-take-held! page-vsplit!)
(import x/core/doors int+ int- int* int/ int% int< int= str-byte-len str-byte-ref str-byte-sub char->int obj-same?)

(def %vmode 1)
(def %hmode 102)

; The kinds of group.
(def %simple-group 1)
(def %hbox-group 2)
(def %vbox-group 4)
(def %vtop-group 5)
(def %semi-simple-group 14)
(def %disc-group 10)
(def %output-group 8)
(def %adjusted-hbox-group 3)
(def %insert-group 11)

; Where a finished box goes, as TeX numbers it (tex.web 1071): below
; %box-flag onto the current list, shifted by that much; from %box-flag
; into a box register, 256 further on for every level of grouping; and
; %to-page out as a page.
(def %box-flag 1073741824)
(def %to-page 1073742336)
; From %leaders it is what fills the glue to come: 0 more for \leaders,
; 1 for \cleaders and 2 for \xleaders.
(def %leaders 1073742337)

; A vertical list's depth so far when its next box is to be set close
; under the last, whatever \baselineskip says (tex.web 212).
(def %ignore-depth -65536000)

; --- the list being built ----------------------------------------------------
(def %frame (fn (_ t) (first (tx t t-nest))))
(def %mode (fn (_ t) (vref 0 (%frame t))))
(def %horizontal? (fn (_ t) ((fn (_ m) (if (int= m %hmode) #t (int= m (int- 0 %hmode)))) (%mode t))))
(def %vertical? (fn (_ t) ((fn (_ m) (if (int= m %vmode) #t (int= m (int- 0 %vmode)))) (%mode t))))
; A list being built is (MODE NODES AUX PREV-GRAF), its nodes most recent
; first.  A vertical list keeps the depth of its last box where a
; horizontal one keeps its space factor, and the lines of the paragraph
; last broken into it where a paragraph keeps what it is hyphenated by,
; (LANGUAGE LEFT RIGHT): its language and the fewest letters before and
; after a break, as they were when it began (tex.web 1091).
(def %prev-depth (fn (_ t) (vref 2 (%frame t))))
(def %prev-depth! (fn (_ t d) (vset! 2 d (%frame t))))

; TeX's words for a command the mode does not allow (tex.web 1050).
(def %cant
  (fn (_ t name)
    (tex-error t
      (Str8 append "You can't use `\\" name "' in "
        ((fn (_ m) (match ((int= m %vmode) "vertical") ((int= m (int- 0 %vmode)) "internal vertical")
                          ((int= m %hmode) "horizontal") ((int= m 203) "display math") ((int= m -203) "math")
                          (#t "restricted horizontal")))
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
    (def hyphen (vref 0 ((tx t t-font-ints) get f)))
    ; In a paragraph a line may break after the font's hyphen, the last
    ; character put down or the last a ligature was made from (tex.web
    ; 1039).
    (def put! (fn (_ left)
                (%append! t (match ((null? (rest left)) (char-node f (first left)))
                                   (#t (ligature-node f (first left) (List reverse (rest left))))))
                (when (if (int< 0 (%mode t)) (int= hyphen (if (null? (rest left)) (first left) (first (rest left)))) #f)
                  (%append! t (disc-node () () ())))))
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
    ; A paragraph whose language changes part way has a node that says so
    ; (tex.web 1376).
    (when (int< 0 (%mode t))
      (unless (int= (hyph-language t) (first (vref 3 (%frame t))))
        (tex-missing t "a change of \\language inside a paragraph")))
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
    (def param (fn (_ n) (font-param t f n)))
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

; What a paragraph's shape is until something says otherwise, set for the
; group a vertical box makes (tex.web 1070).
(def %normal-paragraph!
  (fn (_ t)
    ((fn (_ looseness hang-after hang-indent shape)
       (unless (int= 0 (cell-value looseness)) (define! t looseness 0 0))
       (unless (int= 1 (cell-value hang-after)) (define! t hang-after 0 1))
       (unless (int= 0 (cell-value hang-indent)) (define! t hang-indent 0 0))
       (unless (null? (cell-value shape)) (define! t shape 0 ())))
     (vref i-looseness (tx t t-ints)) (vref i-hang-after (tx t t-ints)) (vref d-hang-indent (tx t t-dimens))
     (tx t t-par-shape))))

; A page is ready in \box255.  With no \output it is shipped out as it
; is; else the output routine begins, a group and a vertical list of its
; own, its tokens read next.  #t when a routine has begun (tex.web
; 1023-1025).
(def %output!
  (fn (_ t)
    ((fn (_ routine)
       (match
         ((null? routine)
           ((fn (_ cell)
              ((fn (_ box)
                 (vset! 2 () cell)
                 (unless (null? box) (do (ship-out t box) (page-dead-cycles! t 0)))
                 #f)
               (cell-value cell)))
            (vref 255 (tx t t-boxes))))
         ((not (int< (page-dead-cycles t) (int-par t i-max-dead-cycles)))
           (tex-error t (Str8 append "Output loop---" (Str8 str (page-dead-cycles t)) " consecutive dead cycles")))
         (#t
           (do (page-output-active! t #t)
               (page-dead-cycles! t (int+ (page-dead-cycles t) 1))
               (tx! t t-nest (pair (Vector of (int- 0 %vmode) () %ignore-depth 0) (tx t t-nest)))
               (back-list! t routine)
               (group-begin! t %output-group ())
               (%normal-paragraph! t)
               (scan-left-brace t)
               #t))))
     (cell-value (toks-cell t k-output)))))

; What waits on the outermost list moves to the page (tex.web 994).
(def %build-page! (fn (_ t) (page-build! t (fn (_) (%output! t)))))


; The glue \hfil, \hfill, \hss and \hfilneg add, by the command's number,
; and with 4 the glue that follows \hskip (tex.web 1058-1060).
(def %fil-glue (spec-make 0 65536 0 1 0))
(def %fill-glue (spec-make 0 65536 0 2 0))
(def %ss-glue (spec-make 0 65536 65536 1 1))
(def %fil-neg-glue (spec-make 0 -65536 0 1 0))
(def %hskip-glue
  (fn (_ t which)
    (match ((int= which 0) %fil-glue) ((int= which 1) %fill-glue) ((int= which 2) %ss-glue)
           ((int= which 3) %fil-neg-glue) (#t (scan-glue t 2)))))

; The box BOX, or nil for a void one, is finished and goes WHERE it was
; bound (tex.web 1075).
(def %box-end-with!
  (fn (_ t where box moved)
    (match
      ((int< where %box-flag)
        (unless (null? box)
          (do (vset! 4 where box)
              (match ((%vertical? t)
                       (do (%append-to-vlist! t box)
                           ((fn (each l) (unless (null? l) (do (%append! t (first l)) (each (rest l))))) moved)
                           (when (int< 0 (%mode t)) (%build-page! t))))
                     ; A box in a formula is an ordinary symbol (tex.web 1076).
                     ((%math? t) ((fn (_ n) (vset! 0 2 (vref 1 n)) (vset! 1 box (vref 1 n)) (%append! t n)) (noad-make n-ord)))
                     (#t (do (%space-factor! t 1000) (%append! t box)))))))
      ((int< where %to-page)
        ((fn (_ n)
           (if (int< n 256) (define! t (vref n (tx t t-boxes)) 0 box)
               (define-global! t (vref (int- n 256) (tx t t-boxes)) 0 box)))
         (int- where %box-flag)))
      ((null? box) ())
      ; Leaders are the box or rule of the glue that follows them, which
      ; is to be glue of the list they are in (tex.web 1078).
      ((int< %to-page where)
        (do (get-non-blank-non-relax t)
            (if (if (int= (tx t t-cmd) c-vskip) (%vertical? t) (if (int= (tx t t-cmd) c-hskip) (not (%vertical? t)) #f))
                (%append! t (leader-node (%hskip-glue t (tx t t-chr)) (int+ 1 (int- where %leaders)) box))
                (tex-error t "Leaders not followed by proper glue"))))
      (#t (do (ship-out t box) (page-dead-cycles! t 0))))))
(def %box-end! (fn (_ t where box) (%box-end-with! t where box ())))

; A box begins, or one is taken from a register, to go WHERE (tex.web
; 1079-1084).  The command's number says which: 0 \box, 1 \copy, 2 \lastbox, 4 \vtop,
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
      ; \lastbox takes the box the list ends with off it, unshifted, and
      ; is void when it ends with anything else (tex.web 1080).
      ((int= which 2)
        ((fn (_ f)
           (when (if (int= (vref 0 f) %vmode) (null? (vref 1 f)) #f) (%cant t "lastbox"))
           (when (%math? t) (%cant t "lastbox"))
           ((fn (_ l)
              (match ((if (null? l) #f (int< (node-kind (first l)) 2))
                       (do (vset! 1 (rest l) f)
                           (vset! 4 0 (first l))
                           (%box-end! t where (first l))))
                     (#t (%box-end! t where ()))))
            (vref 1 f)))
         (%frame t)))
      ; \vsplit takes the top of a box, as high as is asked (tex.web 1082).
      ((int= which 3)
        ((fn (_ n)
           (unless (scan-keyword t "to") (tex-error t "Missing `to' inserted"))
           (%box-end! t where (page-vsplit! t n (scan-normal-dimen t))))
         (scan-eight-bit-int t)))
      (#t
        ((fn (_ horizontal?)
           ; (EXACTLY? . SIZE): the box's width or height, or how much
           ; more than its contents' it is to be (tex.web 645).
           (def spec
             (match ((scan-keyword t "to") (pair #t (scan-normal-dimen t)))
                    ((scan-keyword t "spread") (pair #f (scan-normal-dimen t)))
                    (#t (pair #f 0))))
           ; An \hbox made for a vertical list gives that list its
           ; insertions, marks and \vadjust material (tex.web 1083).
           (group-begin! t (match (horizontal? (if (if (int< where %box-flag) (%vertical? t) #f) %adjusted-hbox-group %hbox-group))
                                  ((int= which 4) %vtop-group) (#t %vbox-group))
                         (list where (first spec) (rest spec)))
           (scan-left-brace t)
           (unless horizontal? (%normal-paragraph! t))
           (tx! t t-nest
             (pair (if horizontal? (Vector of (int- 0 %hmode) () 1000 0) (Vector of (int- 0 %vmode) () %ignore-depth 0))
                   (tx t t-nest)))
           ; \everyhbox or \everyvbox is read first in the box.
           ((fn (_ every) (unless (null? every) (back-list! t every)))
            (cell-value (toks-cell t (if horizontal? k-every-hbox k-every-vbox)))))
         (int= which (int+ 4 %hmode)))))))

; The box that must come next goes WHERE (tex.web 1084).
(def %scan-box!
  (fn (_ t where)
    (get-non-blank-non-relax t)
    (match ((int= (tx t t-cmd) c-make-box) (%begin-box! t where))
           ; Leaders may be a rule (tex.web 1084).
           ((if (int< %to-page where) (if (int= (tx t t-cmd) c-hrule) #t (int= (tx t t-cmd) c-vrule)) #f)
             (%box-end! t where (%rule-spec t (int= (tx t t-cmd) c-vrule))))
           (#t (tex-error t "A <box> was supposed to be here")))))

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

; A group ends, and the tokens \aftergroup kept for its end are read
; next, first said first (tex.web 326).
(def %unsave!
  (fn (_ t)
    ((fn (_ words)
       ((fn (_ after) (unless (null? after) (do (tx! t t-after-group ()) (back-list! t after))))
        (tx t t-after-group))
       words)
     (group-end! t))))

; --- paragraphs --------------------------------------------------------------

; The frame of a paragraph's horizontal list, NODES in it: the space
; factor 1000, and what its words are hyphenated by (tex.web 1091).
(def %hmode-frame
  (fn (_ t nodes)
    (Vector of %hmode nodes 1000
            ((fn (_ least) (list (hyph-language t) (least i-left-hyphen-min) (least i-right-hyphen-min)))
             (fn (_ i) ((fn (_ n) (match ((int< n 1) 1) ((int< 63 n) 63) (#t n))) (int-par t i)))))))

; A paragraph begins in the vertical list being built, after \parskip
; when the list is the page's or has anything in it: a horizontal list, begun with an empty
; box \parindent wide when INDENT?, and \everypar read first (tex.web
; 1091).  A paragraph on the page itself lets what waits there move to
; the page first.
(def %new-graf!
  (fn (_ t indent?)
    (def f (%frame t))
    (vset! 3 0 f)
    (when (if (int= (vref 0 f) %vmode) #t (not (null? (vref 1 f)))) (%append! t (glue-node (glue-par t g-par-skip))))
    (tx! t t-nest
      (pair (%hmode-frame t (if indent? (list (null-box (dimen-par t d-par-indent))) ()))
            (tx t t-nest)))
    ((fn (_ every) (unless (null? every) (back-list! t every))) (cell-value (toks-cell t k-every-par)))
    (when (null? (rest (rest (tx t t-nest)))) (%build-page! t))))

; What belongs in a paragraph was met in a vertical list: a paragraph
; begins, and the token is read again in it (tex.web 1090).
(def %back-to-new-graf! (fn (_ t) (back-input! t) (%new-graf! t #t)))

; The paragraph being built is broken into lines, which join the vertical
; list it is in, a penalty after each where one is called for; WIDOW is
; the penalty before the last.  The answer is the last line's box, nil
; for a paragraph with nothing in it, which leaves nothing (tex.web
; 1096).
(def %break-graf!
  (fn (_ t widow)
    (def last (Vector of ()))
    ((fn (_ recent hyph)
       (tx! t t-nest (rest (tx t t-nest)))
       (unless (null? recent)
         ((fn (_ f)
            (vset! 3
              (line-break t recent widow (vref 3 f) hyph
                (fn (_ box moved penalty)
                  (vset! 0 box last)
                  (%append-to-vlist! t box)
                  ((fn (each l) (unless (null? l) (do (%append! t (first l)) (each (rest l))))) moved)
                  (unless (int= penalty 0) (%append! t (penalty-node penalty)))))
              f))
          (%frame t))))
     (vref 1 (%frame t)) (vref 3 (%frame t)))
    (vref 0 last)))

; \par ends the paragraph being built (tex.web 1096).
(def %end-graf!
  (fn (_ t)
    (when (int= (%mode t) %hmode)
      (do (%break-graf! t (int-par t i-widow-penalty))
          (%normal-paragraph! t)))))

; What belongs in a vertical list was met in a paragraph: \par is read
; first, and then the token again (tex.web 1094).
(def %head-for-vmode!
  (fn (_ t)
    (if (int< (%mode t) 0) (tex-error t "Missing } inserted")
        (do (back-input! t) (back-token! t (tx t t-par))))))

; One of a discretionary's three lists begins, WHICH of them from 0.
(def %disc-list!
  (fn (_ t which)
    (group-begin! t %disc-group (list which))
    (scan-left-brace t)
    (tx! t t-nest (pair (Vector of (int- 0 %hmode) () 1000 0) (tx t t-nest)))))

; \- is a place a word may break with the font's hyphen, and
; \discretionary one with three lists in braces to come: what ends the
; line, what begins the next, and what stands there unbroken (tex.web
; 1117).
(def %discretionary!
  (fn (_ t)
    (match ((int= (tx t t-chr) 1)
             ((fn (_ f)
                ((fn (_ c)
                   (%append! t
                     (disc-node
                       (if (if (int= f 0) #f (if (int< c 0) #f (if (int< c 256) (tfm-char? ((tx t t-fonts) get f) c) #f)))
                           (list (char-node f c)) ())
                       () ())))
                 (vref 0 ((tx t t-font-ints) get f))))
              (cell-value (tx t t-cur-font))))
           (#t (do (%append! t (disc-node () () ())) (%disc-list! t 0))))))

; \insert and \vadjust begin a vertical list in braces: an insertion's
; is for a box numbered 0 to 254, and 255 here says \vadjust (tex.web
; 1099).
(def %insert!
  (fn (_ t)
    (def n
      (if (int= (tx t t-cmd) c-vadjust) 255
          ((fn (_ n) (if (int= n 255) (do (tex-error t "You can't \\insert255") 0) n)) (scan-eight-bit-int t))))
    (group-begin! t %insert-group (list n))
    (scan-left-brace t)
    (%normal-paragraph! t)
    (tx! t t-nest (pair (Vector of (int- 0 %vmode) () %ignore-depth 0) (tx t t-nest)))))

; A right brace ends the innermost group, and the box it closes (tex.web
; 1068, 1086).
(def %right-brace!
  (fn (_ t)
    (def code (group-code t))
    (match ((null? code) (tex-error t "Too many }'s"))
           ((int= code %simple-group) (%unsave! t))
           ; The output routine ends: \box255 is to be void, and what the
           ; routine left on its list waits ahead of what waited before
           ; (tex.web 1026).
           ((int= code %output-group)
             (do (%end-graf! t)
                 (%unsave! t)
                 (page-output-active! t #f)
                 (page-insert-penalties! t 0)
                 (unless (null? (cell-value (vref 255 (tx t t-boxes))))
                   (tex-error t "Output routine didn't use all of \\box255"))
                 ((fn (_ left)
                    (tx! t t-nest (rest (tx t t-nest)))
                    ((fn (_ bottom)
                       (vset! 1 (List append (vref 1 bottom) (List append left (List reverse (page-take-held! t)))) bottom))
                     ((fn (self l) (if (null? (rest l)) (first l) (self (rest l)))) (tx t t-nest))))
                  (vref 1 (%frame t)))
                 (%build-page! t)))
           ((int= code %adjusted-hbox-group)
             ((fn (_ words moved)
                (tx! t t-nest (rest (tx t t-nest)))
                (%box-end-with! t (first words) (hpack t (first moved) (first (rest (rest words))) (first (rest words)))
                                (rest moved)))
              (%unsave! t) (box-migrate (List reverse (vref 1 (%frame t))))))
           ; The material of an \insert or a \vadjust ends: it is a node
           ; of the list around it, an insertion's with \splittopskip,
           ; \splitmaxdepth and \floatingpenalty as they are inside it
           ; (tex.web 1100).
           ((int= code %insert-group)
             (do (%end-graf! t)
                 ((fn (_ top deep cost)
                    ((fn (_ words nodes)
                       (tx! t t-nest (rest (tx t t-nest)))
                       (%append! t
                         (if (int< (first words) 255)
                             ((fn (_ box) (ins-node (first words) (int+ (box-height box) (box-depth box)) deep top cost nodes))
                              (vpack t nodes 0 #f 1073741823))
                             (adjust-node nodes)))
                       (when (null? (rest (tx t t-nest))) (%build-page! t)))
                     (%unsave! t) (List reverse (vref 1 (%frame t)))))
                  (glue-par t g-split-top-skip) (dimen-par t d-split-max-depth) (int-par t i-floating-penalty))))
           ((int= code %hbox-group)
             ((fn (_ words nodes)
                (tx! t t-nest (rest (tx t t-nest)))
                (%box-end! t (first words) (hpack t nodes (first (rest (rest words))) (first (rest words)))))
              (%unsave! t) (List reverse (vref 1 (%frame t)))))
           ; A paragraph in a vertical box ends with the box.  The box is
           ; no deeper than \boxmaxdepth as it stands inside the box
           ; (tex.web 1086).
           ((if (int= code %vbox-group) #t (int= code %vtop-group))
             ((fn (_ most)
                (%end-graf! t)
                ((fn (_ words nodes)
                   (tx! t t-nest (rest (tx t t-nest)))
                   ((fn (_ box) (%box-end! t (first words) (if (int= code %vtop-group) (box-vtop! box) box)))
                    (vpack t nodes (first (rest (rest words))) (first (rest words)) most)))
                 (%unsave! t) (List reverse (vref 1 (%frame t)))))
              (dimen-par t d-box-max-depth)))
           ; A discretionary's list holds characters, kerns, boxes and
           ; rules, and its third no more than 255 of them (tex.web 1119).
           ((int= code %disc-group)
             ((fn (_ words nodes)
                (tx! t t-nest (rest (tx t t-nest)))
                ((fn (_ which disc count)
                   (when (if (int= which 2) (int< 255 count) #f) (tex-error t "Discretionary list is too long"))
                   (vset! (int+ which 1) nodes disc)
                   (when (int< which 2) (%disc-list! t (int+ which 1))))
                 (first words) (first (vref 1 (%frame t)))
                 ((fn (self l k)
                    (if (null? l) k
                        ((fn (_ kind)
                           (unless (if (int< kind 3) #t (if (int= kind n-kern) #t (if (int= kind n-ligature) #t (int= kind n-char))))
                             (tex-error t "Improper discretionary list"))
                           (self (rest l) (int+ k 1)))
                         (node-kind (first l)))))
                  nodes 0)))
              (%unsave! t) (List reverse (vref 1 (%frame t)))))
           ; A brace cannot end an entry of an alignment, and the one that
           ; ends \noalign's material is followed by what follows a row
           ; (tex.web 1132, 1133).
           ; A formula in braces ends: it is the field that waited for
           ; it, a lone symbol in it the field itself, and a lone accent
           ; takes the place of the noad made for the braces (tex.web
           ; 1186, 1187).
           ((int= code %math-group)
             ((fn (_ words)
                ((fn (_ field p)
                   (vset! 0 3 field)
                   (vset! 1 p field)
                   (when (if (null? p) #f (null? (rest p)))
                     ((fn (_ only f)
                        (match
                          ((int= (node-kind only) n-ord)
                            (when (if (int= 0 (vref 0 (vref 3 only))) (int= 0 (vref 0 (vref 2 only))) #f)
                              (field-copy! field (vref 1 only))))
                          ((int= (node-kind only) n-accent)
                            (when (if (null? (vref 1 f)) #f
                                      (if (int= (node-kind (first (vref 1 f))) n-ord) (obj-same? field (vref 1 (first (vref 1 f)))) #f))
                              (vset! 1 (pair only (rest (vref 1 f))) f)))
                          (#t ())))
                      (first p) (%frame t))))
                 (first words) (%fin-mlist! t ())))
              (%unsave! t)))
           ; The box of \vcenter ends (tex.web 1168).
           ((int= code %vcenter-group)
             (do (%end-graf! t)
                 ((fn (_ words nodes)
                    (tx! t t-nest (rest (tx t t-nest)))
                    ((fn (_ n)
                       (vset! 0 2 (vref 1 n))
                       (vset! 1 (vpack t nodes (first (rest words)) (first words) 1073741823) (vref 1 n))
                       (%append! t n))
                     (noad-make n-vcenter)))
                  (%unsave! t) (List reverse (vref 1 (%frame t))))))
           ; One of \mathchoice's lists ends, and the next begins (tex.web
           ; 1174).
           ((int= code %math-choice-group)
             ((fn (_ words)
                ((fn (_ p)
                   (vset! (int+ 1 (first words)) p (first (vref 1 (%frame t))))
                   (when (int< (first words) 3) (%choice-list! t (int+ 1 (first words)))))
                 (%fin-mlist! t ())))
              (%unsave! t)))
           ((int= code %math-shift-group) (tex-error t "Extra }, or forgotten $"))
           ((int= code %math-left-group) (tex-error t "Extra }, or forgotten \\right"))
           ((int= code %align-group) (tex-error t "Missing \\cr inserted"))
           ((int= code %no-align-group) (do (%end-graf! t) (%unsave! t) (%align-peek! t)))
           ((int= code %semi-simple-group) (tex-error t "Extra }, or forgotten \\endgroup"))
           (#t (tex-missing t "every kind of group")))))

; --- math --------------------------------------------------------------------

; A formula is read into a math list, in a list of mode %mmode whose
; third slot is the fraction waiting for its denominator, or nil, and is
; made boxes by tex/math when it ends (tex.web parts 34, 48).
(def %mmode 203)
(def %math-group 9)
(def %vcenter-group 12)
(def %math-choice-group 13)
(def %math-shift-group 15)
(def %math-left-group 16)
(def %math? (fn (_ t) ((fn (_ m) (if (int= m %mmode) #t (int= m (int- 0 %mmode)))) (%mode t))))

; What ends the innermost group is missing: TeX's words for it (tex.web
; 1064, 1065).
(def %off-save!
  (fn (_ t)
    ((fn (_ code)
       (tex-error t
         (match ((null? code) "Missing } inserted")
                ((int= code %semi-simple-group) "Missing \\endgroup inserted")
                ((int= code %math-shift-group) "Missing $ inserted")
                ((int= code %math-left-group) "Missing \\right. inserted")
                (#t "Missing } inserted"))))
     (group-code t))))

; A math list begins, in a group of kind CODE that keeps WORDS (tex.web
; 1136).
(def %push-math!
  (fn (_ t code words)
    (tx! t t-nest (pair (Vector of (int- 0 %mmode) () () 0) (tx t t-nest)))
    (group-begin! t code words)))

(def %max-dimen 1073741823)
(def %half (fn (_ x) (if (int= 0 (int% x 2)) (int/ x 2) (int/ (int+ x 1) 2))))

; $$ in a paragraph begins a display.  The paragraph so far is broken
; into lines, and three things are told to the display: \predisplaysize,
; how far the last of those lines reaches, or as far as can be when its
; glue stretches or shrinks, and less than nothing when there is no
; line; and \displaywidth and \displayindent, the size and the place of
; the line the display takes, the third after that one (tex.web
; 1145-1149).
(def %init-display!
  (fn (_ t)
    (def just
      (if (null? (vref 1 (%frame t))) (do (tx! t t-nest (rest (tx t t-nest))) ())
          (%break-graf! t (int-par t i-display-widow-penalty))))
    (def reach
      (fn (_)
        ((fn (self l v w)
           (if (null? l) w
               ((fn (_ p kind)
                  ; A node that is seen, D wide, and one that is not.
                  (def seen (fn (_ d v) (if (int< v %max-dimen) (self (rest l) (int+ v d) (int+ v d)) %max-dimen)))
                  (def unseen (fn (_ d v) (self (rest l) (if (int< v %max-dimen) (int+ v d) v) w)))
                  (match
                    ((if (int= kind n-char) #t (int= kind n-ligature))
                      (seen (tfm-width ((tx t t-fonts) get (vref 1 p)) (vref 2 p)) v))
                    ((int< kind 3) (seen (box-width p) v))
                    ((if (int= kind n-kern) #t (int= kind n-math)) (unseen (vref 1 p) v))
                    ((int= kind n-glue)
                      ((fn (_ g)
                         ((fn (_ v) (if (int< 0 (vref 2 p)) (seen (spec-width g) v) (unseen (spec-width g) v)))
                          (match ((if (int= (vref 6 just) 1)
                                      (if (int= (vref 7 just) (spec-stretch-order g)) (not (int= 0 (spec-stretch g))) #f) #f)
                                   %max-dimen)
                                 ((if (int= (vref 6 just) 2)
                                      (if (int= (vref 7 just) (spec-shrink-order g)) (not (int= 0 (spec-shrink g))) #f) #f)
                                   %max-dimen)
                                 (#t v))))
                       (vref 1 p)))
                    (#t (unseen 0 v))))
                (first l) (node-kind (first l)))))
         (box-list just) (int+ (vref 4 just) (int* 2 (font-param t (cell-value (tx t t-cur-font)) 6)))
         (int- 0 %max-dimen))))
    (def w (if (null? just) (int- 0 %max-dimen) (reach)))
    (def lines (int+ 2 (vref 3 (%frame t))))
    (def shape (cell-value (tx t t-par-shape)))
    (def hang (dimen-par t d-hang-indent))
    (def after (int-par t i-hang-after))
    ; (INDENT . WIDTH)
    (def line
      (match
        ((not (null? shape))
          ((fn (self s k) (if (if (int< k 2) #t (null? (rest s))) (first s) (self (rest s) (int- k 1)))) shape lines))
        ((if (int= hang 0) #f (if (if (int< after 0) #f (int< after lines)) #t (int< (int- lines 1) (int- 0 after))))
          (pair (if (int< 0 hang) hang 0) (int- (dimen-par t d-hsize) (if (int< hang 0) (int- 0 hang) hang))))
        (#t (pair 0 (dimen-par t d-hsize)))))
    (%push-math! t %math-shift-group ())
    (vset! 0 %mmode (%frame t))
    (define! t (vref i-fam (tx t t-ints)) 0 -1)
    (define! t (vref d-pre-display-size (tx t t-dimens)) 0 w)
    (define! t (vref d-display-width (tx t t-dimens)) 0 (rest line))
    (define! t (vref d-display-indent (tx t t-dimens)) 0 (first line))
    ((fn (_ every) (unless (null? every) (back-list! t every))) (cell-value (toks-cell t k-every-display)))
    (when (null? (rest (rest (tx t t-nest)))) (%build-page! t))))

; $ in a paragraph begins a formula: \fam is -1 in it, and \everymath is
; read first.  $$ in a paragraph that is broken into lines begins a
; display (tex.web 1138, 1139).
(def %init-math!
  (fn (_ t)
    (get-next t)
    (if (if (int= (tx t t-cmd) c-math-shift) (int< 0 (%mode t)) #f)
        (%init-display! t)
        (do (back-input! t)
            (%push-math! t %math-shift-group ())
            (define! t (vref i-fam (tx t t-ints)) 0 -1)
            ((fn (_ every) (unless (null? every) (back-list! t every))) (cell-value (toks-cell t k-every-math)))))))

; The family a character of variable family takes: \fam when it names
; one, else nil.
(def %cur-fam (fn (_ t) ((fn (_ f) (if (if (int< f 0) #t (int< 15 f)) () f)) (int-par t i-fam))))

; The math character numbered C fills FIELD (tex.web 1151).
(def %math-char!
  (fn (_ t field c)
    (vset! 0 1 field)
    (vset! 2 (int% c 256) field)
    (vset! 1 (if (if (int< c 28672) #f (not (null? (%cur-fam t)))) (%cur-fam t) (int% (int/ c 256) 16)) field)))

; The number of the math character the token last read says, when it
; says one: a character's \mathcode, or what follows \char, \mathchar or
; \delimiter.  nil for anything else, and #t when the character's code is
; 32768: it is read again as an active character (tex.web 1151, 1152).
(def %math-number
  (fn (_ t)
    (def cmd (tx t t-cmd))
    (def of-char
      (fn (_ chr)
        ((fn (_ c) (if (int= c 32768) (do (back-token! t (active-cell t chr)) #t) c)) (code-of t (lit math) chr))))
    (match ((if (int= cmd c-letter) #t (if (int= cmd c-other-char) #t (int= cmd c-char-given))) (of-char (tx t t-chr)))
           ((int= cmd c-char-num) (of-char (scan-char-num t)))
           ((int= cmd c-math-char-num) (scan-fifteen-bit-int t))
           ((int= cmd c-math-given) (tx t t-chr))
           ((int= cmd c-delim-num) (int/ (%scan-delimiter-code t) 4096))
           (#t ()))))

(def %scan-delimiter-code
  (fn (_ t)
    ((fn (_ n)
       (when (if (int< n 0) #t (int< 134217727 n)) (tex-error t (Str8 append "Bad delimiter code (" (Str8 str n) ")")))
       n)
     (scan-int t))))

; FIELD is filled with what comes next: a math character, or a formula
; in braces, which becomes its math list when the braces close (tex.web
; 1151-1153).
(def %scan-math!
  (fn (self t field)
    (get-non-blank-non-relax t)
    ((fn (_ c)
       (match ((null? c) (do (back-input! t) (scan-left-brace t) (%push-math! t %math-group (list field))))
              ((number? c) (%math-char! t field c))
              (#t (self t field))))
     (%math-number t))))

; The math character numbered C joins the list, a noad of the class its
; number says (tex.web 1155).
(def %set-math-char!
  (fn (_ t c)
    (unless (not (number? c))
      ((fn (_ n)
         (%math-char! t (vref 1 n) c)
         (%append! t n))
       (noad-make (if (int< c 28672) (int+ n-ord (int/ c 4096)) n-ord))))))

; A delimiter: the 27 bits that follow when CODE?, else those of the
; next character's \delcode or after \delimiter (tex.web 1160).
(def %scan-delimiter
  (fn (_ t code?)
    ((fn (_ n)
       (when (int< n 0) (tex-error t "Missing delimiter (. inserted)"))
       (list (int% (int/ n 1048576) 16) (int% (int/ n 4096) 256) (int% (int/ n 256) 16) (int% n 256)))
     (if code? (%scan-delimiter-code t)
         (do (get-non-blank-non-relax t)
             (match ((if (int= (tx t t-cmd) c-letter) #t (int= (tx t t-cmd) c-other-char)) (code-of t (lit del) (tx t t-chr)))
                    ((int= (tx t t-cmd) c-delim-num) (%scan-delimiter-code t))
                    (#t -1)))))))

; The math list being built ends: its items, first one first.  A
; fraction waiting takes them as its denominator and is the list, with
; the \left before it and RIGHT, a \right noad, after it when the list
; was begun by \left (tex.web 1184, 1185).
(def %fin-mlist!
  (fn (_ t right)
    (def f (%frame t))
    (def nodes (List reverse (vref 1 f)))
    (def waiting (vref 2 f))
    (tx! t t-nest (rest (tx t t-nest)))
    (match ((null? waiting) (if (null? right) nodes (List append nodes (list right))))
           (#t
             (do (vset! 0 3 (vref 3 waiting))
                 (vset! 1 nodes (vref 3 waiting))
                 (if (null? right) (list waiting)
                     ((fn (_ numerator)
                        (vset! 1 (rest numerator) (vref 2 waiting))
                        (list (first numerator) waiting right))
                      (vref 1 (vref 2 waiting)))))))))

; ^ and _ : a script of the noad before, or of an empty one when there is
; none that can take it (tex.web 1176, 1177).
(def %sub-sup!
  (fn (_ t)
    (def slot (if (int= (tx t t-cmd) c-sup-mark) 2 3))
    (def l (vref 1 (%frame t)))
    (def takes? (if (null? l) #f (if (int< (node-kind (first l)) n-ord) #f (int< (node-kind (first l)) n-left))))
    (when (if takes? (not (int= 0 (vref 0 (vref slot (first l))))) #f)
      (tex-error t (if (int= slot 2) "Double superscript" "Double subscript")))
    (unless takes? (%append! t (noad-make n-ord)))
    (%scan-math! t (vref slot (first (vref 1 (%frame t)))))))

; \over and its kin: what the list holds so far is the numerator of a
; fraction that waits for the list's end (tex.web 1181, 1182).
(def %math-fraction!
  (fn (_ t)
    (def c (tx t t-chr))
    (def f (%frame t))
    (unless (null? (vref 2 f)) (tex-error t "Ambiguous; you need another { and }"))
    (def left (if (int< c 3) null-delimiter (%scan-delimiter t #f)))
    (def right (if (int< c 3) null-delimiter (%scan-delimiter t #f)))
    (def thickness (match ((int= (int% c 3) 0) (scan-normal-dimen t)) ((int= (int% c 3) 1) math-default) (#t 0)))
    (vset! 2 (fraction-make thickness (List reverse (vref 1 f)) left right) f)
    (vset! 1 () f)))

; \left begins a list that \right ends: the list between two delimiters
; as high as it is, an inner noad (tex.web 1191).
(def %math-left-right!
  (fn (_ t)
    (def kind (tx t t-chr))
    (def code (group-code t))
    (match
      ((if (int= kind n-right) (not (if (null? code) #f (int= code %math-left-group))) #f)
        (if (if (null? code) #f (int= code %math-shift-group)) (do (%scan-delimiter t #f) (tex-error t "Extra \\right"))
            (%off-save! t)))
      (#t
        ((fn (_ p)
           (vset! 4 (%scan-delimiter t #f) p)
           (if (int= kind n-left)
               (do (%push-math! t %math-left-group ()) (%append! t p))
               ((fn (_ l)
                  (%unsave! t)
                  ((fn (_ n) (vset! 0 3 (vref 1 n)) (vset! 1 l (vref 1 n)) (%append! t n)) (noad-make n-inner)))
                (%fin-mlist! t p))))
         (noad-make kind))))))

; One of \mathchoice's four lists begins, WHICH of them from 0.
(def %choice-list!
  (fn (_ t which)
    (%push-math! t %math-choice-group (list which))
    (scan-left-brace t)))

; Whether the fonts of families 2 and 3 have the parameters a formula is
; set by (tex.web 1195).
(def %math-fonts!
  (fn (_ t)
    (def lacks?
      (fn (_ fam count)
        ((fn (_ few?) (if (few? 0) #t (if (few? 16) #t (few? 32))))
         (fn (_ size) (int< (font-param-count t (cell-value (vref (int+ fam size) (tx t t-fams)))) count)))))
    (when (lacks? 2 22) (tex-error t "Math formula deleted: Insufficient symbol fonts"))
    (when (lacks? 3 13) (tex-error t "Math formula deleted: Insufficient extension fonts"))))

; A display ends with two $ (tex.web 1197).
(def %another-dollar!
  (fn (_ t)
    (get-x-token t)
    (unless (int= (tx t t-cmd) c-math-shift) (tex-error t "Display math should end with $$"))))

; After a display the paragraph goes on, three lines further, with the
; space that follows the display left out (tex.web 1200).
(def %resume-par!
  (fn (_ t)
    (%unsave! t)
    ((fn (_ f) (vset! 3 (int+ 3 (vref 3 f)) f)) (%frame t))
    (tx! t t-nest (pair (%hmode-frame t ()) (tx t t-nest)))
    (get-x-token t)
    (unless (int= (tx t t-cmd) c-spacer) (back-input! t))
    (when (null? (rest (rest (tx t t-nest)))) (%build-page! t))))

; The commands that only assign are obeyed until one that does not
; comes, which is the token then current (tex.web 1270).
(def %do-assignments!
  (fn (self t)
    (get-non-blank-non-relax t)
    (when (int< c-max-non-prefixed (tx t t-cmd)) (do (%prefixed! t) (self t)))))

; The display whose math list is MLIST joins the vertical list: centred
; in \displaywidth at \displayindent, with the equation number A, a box
; or nil, at the right, or at the left when LEFT?.  A formula too wide
; for the number beside it is shrunk when it can be, and else the number
; takes a line of its own.  The glue above and below is the short kind
; when the line before ends left of the formula (tex.web 1199-1205).
(def %finish-display!
  (fn (_ t mlist a left?)
    (def migrated (box-migrate (math-to-hlist t mlist 0 #f)))
    (def p (first migrated))
    (def natural (hpack t p 0 #f))
    (def z (dimen-par t d-display-width))
    (def s (dimen-par t d-display-indent))
    (def e0 (if (null? a) 0 (box-width a)))
    (def q (if (null? a) 0 (int+ e0 (font-param t (cell-value (vref 2 (tx t t-fams))) 6))))
    ; Whether the formula's glue can shrink to make it fit.
    (def shrinks?
      (fn (_)
        ((fn (self l finite)
           (match ((null? l) (not (int< z (int+ (int- (box-width natural) finite) q))))
                  ((not (int= (node-kind (first l)) n-glue)) (self (rest l) finite))
                  (#t ((fn (_ g)
                         (match ((int= 0 (spec-shrink-order g)) (self (rest l) (int+ finite (spec-shrink g))))
                                ((int= 0 (spec-shrink g)) (self (rest l) finite))
                                (#t #t)))
                       (vref 1 (first l))))))
         p 0)))
    ; (BOX . NUMBER-WIDTH)
    (def fit
      (match ((not (int< z (int+ (box-width natural) q))) (pair natural e0))
             ((if (int= e0 0) #f (shrinks?)) (pair (hpack t p (int- z q) #t) e0))
             ((int< z (box-width natural)) (pair (hpack t p z #t) 0))
             (#t (pair natural 0))))
    (def b (first fit))
    (def e (rest fit))
    (def w (box-width b))
    (def d
      (if (if (int< 0 e) (int< (%half (int- z w)) (int* 2 e)) #f)
          (if (if (null? p) #f (int= (node-kind (first p)) n-glue)) 0 (%half (int- (int- z w) e)))
          (%half (int- z w))))
    (%append! t (penalty-node (int-par t i-pre-display-penalty)))
    (def short? (if left? #f (int< (dimen-par t d-pre-display-size) (int+ d s))))
    (if (if left? (int= e 0) #f)
        (do (vset! 4 s a) (%append-to-vlist! t a) (%append! t (penalty-node 10000)))
        (%append! t (glue-node (glue-par t (if short? g-above-display-short-skip g-above-display-skip)))))
    (%append-to-vlist! t
      (if (int= e 0) (do (vset! 4 (int+ s d) b) b)
          ((fn (_ r)
             ((fn (_ box) (vset! 4 (if left? s (int+ s d)) box) box)
              (hpack t (if left? (list a r b) (list b r a)) 0 #f)))
           (kern-node (int- (int- (int- z w) e) d)))))
    (def below? (if (null? a) #f (if (int= e 0) (not left?) #f)))
    (when below?
      (do (%append! t (penalty-node 10000))
          (vset! 4 (int- (int+ s z) (box-width a)) a)
          (%append-to-vlist! t a)))
    ((fn (each l) (unless (null? l) (do (%append! t (first l)) (each (rest l))))) (rest migrated))
    (%append! t (penalty-node (int-par t i-post-display-penalty)))
    (unless below?
      (%append! t (glue-node (glue-par t (if short? g-below-display-short-skip g-below-display-skip)))))
    (%resume-par! t)))

; $ ends the formula.  One in a paragraph becomes a horizontal list
; there, between two nodes that carry \mathsurround, with penalties
; where a line may break when the paragraph is one that is broken.  An
; equation number is kept as a box for the display it is in, which ends
; with it (tex.web 1194, 1196).
(def %after-math!
  (fn (_ t)
    (%math-fonts! t)
    (def m (%mode t))
    (def mlist (%fin-mlist! t ()))
    (match
      ((int= (%mode t) (int- 0 m))
        (do (%another-dollar! t)
            ((fn (_ a)
               ((fn (_ words)
                  (%math-fonts! t)
                  (%finish-display! t (%fin-mlist! t ()) a (int= 1 (first words))))
                (%unsave! t)))
             (hpack t (math-to-hlist t mlist 2 #f) 0 #f))))
      ((int< m 0)
        (do (%append! t (math-node (dimen-par t d-math-surround) #f))
            ((fn (each l) (unless (null? l) (do (%append! t (first l)) (each (rest l)))))
             (math-to-hlist t mlist 2 (int< 0 (%mode t))))
            (%append! t (math-node (dimen-par t d-math-surround) #t))
            (%space-factor! t 1000)
            (%unsave! t)))
      (#t (do (%another-dollar! t) (%finish-display! t mlist () #f))))))

; A command met in math mode that math reads its own way: #t when it was
; obeyed here, #f when it is obeyed as in any mode (tex.web 1045, 1046,
; 1151-1193).
(def %math-step!
  (fn (_ t cmd)
    (def dollar (fn (_) (tex-error t "Missing $ inserted")))
    (def shift-group? (fn (_) ((fn (_ code) (if (null? code) #f (int= code %math-shift-group))) (group-code t))))
    (match
      ((if (int= cmd c-letter) #t (if (int= cmd c-other-char) #t (if (int= cmd c-char-given) #t
          (if (int= cmd c-char-num) #t (if (int= cmd c-math-char-num) #t (if (int= cmd c-math-given) #t (int= cmd c-delim-num)))))))
        (do (%set-math-char! t (%math-number t)) #t))
      ; A control space is the space between words at a space factor of
      ; 1000; the slot %space! reads the factor from holds a math list's
      ; waiting fraction, which is put back.
      ((int= cmd c-ex-space) (do ((fn (_ aux) (vset! 2 1000 (%frame t)) (%space! t) (vset! 2 aux (%frame t))) (vref 2 (%frame t))) #t))
      ((int= cmd c-left-brace)
        (do ((fn (_ n) (%append! t n) (back-input! t) (%scan-math! t (vref 1 n))) (noad-make n-ord)) #t))
      ((int= cmd c-math-shift)
        (do (if ((fn (_ code) (if (null? code) #f (int= code %math-shift-group))) (group-code t)) (%after-math! t) (%off-save! t)) #t))
      ((int= cmd c-math-comp)
        (do ((fn (_ n) (%append! t n) (%scan-math! t (vref 1 n))) (noad-make (tx t t-chr))) #t))
      ((int= cmd c-limit-switch)
        (do ((fn (_ l)
               (if (if (null? l) #f (int= (node-kind (first l)) n-op)) (vset! 4 (tx t t-chr) (first l))
                   (tex-error t "Limit controls must follow a math operator")))
             (vref 1 (%frame t)))
            #t))
      ((int= cmd c-radical)
        (do ((fn (_ n) (%append! t n) (vset! 4 (%scan-delimiter t #t) n) (%scan-math! t (vref 1 n))) (noad-make n-radical)) #t))
      ((int= cmd c-math-accent)
        (do ((fn (_ n field)
               (%append! t n)
               (%math-char! t field (scan-fifteen-bit-int t))
               (vset! 4 field n)
               (%scan-math! t (vref 1 n)))
             (noad-make n-accent) (field-make))
            #t))
      ((int= cmd c-vcenter)
        (do ((fn (_ spec)
               (group-begin! t %vcenter-group (list (first spec) (rest spec)))
               (scan-left-brace t)
               (%normal-paragraph! t)
               (tx! t t-nest (pair (Vector of (int- 0 %vmode) () %ignore-depth 0) (tx t t-nest)))
               ((fn (_ every) (unless (null? every) (back-list! t every))) (cell-value (toks-cell t k-every-vbox))))
             (match ((scan-keyword t "to") (pair #t (scan-normal-dimen t)))
                    ((scan-keyword t "spread") (pair #f (scan-normal-dimen t)))
                    (#t (pair #f 0))))
            #t))
      ((int= cmd c-math-style) (do (%append! t (style-node (tx t t-chr))) #t))
      ((int= cmd c-non-script) (do (%append! t (Vector of n-glue spec-zero cond-math-glue)) #t))
      ((int= cmd c-math-choice) (do (%append! t (choice-node)) (%choice-list! t 0) #t))
      ((if (int= cmd c-sup-mark) #t (int= cmd c-sub-mark)) (do (%sub-sup! t) #t))
      ((int= cmd c-above) (do (%math-fraction! t) #t))
      ((int= cmd c-left-right) (do (%math-left-right! t) #t))
      ; \eqno and \leqno in a display begin its number, a formula of its
      ; own that the display's $$ ends (tex.web 1140-1142).
      ((int= cmd c-eq-no)
        (do (match ((int< (%mode t) 0) (%cant t (if (int= (tx t t-chr) 1) "leqno" "eqno")))
                   ((shift-group?)
                     (do (%push-math! t %math-shift-group (list (tx t t-chr)))
                         (define! t (vref i-fam (tx t t-ints)) 0 -1)
                         ((fn (_ every) (unless (null? every) (back-list! t every)))
                          (cell-value (toks-cell t k-every-math)))))
                   (#t (%off-save! t)))
            #t))
      ((int= cmd c-start-par)
        (do (when (int= (tx t t-chr) 1)
              ((fn (_ n) (vset! 0 2 (vref 1 n)) (vset! 1 (null-box (dimen-par t d-par-indent)) (vref 1 n)) (%append! t n))
               (noad-make n-ord)))
            #t))
      ((int= cmd c-ital-corr) (do (%append! t (kern-node 0)) #t))
      ((int= cmd c-kern) (do (%append! t (explicit-kern-node (scan-normal-dimen t))) #t))
      ((int= cmd c-mkern) (do (%append! t (Vector of n-kern (first (scan-dimen t #t #f ())) mu-glue)) #t))
      ((int= cmd c-hskip) (do (%append! t (glue-node (%hskip-glue t (tx t t-chr)))) #t))
      ((int= cmd c-mskip) (do (%append! t (Vector of n-glue (scan-glue t 3) mu-glue)) #t))
      ((int= cmd c-vrule) (do (%append! t (%rule-spec t #t)) #t))
      ((int= cmd c-vmove)
        (do ((fn (_ up?) ((fn (_ by) (%scan-box! t (if up? (int- 0 by) by))) (scan-normal-dimen t))) (int= (tx t t-chr) 1)) #t))
      ((int= cmd c-un-hbox) (do (%unpackage! t n-hlist) #t))
      ((int= cmd c-set-aux) (%cant t (if (int= (tx t t-chr) %vmode) "prevdepth" "spacefactor")))
      ; An alignment may be all of a display (tex.web 1130, 774).
      ((int= cmd c-halign)
        (do (match ((int< (%mode t) 0) (%cant t "halign"))
                   ((shift-group?)
                     (do (unless (if (null? (vref 1 (%frame t))) (null? (vref 2 (%frame t))) #f)
                           (tex-error t "Improper \\halign inside $$'s"))
                         (%init-align! t)))
                   (#t (%off-save! t)))
            #t))
      ((if (int= cmd c-endv) #t (if (int= cmd c-vskip) #t (if (int= cmd c-un-vbox) #t (if (int= cmd c-valign) #t (int= cmd c-hrule)))))
        (dollar))
      ((if (not (null? (tx t t-cs))) (if (int= cmd c-par-end) #t (int= cmd c-stop)) #f) (dollar))
      (#t #f))))

; --- alignments --------------------------------------------------------------

; \halign and \valign set entries in columns as wide as their widest
; (tex.web part 37).  An alignment being built is a vector
; (COLUMN GLUE COLUMNS SPAN LOOP MOVED BRACES SPEC): the column of the entry
; being read; the \tabskip glue before the first column; the first column;
; the column where the entry's span began; the column whose template the
; next new column copies, when the preamble repeats; what the row's
; entries have for the vertical list around them, most recent first; the
; reader's count of braces as it was outside; and how wide the alignment
; is to be, as a box's size is said.
;
; A column is (U V ENDED WIDTH SPANS GLUE NEXT): the templates that stand
; before and after an entry; the command the entry began with, and once
; it has ended the number of what ended it, an alignment tab's character,
; 256 for \span, 257 for \cr and 258 for \crcr; the width of its widest
; entry, nil until it has one; ((N . WIDTH) ...), the widest entry that
; begins here and spans N columns more; the \tabskip glue after it; and
; the column after it.
(def %align-group 6)
(def %no-align-group 7)
(def %span-code 256)
(def %cr-code 257)
(def %cr-cr-code 258)

(def %alignment (fn (_ t) (first (tx t t-aligns))))
(def %interwoven (fn (_ t) (tex-error t "(interwoven alignment preambles are not allowed)")))

; Whether the token last read is an alignment tab or a \cr.
(def %tab-or-cr? (fn (_ t) (if (int< 3 (tx t t-cmd)) (int< (tx t t-cmd) 6) #f)))

; The next token of a preamble: the token after \span is expanded first,
; and \tabskip is set as it is met (tex.web 782).
(def %preamble-token
  (fn (self t)
    (get-next t)
    ((fn (span)
       (when (if (int= (tx t t-cmd) c-tab-mark) (int= (tx t t-chr) %span-code) #f)
         (do (get-next t)
             (when (int< c-max-command (tx t t-cmd)) (do ((tx t t-expand) t) (get-next t)))
             (span)))))
    (when (int= (tx t t-cmd) c-endv) (%interwoven t))
    (when (if (int= (tx t t-cmd) c-assign-glue) (obj-same? (tx t t-chr) (vref g-tab-skip (tx t t-glues))) #f)
      ((fn (_ cell)
         (scan-optional-equals t)
         ((fn (_ g) (if (int< 0 (int-par t i-global-defs)) (define-global! t cell 0 g) (define! t cell 0 g)))
          (scan-glue t 2))
         (self t))
       (tx t t-chr)))))

; The template that stands before an entry, to the # where the entry
; goes.  An alignment tab before anything else says the preamble repeats
; from here (tex.web 783).
(def %scan-u
  (fn (_ t a)
    ((fn (self acc)
       (%preamble-token t)
       (match ((int= (tx t t-cmd) c-mac-param) (List reverse acc))
              ((if (%tab-or-cr? t) (int= (tx t t-align) -1000000) #f)
                (if (if (null? acc) (if (null? (vref 4 a)) (int= (tx t t-cmd) c-tab-mark) #f) #f)
                    (do (vset! 4 0 a) (self acc))
                    (tex-error t "Missing # inserted in alignment preamble")))
              ((if (int= (tx t t-cmd) c-spacer) (null? acc) #f) (self acc))
              (#t (self (pair (tx t t-tok) acc)))))
     ())))

; And the template that stands after it, to the alignment tab or \cr
; that ends the column's (tex.web 784).
(def %scan-v
  (fn (_ t)
    ((fn (self acc)
       (%preamble-token t)
       (match ((if (%tab-or-cr? t) (int= (tx t t-align) -1000000) #f) (List reverse (pair (tx t t-endv) acc)))
              ((int= (tx t t-cmd) c-mac-param) (tex-error t "Only one # is allowed per tab"))
              (#t (self (pair (tx t t-tok) acc)))))
     ())))

; \everycr is read next.
(def %every-cr!
  (fn (_ t) ((fn (_ every) (unless (null? every) (back-list! t every))) (cell-value (toks-cell t k-every-cr)))))

; An alignment begins: a list for its rows, in the mode of the list it
; is in, its size, and its preamble, a template and \tabskip glue a
; column (tex.web 774-777).
(def %init-align!
  (fn (_ t)
    (def outer (%frame t))
    (def a (Vector of () () () () () () (tx t t-align) ()))
    (tx! t t-aligns (pair a (tx t t-aligns)))
    (tx! t t-align -1000000)
    (tx! t t-nest
      ; An alignment in a display is a vertical list that goes on from
      ; the one the display is in (tex.web 775).
      (pair (if (int= (vref 0 outer) %mmode)
                (Vector of (int- 0 %vmode) () (vref 2 (first (rest (tx t t-nest)))) 0)
                (Vector of ((fn (_ m) (if (int< 0 m) (int- 0 m) m)) (vref 0 outer)) () (vref 2 outer) 0))
            (tx t t-nest)))
    (vset! 7
      (match ((scan-keyword t "to") (pair #t (scan-normal-dimen t)))
             ((scan-keyword t "spread") (pair #f (scan-normal-dimen t)))
             (#t (pair #f 0)))
      a)
    (group-begin! t %align-group ())
    (scan-left-brace t)
    (tx! t t-align -1000000)
    ((fn (self last)
       (if (null? last) (vset! 1 (glue-par t g-tab-skip) a) (vset! 5 (glue-par t g-tab-skip) last))
       (unless (int= (tx t t-cmd) c-car-ret)
         ((fn (_ column)
            (if (null? last) (vset! 2 column a) (vset! 6 column last))
            (when (number? (vref 4 a)) (vset! 4 column a))
            (vset! 1 (%scan-v t) column)
            (self column))
          (Vector of (%scan-u t a) () 0 () () () ()))))
     ())
    (group-begin! t %align-group ())
    (%every-cr! t)
    (%align-peek! t)))

; What follows a row: \noalign and its material, the brace that ends the
; alignment, or a row's first entry (tex.web 785).
(def %align-peek!
  (fn (self t)
    (tx! t t-align 1000000)
    (get-non-blank t)
    ((fn (_ cmd)
       (match ((int= cmd c-no-align)
                (do (scan-left-brace t)
                    (group-begin! t %no-align-group ())
                    (when (int= (%mode t) (int- 0 %vmode)) (%normal-paragraph! t))))
              ((int= cmd c-right-brace) (%fin-align! t))
              ((if (int= cmd c-car-ret) (int= (tx t t-chr) %cr-cr-code) #f) (self t))
              (#t (do (%init-row! t) (%init-col! t)))))
     (tx t t-cmd))))

; An entry begins, or more of one when a \span joined it to the last: a
; list of its own, and COLUMN where its span begins (tex.web 787).
(def %init-span!
  (fn (_ t column)
    (if (int= (%mode t) (int- 0 %hmode))
        (tx! t t-nest (pair (Vector of (int- 0 %hmode) () 1000 0) (tx t t-nest)))
        (do (tx! t t-nest (pair (Vector of (int- 0 %vmode) () %ignore-depth 0) (tx t t-nest)))
            (%normal-paragraph! t)))
    (vset! 3 column (%alignment t))))

; A row begins: a list across the alignment's, the first \tabskip glue
; on it (tex.web 786).
(def %init-row!
  (fn (_ t)
    (def a (%alignment t))
    (tx! t t-nest
      (pair (Vector of (if (int= (%mode t) (int- 0 %vmode)) (int- 0 %hmode) (int- 0 %vmode))
                       (list (glue-node (vref 1 a))) 0 0)
            (tx t t-nest)))
    (vset! 0 (vref 2 a) a)
    (vset! 5 () a)
    (%init-span! t (vref 2 a))))

; The token last read begins an entry in the column: \omit leaves the
; template out, and anything else is read again after the template's
; first part (tex.web 788).
(def %init-col!
  (fn (_ t)
    (def column (vref 0 (%alignment t)))
    (vset! 2 (tx t t-cmd) column)
    (if (int= (tx t t-cmd) c-omit) (tx! t t-align 0)
        (do (back-input! t) (template-input! t (vref 0 column))))))

; Column COLUMN has an entry WIDTH wide that spans N columns more.
(def %span-width!
  (fn (_ column n width)
    ((fn (_ got)
       (if (null? got) (vset! 4 (pair (pair n width) (vref 4 column)) column)
           (when (int< (rest got) width) (%set-rest! got width))))
     ((fn (self l) (match ((null? l) ()) ((int= (first (first l)) n) (first l)) (#t (self (rest l))))) (vref 4 column)))))

; The entry that ended at column Q is a box not yet set, on the row's
; list, and its width is kept: by its own column, or by the column its
; span began at when it spans more than one (tex.web 796-798).  What an
; entry of an \halign has for the vertical list around it waits for the
; row's end.
(def %package-entry!
  (fn (_ t a q)
    (def horizontal? (int= (%mode t) (int- 0 %hmode)))
    (def nodes (List reverse (vref 1 (%frame t))))
    (def u
      (if horizontal?
          ((fn (_ got) (vset! 5 (List append (List reverse (rest got)) (vref 5 a)) a) (hpack t (first got) 0 #f))
           (box-migrate nodes))
          (vpack t nodes 0 #f 0)))
    (def w (if horizontal? (box-width u) (box-height u)))
    (def n ((fn (self c k) (if (obj-same? c q) k (self (vref 6 c) (int+ k 1)))) (vref 3 a) 0))
    (if (int= n 0) (when (if (null? (vref 3 q)) #t (int< (vref 3 q) w)) (vset! 3 w q))
        (%span-width! (vref 3 a) n w))
    (tx! t t-nest (rest (tx t t-nest)))
    (%append! t (box-unset u n))))

; A column's template has been read to its end: its entry is done, unless
; a \span ended it, and the next begins.  #t when the row is done too
; (tex.web 791).  A row with more entries than the preamble has columns
; gets new columns from where the preamble repeats.
(def %fin-col!
  (fn (_ t)
    (def a (%alignment t))
    (def q (vref 0 a))
    (when (int< (tx t t-align) 500000) (%interwoven t))
    (when (if (null? (vref 6 q)) (int< (vref 2 q) %cr-code) #f)
      ((fn (_ from)
         (when (null? from) (tex-error t "Extra alignment tab has been changed to \\cr"))
         (vset! 6 (Vector of (vref 0 from) (vref 1 from) 0 () () (vref 5 from) ()) q)
         (vset! 4 (vref 6 from) a))
       (vref 4 a)))
    (def p (vref 6 q))
    (def row-ended?
      (if (int= (vref 2 q) %span-code) #f
          (do (%unsave! t)
              (group-begin! t %align-group ())
              (%package-entry! t a q)
              (%append! t (glue-node (vref 5 q)))
              (if (int< %span-code (vref 2 q)) #t (do (%init-span! t p) #f)))))
    (if row-ended? #t
        (do (tx! t t-align 1000000)
            (get-non-blank t)
            (vset! 0 p a)
            (%init-col! t)
            #f))))

; A row is done: a box not yet set on the alignment's list, and after a
; row of an \halign what its entries had for that list (tex.web 799).
(def %fin-row!
  (fn (_ t)
    (def a (%alignment t))
    (def nodes (List reverse (vref 1 (%frame t))))
    (def horizontal? (int= (%mode t) (int- 0 %hmode)))
    (tx! t t-nest (rest (tx t t-nest)))
    (if horizontal?
        (do (%append-to-vlist! t (box-unset (hpack t nodes 0 #f) 0))
            ((fn (each l) (unless (null? l) (do (%append! t (first l)) (each (rest l))))) (List reverse (vref 5 a))))
        (do (%append! t (box-unset (vpack t nodes 0 #f 1073741823) 0))
            (%space-factor! t 1000)))
    (%every-cr! t)
    (%align-peek! t)))

; An empty vertical box HEIGHT high.
(def %null-vbox (fn (_ height) ((fn (_ b) (vset! 0 n-vlist b) (vset! 3 height b) b) (null-box 0))))

; The columns' widths are settled, first to last: a column no entry of
; its own ended in is no width and has no glue after it, and an entry
; that spans columns is passed on, less this column and its glue, to the
; next, which is as wide as what is left when the span ends there
; (tex.web 801-803).
(def %column-widths!
  (fn (_ a)
    ((fn (self q)
       (unless (null? q)
         (do (when (null? (vref 3 q)) (do (vset! 3 0 q) (vset! 5 spec-zero q)))
             ((fn (_ p used)
                ((fn (each l)
                   (unless (null? l)
                     ((fn (_ n w)
                        (if (int= n 1) (when (if (null? (vref 3 p)) #t (int< (vref 3 p) w)) (vset! 3 w p))
                            (%span-width! p (int- n 1) w))
                        (each (rest l)))
                      (first (first l)) (int- (rest (first l)) used))))
                 (vref 4 q))
                (self p))
              (vref 6 q) (int+ (vref 3 q) (spec-width (vref 5 q)))))))
     (vref 2 a))))

; The row ROW, not yet set, as a box: P is the columns and their glue
; packed to the alignment's size, whose glue the row's is set as.  An
; entry is as wide as its column and has the row's height and depth, and
; one that spans columns has its glue set as if it were as wide as them
; all and their glue, with empty boxes after it for the columns it runs
; over (tex.web 807-811).
(def %set-row
  (fn (_ t a p row horizontal?)
    (def sign (vref 6 p))
    (def order (vref 7 p))
    (def ratio (vref 8 p))
    ; What glue G between columns takes up as P sets it.
    (def taken
      (fn (_ g)
        (match ((if (int= sign 1) (int= (spec-stretch-order g) order) #f)
                 (int+ (spec-width g) (real-times-round ratio (spec-stretch g))))
               ((if (int= sign 2) (int= (spec-shrink-order g) order) #f)
                 (int- (spec-width g) (real-times-round ratio (spec-shrink g))))
               (#t (spec-width g)))))
    (def nodes
      ((fn (self l column)
         (match
           ((null? l) ())
           ((int= (node-kind (first l)) n-unset)
             ; N columns more are spanned: S is the last passed, AS the
             ; width so far, and AFTER the glue and boxes that follow the
             ; entry, most recent first.
             ((fn (over n s as after)
                (match
                  ((int< 0 n)
                    ((fn (_ g next)
                       (over (int- n 1) next (int+ as (int+ (taken g) (vref 3 next)))
                             (pair (if horizontal? (null-box (vref 3 next)) (%null-vbox (vref 3 next)))
                                   (pair (glue-node g) after))))
                     (vref 5 s) (vref 6 s)))
                  (#t
                    (pair (box-set (first l) horizontal? (vref 3 column) as row)
                          (List append (List reverse after) (self (rest l) (vref 6 s)))))))
              (vref 4 (first l)) column (vref 3 column) ()))
           (#t (pair (first l) (self (rest l) column)))))
       (box-list row) (vref 2 a)))
    (if horizontal?
        (Vector of n-hlist (box-width p) (box-depth row) (box-height row) 0 nodes sign order ratio)
        (Vector of n-vlist (box-width row) (box-depth row) (box-height p) 0 nodes sign order ratio))))

; The alignment ends: its columns' widths are settled, the columns and
; the glue between them are packed to the size it was given, every row
; is set as that box is, and its list joins the list it is in.  A rule
; between rows runs the size of the alignment (tex.web 800-812).
(def %fin-align!
  (fn (_ t)
    (def a (%alignment t))
    (%unsave! t)
    (%unsave! t)
    (def horizontal? (int= (%mode t) (int- 0 %vmode)))
    (%column-widths! a)
    (def p
      ((fn (_ nodes)
         (if horizontal? (hpack t nodes (rest (vref 7 a)) (first (vref 7 a)))
             (vpack t nodes (rest (vref 7 a)) (first (vref 7 a)) 1073741823)))
       (pair (glue-node (vref 1 a))
             ((fn (self q)
                (if (null? q) ()
                    (pair (if horizontal? (null-box (vref 3 q)) (%null-vbox (vref 3 q)))
                          (pair (glue-node (vref 5 q)) (self (vref 6 q))))))
              (vref 2 a)))))
    ; The rows of an alignment in a display are moved right by
    ; \displayindent, a rule in a box of its own (tex.web 799, 806).
    (def o (if (int= (vref 0 (first (rest (tx t t-nest)))) %mmode) (dimen-par t d-display-indent) 0))
    (def shifted (fn (_ box) (vset! 4 o box) box))
    (def run (fn (_ x of) (if (int= x rule-running) of x)))
    (def nodes
      (List map
        (fn (_ n)
          (match ((int= (node-kind n) n-unset) ((fn (_ row) (if (int= o 0) row (shifted row))) (%set-row t a p n horizontal?)))
                 ((int= (node-kind n) n-rule)
                   ((fn (_ rule) (if (int= o 0) rule (shifted (hpack t (list rule) 0 #f))))
                    (rule-node (run (box-width n) (box-width p)) (run (box-depth n) (box-depth p))
                               (run (box-height n) (box-height p)))))
                 (#t n)))
        (vref 1 (%frame t))))
    (def aux (vref 2 (%frame t)))
    (tx! t t-aligns (rest (tx t t-aligns)))
    (tx! t t-align (vref 6 a))
    (tx! t t-nest (rest (tx t t-nest)))
    (if (int= (%mode t) %mmode)
        ; An alignment that is a display: what assigns may follow it, and
        ; then the $$ that ends the display (tex.web 1206).
        (do (%do-assignments! t)
            (if (int= (tx t t-cmd) c-math-shift) (%another-dollar! t) (tex-error t "Missing $$ inserted"))
            (tx! t t-nest (rest (tx t t-nest)))
            (%append! t (penalty-node (int-par t i-pre-display-penalty)))
            (%append! t (glue-node (glue-par t g-above-display-skip)))
            ((fn (_ f) (vset! 1 (List append nodes (vref 1 f)) f)) (%frame t))
            (%append! t (penalty-node (int-par t i-post-display-penalty)))
            (%append! t (glue-node (glue-par t g-below-display-skip)))
            (vset! 2 aux (%frame t))
            (%resume-par! t))
        (do ((fn (_ f)
               (vset! 2 aux f)
               (vset! 1 (List append nodes (vref 1 f)) f))
             (%frame t))
            (when (int= (%mode t) %vmode) (%build-page! t))))))

; An alignment tab or a \cr where none ends an entry (tex.web 1127-1128).
(def %align-error!
  (fn (_ t)
    ((fn (_ braces)
       (match ((int< 2 (if (int< braces 0) (int- 0 braces) braces))
                (tex-error t
                  (Str8 append "Misplaced "
                    (match ((int= (tx t t-cmd) c-car-ret) (if (int= (tx t t-chr) %cr-code) "\\cr" "\\crcr"))
                           ((int= (tx t t-chr) %span-code) "\\span")
                           (#t (Str8 append "alignment tab character " (tokens-string t (list (tx t t-tok)))))))))
              ((int< braces 0) (tex-error t "Missing { inserted"))
              (#t (tex-error t "Missing } inserted"))))
     (tx t t-align))))

; A column's template has ended: so has its entry, when the entry's own
; groups have all ended (tex.web 1131).
(def %endv!
  (fn (_ t)
    ((fn (_ code)
       (match ((if (null? code) #f (int= code %align-group))
                (do (%end-graf! t) (when (%fin-col! t) (%fin-row! t))))
              ((if (null? code) #f (int= code %semi-simple-group)) (tex-error t "Missing \\endgroup inserted"))
              (#t (tex-error t "Missing } inserted"))))
     (group-code t))))

; --- what a run says, and the words it is given --------------------------------

; What the writer W has been given, a string.
(def %written
  (fn (_ w)
    (if (int= (Bytes size w) 0) ""
        ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written w)))))

; S as TeX prints it: the character \newlinechar names ends the line, and
; a character that does not print is ^^ and one that does (tex.web 49,
; 58-59).
(def %printed
  (fn (_ t s)
    (def w (Bytes writer))
    (def nl (int-par t i-new-line-char))
    (def hex (fn (_ n) (if (int< n 10) (int+ n 48) (int+ n 87))))
    ((fn (self i)
       (when (int< i (str-byte-len s))
         (do ((fn (_ c)
                (match ((int= c nl) (Bytes put-u8 w 10))
                       ((if (int< 31 c) (int< c 127) #f) (Bytes put-u8 w c))
                       (#t (do (Bytes put-u8 w 94)
                               (Bytes put-u8 w 94)
                               (match ((int< c 64) (Bytes put-u8 w (int+ c 64)))
                                      ((int< c 128) (Bytes put-u8 w (int- c 64)))
                                      (#t (do (Bytes put-u8 w (hex (int/ c 16)))
                                              (Bytes put-u8 w (hex (int% c 16))))))))))
              (char->int (str-byte-ref s i)))
             (self (int+ i 1)))))
     0)
    (%written w)))

; \message says its words, expanded, on the terminal, and \errmessage
; makes an error of them (tex.web 1279-1283).
(def %message!
  (fn (_ t)
    (def error? (int= (tx t t-chr) 1))
    (def s (%printed t (tokens-string t (scan-toks t #f #t ""))))
    (if error? (tex-error t s) ((tx t t-terminal) (lit message) s))))

; \immediate\write: the words are expanded now, in no mode at all, and
; said on the terminal; a stream below zero is the log's alone, and x-tex
; keeps no log (tex.web 1370).
(def %write!
  (fn (_ t)
    (def n (scan-int t))
    (def toks (scan-toks t #f #f ""))
    (def frame (%frame t))
    (def mode (vref 0 frame))
    (back-list! t (pair 379 (List append toks (list 637))))
    (vset! 0 0 frame)
    (def shown (tokens-string t (scan-toks t #f #t "")))
    (vset! 0 mode frame)
    (unless (int< n 0) ((tx t t-terminal) (lit write) (%printed t shown)))))

; \special leaves its words in the list, expanded now, and spelt when the
; box they are in is written: \escapechar is what it is then (tex.web
; 1354, 1368).
; \immediate does at once the \write that follows it; before anything
; else it does nothing (tex.web 1375).
(def %extension!
  (fn (_ t)
    (def later "\\openout, \\closeout, \\setlanguage and a \\write that waits for its page")
    (match
      ((int= (tx t t-chr) 4)
        (do (get-x-token t)
            (match ((not (int= (tx t t-cmd) c-extension)) (back-input! t))
                   ((int= (tx t t-chr) 1) (%write! t))
                   ((int< 2 (tx t t-chr)) (back-input! t))
                   (#t (tex-missing t later)))))
      ((int= (tx t t-chr) 3)
        ((fn (_ toks) (%append! t (special-node (fn (_) (tokens-string t toks))))) (scan-toks t #f #t "")))
      (#t (tex-missing t later)))))

; \uppercase and \lowercase: the tokens in braces are read again, each
; character and each active character changed to its code in the table,
; when that is not zero (tex.web 1285-1289).
(def %case-shift!
  (fn (_ t)
    (def table (code-table t (tx t t-chr)))
    (def to (fn (_ c) ((fn (_ n) (if (int= n 0) c n)) (cell-value (vref c table)))))
    (back-list! t
      (List map
        (fn (_ tok)
          (match ((number? tok) ((fn (_ c) (int+ (int- tok c) (to c))) (int% tok 256)))
                 ((null? (cell-name tok)) (active-cell t (to (cell-code tok))))
                 (#t tok)))
        (scan-toks t #f #f "")))))

; \patterns and \hyphenation: the words in braces are kept for the
; language \language names.  A word is letters, each kept as its \lccode,
; with digits between them and full stops at its ends in a pattern, and
; hyphens in an exception; a word of one letter is no exception, and
; letters past the sixty-third are left out (tex.web 934-939, 960-965).
(def %hyph-data!
  (fn (_ t)
    (def patterns? (int= (tx t t-chr) 1))
    (when (if patterns? (hyph-ready? t) #f) (tex-error t "Too late for \\patterns"))
    (def language (hyph-language t))
    (scan-left-brace t)
    ; A word ends.  CODES are its letters and MARKS a pattern's digits or
    ; an exception's breaks, both most recent first; DIGIT is the digit
    ; after a pattern's last letter.
    (def enter!
      (fn (_ codes marks count digit)
        (if patterns?
            (when (int< 0 count)
              (unless (hyph-pattern! t language (List reverse codes) (List reverse (pair digit marks)))
                (tex-error t "Duplicate pattern")))
            (when (int< 1 count) (hyph-exception! t language (List reverse codes) (List reverse marks))))))
    ; DIGIT? when the character before was a pattern's digit: the next
    ; is then a letter whatever it is.
    ((fn (self codes marks count digit digit?)
       (def letter!
         (fn (_ code)
           (if (int< count 63) (self (pair code codes) (if patterns? (pair digit marks) marks) (int+ count 1) 0 #f)
               (self codes marks count digit digit?))))
       (def char!
         (fn (_ c)
           (match
             ((if patterns? (if digit? #f (if (int< 47 c) (int< c 58) #f)) #f)
               (if (int< count 63) (self codes marks count (int- c 48) #t) (self codes marks count digit digit?)))
             ((if patterns? (int= c 46) #f) (letter! 0))
             ((if patterns? #f (int= c 45))
               (self codes (if (int< count 63) (pair count marks) marks) count digit digit?))
             ((int= 0 (code-of t (lit lc) c)) (tex-error t (if patterns? "Nonletter" "Not a letter")))
             (#t (letter! (code-of t (lit lc) c))))))
       (tick! t)
       (get-x-token t)
       ((fn (_ cmd)
          (match
            ((if (int= cmd c-letter) #t (int= cmd c-other-char)) (char! (tx t t-chr)))
            ((if patterns? #f (int= cmd c-char-given)) (char! (tx t t-chr)))
            ((if patterns? #f (int= cmd c-char-num)) (char! (scan-char-num t)))
            ((int= cmd c-spacer) (do (enter! codes marks count digit) (self () () 0 0 #f)))
            ((int= cmd c-right-brace) (enter! codes marks count digit))
            (#t (tex-error t (if patterns? "Bad \\patterns" "Improper \\hyphenation will be flushed")))))
        (tx t t-cmd)))
     () () 0 0 #f)))

; \unskip, \unkern and \unpenalty take the last node off the list when it
; is of their kind (tex.web 1105).
(def %delete-last!
  (fn (_ t)
    (def kind (tx t t-chr))
    (def f (%frame t))
    (def l (vref 1 f))
    (match ((null? l)
             (when (if (int= (vref 0 f) %vmode) (not (int= kind n-glue)) #f)
               (%cant t (if (int= kind n-kern) "unkern" "unpenalty"))))
           ((int= (node-kind (first l)) kind) (vset! 1 (rest l) f))
           (#t ()))))

; \/ after a character is a kern of its italic correction (tex.web 1113).
(def %italic-correction!
  (fn (_ t)
    ((fn (_ l)
       (unless (null? l)
         ((fn (_ n)
            (when (if (int= (node-kind n) n-char) #t (int= (node-kind n) n-ligature))
              (%append! t (explicit-kern-node (tfm-italic ((tx t t-fonts) get (vref 1 n)) (vref 2 n))))))
          (first l))))
     (vref 1 (%frame t)))))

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
                  ((tx t t-font-ints) set! (tx t t-font-count)
                    (Vector of (int-par t i-default-hyphen-char) (int-par t i-default-skew-char)))
                  (tx t t-font-count))
                ((tx t t-find-font) name)))
             (#t loaded))
      u)
    ; The font is known in messages and to \the by the name it was last
    ; given: FONT and the character for an active one (tex.web 1257,
    ; 1260).
    ((fn (_ f name)
       ((fn (_ id) (if (null? id) ((tx t t-font-ids) set! f (cell-make 1 c-set-font f name -1)) (vset! 3 name id)))
        ((tx t t-font-ids) get f)))
     (cell-value u)
     (match ((null? (cell-name u)) (Str8 append "FONT" (cs-string t u)))
            ((obj-same? u (tx t t-null-cs)) "FONT")
            (#t (cell-name u))))))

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
           ((int= cmd c-assign-mu-glue) (pair 3 (tx t t-chr)))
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
; quotient past what its kind can hold is TeX's arithmetic overflow; a sum
; is not checked, and a dimension can be advanced past the largest TeX
; will read.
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
                 ((int= kind 1) (int+ old (scan-normal-dimen t)))
                 (#t (%glue-sum (scan-glue t kind) old))))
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

; character's code is set (tex.web 1232).
(def %code!
  (fn (_ t def!)
    (def table (tx t t-chr))
    (def c (scan-char-num t))
    (scan-optional-equals t)
    (def n (scan-int t))
    (def del? (eq? table (lit del)))
    (def most
      (match ((eq? table (lit cat)) 15) ((eq? table (lit math)) 32768) ((eq? table (lit sf)) 32767)
             (del? 16777215) (#t 255)))
    (when (if (if (int< n 0) (not del?) #f) #t (int< most n))
      (tex-error t (Str8 append "Invalid code (" (Str8 str n) "), should be "
                                (if del? "at most " "in the range 0..") (Str8 str most))))
    (def! (vref c (code-table t table)) 0 n)))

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

; \chardef, \mathchardef, \countdef and its kin: a control sequence is a character's number or a
; register (tex.web 1224).
(def %shorthand!
  (fn (_ t def!)
    (def kind (tx t t-chr))
    (def cell (%r-token t))
    (def! cell c-relax 256)
    (scan-optional-equals t)
    (match ((int= kind 0) (def! cell c-char-given (scan-char-num t)))
           ((int= kind 1) (def! cell c-math-given (scan-fifteen-bit-int t)))
           ((int= kind 2) (def! cell c-assign-int (vref (scan-eight-bit-int t) (registers t 0))))
           ((int= kind 3) (def! cell c-assign-dimen (vref (scan-eight-bit-int t) (registers t 1))))
           ((int= kind 4) (def! cell c-assign-glue (vref (scan-eight-bit-int t) (registers t 2))))
           ((int= kind 5) (def! cell c-assign-mu-glue (vref (scan-eight-bit-int t) (registers t 3))))
           (#t (def! cell c-assign-toks (vref (scan-eight-bit-int t) (registers t 5)))))))

; A token list is given to CELL: another register's or parameter's, or
; the tokens in braces that follow.  \output keeps its list in braces of
; its own (tex.web 1226).
(def %toks!
  (fn (_ t cell def!)
    (scan-optional-equals t)
    (get-non-blank-non-relax t)
    (def cmd (tx t t-cmd))
    (def from
      (match ((int= cmd c-toks-register) (vref (scan-eight-bit-int t) (registers t 5)))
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
      ((int= cmd c-toks-register) ((fn (_ cell) (%toks! t cell def!)) (vref (scan-eight-bit-int t) (registers t 5))))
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
                         (when (if (int< n 1) #t (int< 32767 n)) (tex-error t (Str8 append "Bad space factor (" (Str8 str n) ")")))
                         (%space-factor! t n))
                       (scan-int t)))))
         (tx t t-chr)))
      ((int= cmd c-assign-glue)
        ((fn (_ cell) (scan-optional-equals t) (def! cell 0 (scan-glue t 2))) (tx t t-chr)))
      ((int= cmd c-assign-mu-glue)
        ((fn (_ cell) (scan-optional-equals t) (def! cell 0 (scan-glue t 3))) (tx t t-chr)))
      ; \textfont, \scriptfont and \scriptscriptfont of a math family.
      ((int= cmd c-def-family)
        ((fn (_ size)
           ((fn (_ cell) (scan-optional-equals t) (def! cell 0 (scan-font-ident t)))
            (vref (int+ size (scan-four-bit-int t)) (tx t t-fams))))
         (tx t t-chr)))
      ; A font's parameters, its \hyphenchar and its \skewchar are the
      ; font's own, whatever the group (tex.web 1253).
      ((int= cmd c-assign-font-dimen)
        ((fn (_ place) (scan-optional-equals t) (vset! (rest place) (scan-normal-dimen t) (first place)))
         (scan-font-dimen t #t)))
      ((int= cmd c-assign-font-int)
        ((fn (_ which)
           ((fn (_ f) (scan-optional-equals t) (vset! which (scan-int t) ((tx t t-font-ints) get f)))
            (scan-font-ident t)))
         (tx t t-chr)))
      ((int= cmd c-hyph-data) (%hyph-data! t))
      ; \prevgraf is the vertical list's that the paragraph is in (tex.web
      ; 1244).
      ((int= cmd c-set-prev-graf)
        ((fn (_ frame)
           (scan-optional-equals t)
           ((fn (_ n)
              (when (int< n 0) (tex-error t (Str8 append "Bad \\prevgraf (" (Str8 str n) ")")))
              (vset! 3 n frame))
            (scan-int t)))
         ((fn (self l) (if ((fn (_ m) (if (int= m %vmode) #t (int= m (int- 0 %vmode)))) (vref 0 (first l))) (first l)
                           (self (rest l))))
          (tx t t-nest))))
      ; \parshape=N and N pairs, a line's indentation and its width
      ; (tex.web 1248).
      ; The page's own dimensions, \deadcycles and \insertpenalties are
      ; what they are whatever the group (tex.web 1245, 1246).
      ((int= cmd c-set-page-dimen)
        ((fn (_ which) (scan-optional-equals t) (page-dimen! t which (scan-normal-dimen t))) (tx t t-chr)))
      ((int= cmd c-set-page-int)
        ((fn (_ which)
           (scan-optional-equals t)
           (if (int= which 0) (page-dead-cycles! t (scan-int t)) (page-insert-penalties! t (scan-int t))))
         (tx t t-chr)))
      ((int= cmd c-set-shape)
        (do (scan-optional-equals t)
            (def! (tx t t-par-shape) 0
              ((fn (self k)
                 (if (int< k 1) ()
                     ((fn (_ indent) ((fn (_ width) (pair (pair indent width) (self (int- k 1)))) (scan-normal-dimen t)))
                      (scan-normal-dimen t))))
               (scan-int t)))))
      ((int= cmd c-register)
        ((fn (_ kind)
           ((fn (_ cell)
              (scan-optional-equals t)
              (def! cell 0
                (match ((int= kind 0) (scan-int t)) ((int= kind 1) (scan-normal-dimen t)) (#t (scan-glue t kind)))))
            (vref (scan-eight-bit-int t) (registers t kind))))
         (tx t t-chr)))
      ((if (int< cmd c-advance) #f (not (int< c-divide cmd))) (%arithmetic! t cmd def!))
      ((int= cmd c-def-code) (%code! t def!))
      ((int= cmd c-set-font) (def! (tx t t-cur-font) 0 (tx t t-chr)))
      ((int= cmd c-def-font) (%new-font! t def!))
      ((int= cmd c-def) (%def! t (tx t t-chr) prefixes global?))
      ((int= cmd c-let) (%let! t (int= (tx t t-chr) 1) def!))
      ((int= cmd c-shorthand-def) (%shorthand! t def!))
      (#t (tex-missing t "every assignment")))
    ; The token \afterassignment kept is read next (tex.web 1269).
    ((fn (_ tok) (unless (null? tok) (do (tx! t t-after-token ()) (back-token! t tok)))) (tx t t-after-token))))

; --- the commands ------------------------------------------------------------

; One command read and obeyed (tex.web 1045).
(def %step!
  (fn (_ t)
    (tick! t)
    (get-x-token t)
    (def cmd (tx t t-cmd))
    (def character? (if (int= cmd c-letter) #t (if (int= cmd c-other-char) #t (int= cmd c-char-given))))
    (match
      ((if (%math? t) (%math-step! t cmd) #f) ())
      ((int= cmd c-relax) ())
      ((int= cmd c-spacer) (when (%horizontal? t) (%space! t)))
      (character? (if (%horizontal? t) (%characters! t (tx t t-chr)) (%back-to-new-graf! t)))
      ((int= cmd c-char-num) (if (%horizontal? t) (%characters! t (scan-char-num t)) (%back-to-new-graf! t)))
      ((int= cmd c-ex-space)
        (if (%horizontal? t) ((fn (_ sf) (%space-factor! t 1000) (%space! t) (%space-factor! t sf)) (%space-factor t))
            (%back-to-new-graf! t)))
      ((int= cmd c-left-brace) (group-begin! t %simple-group ()))
      ((int= cmd c-right-brace) (%right-brace! t))
      ((int= cmd c-begin-group) (group-begin! t %semi-simple-group ()))
      ((int= cmd c-end-group)
        (match ((null? (group-code t)) (tex-error t "Extra \\endgroup"))
               ((int= (group-code t) %semi-simple-group) (%unsave! t))
               (#t (tex-error t "Extra \\endgroup"))))
      ((int= cmd c-end-cs-name) (tex-error t "Extra \\endcsname"))
      ((int= cmd c-after-assignment) (do (get-next t) (tx! t t-after-token (tx t t-tok))))
      ((int= cmd c-after-group) (do (get-next t) (group-after! t (tx t t-tok))))
      ((int= cmd c-ignore-spaces) (do (get-non-blank t) (back-input! t)))
      ((int= cmd c-penalty)
        (do (%append! t (penalty-node (scan-int t)))
            (when (int= (%mode t) %vmode) (%build-page! t))))
      ((int= cmd c-mark) (%append! t (mark-node (scan-toks t #f #t ""))))
      ((int= cmd c-insert) (%insert! t))
      ((int= cmd c-vadjust) (if (%vertical? t) (%cant t "vadjust") (%insert! t)))
      ((int= cmd c-remove-item) (%delete-last! t))
      ((int= cmd c-case-shift) (%case-shift! t))
      ((int= cmd c-message) (%message! t))
      ((int= cmd c-extension) (%extension! t))
      ; \indent in a horizontal list is an empty box \parindent wide, and
      ; \noindent nothing (tex.web 1093).
      ((int= cmd c-start-par)
        (match ((not (%horizontal? t)) (%new-graf! t (int= (tx t t-chr) 1)))
               ((int= (tx t t-chr) 1)
                 (do (%append! t (null-box (dimen-par t d-par-indent))) (%space-factor! t 1000)))
               (#t ())))
      ((int= cmd c-ital-corr) (if (%vertical? t) (%cant t "/") (%italic-correction! t)))
      ((int= cmd c-discretionary) (if (%vertical? t) (%back-to-new-graf! t) (%discretionary! t)))
      ; A math character belongs to math, and so do the quantities that
      ; can only be read (tex.web 1046, 1048).
      ((int= cmd c-math-shift) (if (%vertical? t) (%back-to-new-graf! t) (%init-math! t)))
      ((if (int= cmd c-math-given) #t (if (int= cmd c-sup-mark) #t (if (int= cmd c-sub-mark) #t
          (if (int= cmd c-math-char-num) #t (if (int= cmd c-delim-num) #t (if (int= cmd c-mskip) #t
          (if (int= cmd c-mkern) #t (if (int= cmd c-math-accent) #t
          (if (int= cmd c-radical) #t (if (int< cmd c-left-right) #f (int< cmd c-case-shift)))))))))))
        (tex-error t "Missing $ inserted"))
      ((int= cmd c-eq-no) (%cant t (if (int= (tx t t-chr) 1) "leqno" "eqno")))
      ((int= cmd c-last-item)
        (%cant t ((fn (_ n) (match ((int= n 0) "lastpenalty") ((int= n 1) "lastkern") ((int= n 2) "lastskip")
                                   ((int= n 3) "inputlineno") (#t "badness")))
                  (tx t t-chr))))
      ((int= cmd c-kern)
        (if (if (%horizontal? t) #t (%vertical? t)) (%append! t (explicit-kern-node (scan-normal-dimen t)))
            (tex-missing t "math")))
      ((int= cmd c-vskip)
        (if (%vertical? t) ((fn (_ g) (%append! t (glue-node g))) (%hskip-glue t (tx t t-chr)))
            (%head-for-vmode! t)))
      ((int= cmd c-hrule)
        (if (%vertical? t) (do (%append! t (%rule-spec t #f)) (%prev-depth! t %ignore-depth))
            (if (int< (%mode t) 0) (tex-error t "You can't use `\\hrule' here except with leaders") (%head-for-vmode! t))))
      ((int= cmd c-vrule)
        (if (%horizontal? t) (do (%append! t (%rule-spec t #t)) (%space-factor! t 1000))
            (%back-to-new-graf! t)))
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
      ((int= cmd c-un-hbox) (if (%horizontal? t) (%unpackage! t n-hlist) (%back-to-new-graf! t)))
      ((int= cmd c-un-vbox) (if (%vertical? t) (%unpackage! t n-vlist) (%head-for-vmode! t)))
      ((int= cmd c-hskip)
        (if (%horizontal? t) ((fn (_ g) (%append! t (glue-node g))) (%hskip-glue t (tx t t-chr)))
            (%back-to-new-graf! t)))
      ; \par ends the paragraph being built.  Inside an \hbox it ends
      ; none, and between paragraphs it sets the next one's shape back
      ; (tex.web 1070, 1094).
      ((if (int= cmd c-par-end) (not (null? (tx t t-cs))) #f)
        (do (if (%vertical? t) (%normal-paragraph! t) (%end-graf! t))
            (when (int= (%mode t) %vmode) (%build-page! t))))
      ; \end ends the run when nothing waits and no page is begun.  Else
      ; it is read again after an empty line, glue that fills the page
      ; and a penalty that forces it out (tex.web 1054).
      ((if (int= cmd c-stop) (not (null? (tx t t-cs))) #f)
        (match ((int= (%mode t) %vmode)
                 (if (if (page-empty? t) (if (null? (vref 1 (%frame t))) (int= 0 (page-dead-cycles t)) #f) #f)
                     (tx! t t-done #t)
                     (do (back-input! t)
                         (%append! t (null-box (dimen-par t d-hsize)))
                         (%append! t (glue-node (spec-make 0 65536 0 2 0)))
                         (%append! t (penalty-node -1073741824))
                         (%build-page! t))))
               ((int= (%mode t) (int- 0 %vmode)) (%cant t "end"))
               (#t (%head-for-vmode! t))))
      ((int= cmd c-halign) (if (%vertical? t) (%init-align! t) (%head-for-vmode! t)))
      ((int= cmd c-valign) (if (%horizontal? t) (%init-align! t) (%back-to-new-graf! t)))
      ((int= cmd c-endv) (%endv! t))
      ((if (int= cmd c-tab-mark) #t (int= cmd c-car-ret)) (%align-error! t))
      ((int= cmd c-no-align) (tex-error t "Misplaced \\noalign"))
      ((int= cmd c-omit) (tex-error t "Misplaced \\omit"))
      ((int= cmd c-make-box) (%begin-box! t 0))
      ((int= cmd c-leader-ship)
        (%scan-box! t (if (int= (tx t t-chr) 99) %to-page (int+ %leaders (int- (tx t t-chr) 100)))))
      ((int< c-max-non-prefixed cmd) (%prefixed! t))
      (#t (tex-missing t (Str8 append "the command numbered " (Str8 str cmd)))))))

; --- a run -------------------------------------------------------------------

; A run of IniTeX, its primitives defined: FIND-FONT, DATE, OPEN-INPUT and
; TERMINAL as tex-make takes them, and SINK the function the DVI file's
; bytes are given to.
(def tex-new
  (fn (_ find-font date sink open-input terminal)
    (def t (tex-make find-font date open-input terminal))
    (tx! t t-page (page-make))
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
    (primitive! t "leaders" c-leader-ship 100)
    (primitive! t "cleaders" c-leader-ship 101)
    (primitive! t "xleaders" c-leader-ship 102)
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
    (primitive! t "lccode" c-def-code (lit lc))
    (primitive! t "uccode" c-def-code (lit uc))
    (primitive! t "mathcode" c-def-code (lit math))
    (primitive! t "delcode" c-def-code (lit del))
    (primitive! t "lowercase" c-case-shift (lit lc))
    (primitive! t "uppercase" c-case-shift (lit uc))
    (primitive! t "textfont" c-def-family 0)
    (primitive! t "scriptfont" c-def-family 16)
    (primitive! t "scriptscriptfont" c-def-family 32)
    (primitive! t "fontdimen" c-assign-font-dimen 0)
    (primitive! t "hyphenchar" c-assign-font-int 0)
    (primitive! t "skewchar" c-assign-font-int 1)
    (primitive! t "muskip" c-register 3)
    (primitive! t "penalty" c-penalty 0)
    (primitive! t "unpenalty" c-remove-item n-penalty)
    (primitive! t "unkern" c-remove-item n-kern)
    (primitive! t "unskip" c-remove-item n-glue)
    (primitive! t "ignorespaces" c-ignore-spaces 0)
    (primitive! t "afterassignment" c-after-assignment 0)
    (primitive! t "aftergroup" c-after-group 0)
    (primitive! t "/" c-ital-corr 0)
    (primitive! t "discretionary" c-discretionary 0)
    (primitive! t "-" c-discretionary 1)
    (primitive! t "parshape" c-set-shape 0)
    (primitive! t "prevgraf" c-set-prev-graf 0)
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
    (all! c-message 0 (list "message" "errmessage"))
    (all! c-extension 0 (list "openout" "write" "closeout" "special" "immediate" "setlanguage"))
    (all! c-last-item 0 (list "lastpenalty" "lastkern" "lastskip" "inputlineno" "badness"))
    (all! c-set-page-dimen 0
      (list "pagegoal" "pagetotal" "pagestretch" "pagefilstretch" "pagefillstretch" "pagefilllstretch"
            "pageshrink" "pagedepth"))
    (all! c-set-page-int 0 (list "deadcycles" "insertpenalties"))
    (primitive! t "mark" c-mark 0)
    (primitive! t "topmark" c-top-bot-mark 0)
    (primitive! t "firstmark" c-top-bot-mark 1)
    (primitive! t "botmark" c-top-bot-mark 2)
    (primitive! t "splitfirstmark" c-top-bot-mark 3)
    (primitive! t "splitbotmark" c-top-bot-mark 4)
    (primitive! t "mathchar" c-math-char-num 0)
    (primitive! t "delimiter" c-delim-num 0)
    (all! c-math-comp n-ord (list "mathord" "mathop" "mathbin" "mathrel" "mathopen" "mathclose" "mathpunct" "mathinner"))
    (primitive! t "underline" c-math-comp n-under)
    (primitive! t "overline" c-math-comp n-over)
    (all! c-limit-switch 0 (list "displaylimits" "limits" "nolimits"))
    (all! c-above 0 (list "above" "over" "atop" "abovewithdelims" "overwithdelims" "atopwithdelims"))
    (primitive! t "displaystyle" c-math-style 0)
    (primitive! t "textstyle" c-math-style 2)
    (primitive! t "scriptstyle" c-math-style 4)
    (primitive! t "scriptscriptstyle" c-math-style 6)
    (primitive! t "mathchoice" c-math-choice 0)
    (primitive! t "nonscript" c-non-script 0)
    (primitive! t "vcenter" c-vcenter 0)
    (primitive! t "left" c-left-right n-left)
    (primitive! t "right" c-left-right n-right)
    (primitive! t "radical" c-radical 0)
    (primitive! t "mathaccent" c-math-accent 0)
    (all! c-eq-no 0 (list "eqno" "leqno"))
    (primitive! t "mskip" c-mskip 5)
    (primitive! t "mkern" c-mkern 99)
    (primitive! t "halign" c-halign 0)
    (primitive! t "valign" c-valign 0)
    (primitive! t "noalign" c-no-align 0)
    (primitive! t "omit" c-omit 0)
    (primitive! t "span" c-tab-mark %span-code)
    (primitive! t "cr" c-car-ret %cr-code)
    (primitive! t "crcr" c-car-ret %cr-cr-code)
    (primitive! t "insert" c-insert 0)
    (primitive! t "vadjust" c-vadjust 0)
    (all! c-start-par 0 (list "noindent" "indent"))
    (all! c-hyph-data 0 (list "hyphenation" "patterns"))
    (all! c-shorthand-def 0 (list "chardef" "mathchardef" "countdef" "dimendef" "skipdef" "muskipdef" "toksdef"))
    (all! c-convert 0 (list "number" "romannumeral" "string" "meaning" "fontname" "jobname"))
    (all! c-if-test 0
      (list "if" "ifcat" "ifnum" "ifdim" "ifodd" "ifvmode" "ifhmode" "ifmmode" "ifinner" "ifvoid" "ifhbox"
            "ifvbox" "ifx" "ifeof" "iftrue" "iffalse" "ifcase"))
    (all! c-fi-or-else 2 (list "fi" "else" "or"))
    (tx! t t-expand tex-expand)
    (tx! t t-nest (list (Vector of %vmode () %ignore-depth 0)))
    (tx! t t-dvi (dvi-make sink))
    t))

; The run T obeys its input to \end, and the DVI file is finished: #t when
; there is one, #f when no page was shipped.
(def tex-run!
  (fn (_ t)
    ((fn (self) (unless (tx t t-done) (do (%step! t) (self)))))
    (dvi-finish! (tx t t-dvi) (int-par t i-mag))))

(provide tex/build tex-new tex-run!)
