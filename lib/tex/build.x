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
; What is obeyed so far is a run with no macros and no paragraphs: the
; assignments of \catcode and the integer parameters, \font and a font's
; selector, braces, \hbox{...} at its natural width, characters with their
; font's ligatures and kerns, spaces, \shipout and \end.  Anything else
; stops the run saying what x-tex does not yet have.
(module tex/build)

(import x/type/dict)
(import tex/arith xn-over-d)
(import tex/state
  c-relax c-left-brace c-right-brace c-spacer c-letter c-other-char c-par-end c-stop c-char-num
  c-make-box c-leader-ship c-ex-space c-char-given c-max-non-prefixed c-assign-int c-def-code
  c-set-font c-def-font
  t-cats t-fonts t-font-count t-cur-font t-cmd t-chr t-cs t-nest t-dvi t-find-font t-font-glue
  t-par t-done i-mag
  tx tx! cell-value cell-name tex-error tex-missing group-begin! group-code group-end! define!
  cell-set! cs-cell primitive! int-par sf-code tex-make)
(import tex/mouth get-next back-input!)
(import tex/scan get-x-token get-non-blank-non-relax scan-optional-equals scan-left-brace scan-keyword
        scan-int scan-char-num scan-file-name)
(import tex/tfm tfm-load tfm-name tfm-design-size tfm-size tfm-param tfm-char? tfm-lig-kern)
(import tex/dvi dvi-make dvi-finish!)
(import tex/box char-node ligature-node kern-node glue-spec glue-node hpack ship-out)
(import x/core/doors int+ int- int< int= str-byte-len str-byte-ref char->int)

(def %vmode 1)
(def %hmode 102)

; The kinds of group.
(def %simple-group 1)
(def %hbox-group 2)

; Where a finished box goes: onto the current list, or out as a page.
(def %to-list 0)
(def %to-page 1073742336)

; --- the list being built ----------------------------------------------------
(def %frame (fn (_ t) (first (tx t t-nest))))
(def %mode (fn (_ t) (Vector ref 0 (%frame t))))
(def %horizontal? (fn (_ t) ((fn (_ m) (if (int= m %hmode) #t (int= m (int- 0 %hmode)))) (%mode t))))
(def %append! (fn (_ t node) ((fn (_ f) (Vector set! 1 (pair node (Vector ref 1 f)) f)) (%frame t))))
(def %space-factor (fn (_ t) (Vector ref 2 (%frame t))))
(def %space-factor! (fn (_ t n) (Vector set! 2 n (%frame t))))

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
(def %space!
  (fn (_ t)
    (def f (cell-value (tx t t-cur-font)))
    (def font (if (int= f 0) () ((tx t t-fonts) get f)))
    (def param (fn (_ n) (if (null? font) 0 (tfm-param font n))))
    (def glues (tx t t-font-glue))
    (def normal
      ((fn (_ got) (match ((null? got) ((fn (_ s) (glues set! f s) s) (glue-spec (param 2) (param 3) (param 4))))
                          (#t got)))
       (glues get f)))
    (def sf (%space-factor t))
    (%append! t
      (glue-node
        (match ((int= sf 1000) normal)
               (#t (glue-spec (int+ (Vector ref 0 normal) (if (int< sf 2000) 0 (param 7)))
                              (first (xn-over-d (Vector ref 1 normal) sf 1000))
                              (first (xn-over-d (Vector ref 2 normal) 1000 sf)))))))))

; --- boxes -------------------------------------------------------------------

; A box construction begins, its box bound for WHERE: \hbox{ opens a group
; and a list in restricted horizontal mode (tex.web 1079-1083).
(def %begin-box!
  (fn (_ t where)
    (unless (int= (tx t t-chr) (int+ 4 %hmode)) (tex-missing t "every kind of box"))
    (when (scan-keyword t "to") (tex-missing t "\\hbox to a width"))
    (when (scan-keyword t "spread") (tex-missing t "\\hbox spread by a width"))
    (group-begin! t %hbox-group (list where))
    (scan-left-brace t)
    (tx! t t-nest (pair (Vector of (int- 0 %hmode) () 1000) (tx t t-nest)))))

; The box BOX is finished and goes WHERE it was bound (tex.web 1075).
(def %box-end!
  (fn (_ t where box)
    (match ((int= where %to-page) (ship-out t box))
           ((%horizontal? t) (do (%space-factor! t 1000) (%append! t box)))
           (#t (tex-missing t "a box in a vertical list")))))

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
                (%box-end! t (first words) (hpack t nodes)))
              (group-end! t) (List reverse (Vector ref 1 (%frame t)))))
           (#t (tex-missing t "every kind of group")))))

; --- assignments -------------------------------------------------------------

; \font\NAME=FILE: the font is loaded, once for a size, and NAME selects
; it (tex.web 1257-1260).
(def %new-font!
  (fn (_ t)
    ((fn (self) (get-next t) (when (if (null? (tx t t-cs)) (int= (tx t t-cmd) c-spacer) #f) (self))))
    (when (null? (tx t t-cs)) (tex-error t "Missing control sequence inserted"))
    (def u (tx t t-cs))
    (define! t u c-set-font 0)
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
      (match ((scan-keyword t "at") (tex-missing t "\\font at a size"))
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
    (Vector set! 2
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

; The assignment the token last read begins (tex.web 1211).
(def %prefixed!
  (fn (_ t)
    (def cmd (tx t t-cmd))
    (match
      ((int= cmd c-assign-int)
        ((fn (_ cell) (scan-optional-equals t) (cell-set! t cell (scan-int t))) (tx t t-chr)))
      ((int= cmd c-def-code)
        (do (unless (eq? (tx t t-chr) (lit cat)) (tex-missing t "every code table"))
            ((fn (_ c)
               (scan-optional-equals t)
               ((fn (_ n)
                  (when (if (int< n 0) #t (int< 15 n))
                    (tex-error t (Str8 append "Invalid code (" (Str8 str n) "), should be in the range 0..15")))
                  (cell-set! t (Vector ref c (tx t t-cats)) n))
                (scan-int t)))
             (scan-char-num t))))
      ((int= cmd c-set-font) (cell-set! t (tx t t-cur-font) (tx t t-chr)))
      ((int= cmd c-def-font) (%new-font! t))
      (#t (tex-missing t "every assignment")))))

; --- the commands ------------------------------------------------------------

; One command read and obeyed (tex.web 1045).
(def %step!
  (fn (_ t)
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
      ; \par ends no paragraph inside an \hbox, and between paragraphs
      ; there is none to end.
      ((if (int= cmd c-par-end) (not (null? (tx t t-cs))) #f) ())
      ((if (int= cmd c-stop) (not (null? (tx t t-cs))) #f)
        (match ((int= (%mode t) %vmode) (tx! t t-done #t))
               (#t (tex-error t "Missing } inserted"))))
      ((int= cmd c-make-box) (%begin-box! t %to-list))
      ((int= cmd c-leader-ship)
        (do (unless (int= (tx t t-chr) 99) (tex-missing t "leaders"))
            (get-non-blank-non-relax t)
            (unless (int= (tx t t-cmd) c-make-box) (tex-error t "A <box> was supposed to be here"))
            (%begin-box! t %to-page)))
      ((int< c-max-non-prefixed cmd) (%prefixed! t))
      (#t (tex-missing t (Str8 append "the command numbered " (Str8 str cmd)))))))

; --- a run -------------------------------------------------------------------

; A run of IniTeX, its primitives defined: FIND-FONT and DATE as tex-make
; takes them, and SINK the function the DVI file's bytes are given to.
(def tex-new
  (fn (_ find-font date sink)
    (def t (tex-make find-font date))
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
    (tx! t t-nest (list (Vector of %vmode () 0)))
    (tx! t t-dvi (dvi-make sink))
    t))

; The run T obeys its input to \end, and the DVI file is finished: #t when
; there is one, #f when no page was shipped.
(def tex-run!
  (fn (_ t)
    ((fn (self) (unless (tx t t-done) (do (%step! t) (self)))))
    (dvi-finish! (tx t t-dvi) (int-par t i-mag))))

(provide tex/build tex-new tex-run!)
