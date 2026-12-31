; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/scan.x -- the pieces of a command read from the tokens
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A command's arguments are in the tokens that follow it: a number, a
; keyword, an equals sign that may be left out, a file's name (tex.web
; parts 26 and 29).  Each routine here reads one and leaves the next token
; unread.
(module tex/scan)

(import tex/vec vref vset!)
(import tex/state
  c-relax c-left-brace c-right-brace c-spacer c-other-char c-min-internal c-char-given
  c-assign-int c-def-code c-set-font c-def-font c-max-internal c-max-command c-register t-expand
  tick! cs-token? tok<? c-assign-dimen c-assign-glue t-radix registers spec-make spec-width
  spec-stretch spec-shrink spec-stretch-order spec-shrink-order spec-zero prepare-mag!
  c-toks-register c-assign-toks t-naming c-set-aux c-set-box-dimen t-boxes c-math-given
  c-last-item c-assign-mu-glue c-assign-font-dimen c-assign-font-int c-def-family t-fams
  t-font-ids t-font-ints code-of t-last-badness c-set-prev-graf c-set-shape t-par-shape
  c-set-page-dimen c-set-page-int t-fonts t-font-count t-cur-font t-cmd t-chr t-cs t-tok t-align
  t-nest t-font-glue tx tx! cell-value cell-name cell-code tex-error tex-missing i-mag
  i-escape-char int-par)
(import tex/arith xn-over-d round-decimals nx-plus-y)
(import tex/tfm tfm-params tfm-params!)
(import tex/box node-kind n-glue n-kern n-penalty)
(import tex/page page-last page-dimen page-dead-cycles page-insert-penalties)
(import tex/mouth get-next back-input! back-list! line-number)
(import x/codec/bytes)
(import x/core/doors int+ int- int* int/ int% int< int= char->int str-byte-ref str-byte-len str-byte-sub)

; A character token's number: other characters start at 3072 and letters
; at 2816.
(def %other 3072)
(def %letter 2816)

; Whether the token last read is the other character C.
(def %other?
  (fn (_ t c)
    (if (null? (tx t t-cs)) (if (int= (tx t t-cmd) c-other-char) (int= (tx t t-chr) c) #f) #f)))

; The next token that is a command: what expands is expanded until one is
; read (tex.web 380).  The expander is the run's, tex/expand's, which
; itself reads through here.
(def get-x-token
  (fn (self t)
    (get-next t)
    (when (int< c-max-command (tx t t-cmd))
      (do (tick! t) ((tx t t-expand) t) (self t)))))

; The next token that is not a blank, and the next that is neither a
; blank nor \relax (tex.web 406, 404).
(def get-non-blank
  (fn (self t)
    (get-x-token t)
    (when (int= (tx t t-cmd) c-spacer) (self t))))
(def get-non-blank-non-relax
  (fn (self t)
    (get-x-token t)
    (when (if (int= (tx t t-cmd) c-spacer) #t (int= (tx t t-cmd) c-relax)) (self t))))

; An equals sign, when one is next (tex.web 405).
(def scan-optional-equals
  (fn (_ t)
    (get-non-blank t)
    (unless (%other? t 61) (back-input! t))))

; A left brace, which must be next (tex.web 403).
(def scan-left-brace
  (fn (_ t)
    (get-non-blank-non-relax t)
    (unless (int= (tx t t-cmd) c-left-brace) (tex-error t "Missing { inserted"))))

; Whether the keyword WORD, given in small letters, is next, in letters of
; either case and of any category; when it is not, the tokens looked at
; are read again (tex.web 407).
(def scan-keyword
  (fn (_ t word)
    ((fn (self k seen)
       (match
         ((int= k (Str8 length word)) #t)
         (#t
           (do (get-x-token t)
               ((fn (_ c)
                  (match
                    ((if (null? (tx t t-cs)) (if (int= (tx t t-chr) c) #t (int= (tx t t-chr) (int- c 32))) #f)
                      (self (int+ k 1) (pair (tx t t-tok) seen)))
                    ((if (int= (tx t t-cmd) c-spacer) (null? seen) #f) (self k seen))
                    (#t (do (back-input! t)
                            (unless (null? seen) (back-list! t (List reverse seen)))
                            #f))))
                (char->int (str-byte-ref word k)))))))
     0 ())))

; A space, when one is next (tex.web 443).
(def %scan-optional-space
  (fn (_ t)
    (get-x-token t)
    (unless (int= (tx t t-cmd) c-spacer) (back-input! t))))

; Whether the token last read names an internal quantity.
(def %internal?
  (fn (_ t) (if (int< (tx t t-cmd) c-min-internal) #f (not (int< c-max-internal (tx t t-cmd))))))

; The parameters of the font numbered F, a vector with the first at 0.
(def %font-params
  (fn (_ t f) (if (int= f 0) (vref 2 ((tx t t-font-ints) get 0)) (tfm-params ((tx t t-fonts) get f)))))

; How many parameters the font numbered F has.
(def font-param-count (fn (_ t f) (Vector length (%font-params t f))))

; Parameter N of the font numbered F, 0 for one it does not have.
(def font-param
  (fn (_ t f n) ((fn (_ ps) (if (int< (Vector length ps) n) 0 (vref (int- n 1) ps))) (%font-params t f))))

; The font a font identifier names, its number: \font is the current
; one, a font's selector its own, and \textfont and its kin a family's
; (tex.web 577).
(def scan-font-ident
  (fn (_ t)
    (get-non-blank t)
    (def cmd (tx t t-cmd))
    (match ((int= cmd c-def-font) (cell-value (tx t t-cur-font)))
           ((int= cmd c-set-font) (tx t t-chr))
           ((int= cmd c-def-family)
             ((fn (_ size) (cell-value (vref (int+ size (scan-four-bit-int t)) (tx t t-fams)))) (tx t t-chr)))
           (#t (tex-error t "Missing font identifier")))))

; The font numbered F as TeX names it in a message.
(def %font-name
  (fn (_ t f)
    (def w (Bytes writer))
    ((fn (_ c) (unless (if (int< c 0) #t (int< 255 c)) (Bytes put-u8 w c))) (int-par t i-escape-char))
    ((fn (_ name) (Bytes put w (list name 0 (str-byte-len name)))) (cell-name ((tx t t-font-ids) get f)))
    ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written w))))

; The place of a font's parameter, read as its number and the font:
; (PARAMETERS . INDEX).  The font loaded last is given more parameters
; when it has too few, all zero; and when WRITING? the space between
; words, the glue made of it is made again (tex.web 578-580).
(def scan-font-dimen
  (fn (_ t writing?)
    (def n (scan-int t))
    (def f (scan-font-ident t))
    (def ps (%font-params t f))
    (def has (Vector length ps))
    (when (if writing? (if (int< 1 n) (int< n 5) #f) #f) ((tx t t-font-glue) set! f ()))
    (match
      ((if (int< 0 n) (not (int< has n)) #f) (pair ps (int- n 1)))
      ((if (int< 0 n) (int= f (tx t t-font-count)) #f)
        ((fn (_ more)
           ((fn (self i) (when (int< i has) (do (vset! i (vref i ps) more) (self (int+ i 1))))) 0)
           (if (int= f 0) (vset! 2 more ((tx t t-font-ints) get 0)) (tfm-params! ((tx t t-fonts) get f) more))
           (pair more (int- n 1)))
         (Vector make n 0)))
      (#t (tex-error t (Str8 append "Font " (%font-name t f) " has only " (Str8 str has) " fontdimen parameters"))))))

; The internal quantity the token last read names, (LEVEL . VALUE): level
; 0 a whole number, 1 a dimension, 2 glue, 3 math glue, 4 a font, its
; number, and 5 a token list (tex.web 410, 413).
(def scan-internal
  (fn (_ t)
    (def cmd (tx t t-cmd))
    (match ((int= cmd c-assign-int) (pair 0 (cell-value (tx t t-chr))))
           ((int= cmd c-assign-dimen) (pair 1 (cell-value (tx t t-chr))))
           ((int= cmd c-assign-glue) (pair 2 (cell-value (tx t t-chr))))
           ((int= cmd c-assign-mu-glue) (pair 3 (cell-value (tx t t-chr))))
           ((int= cmd c-assign-toks) (pair 5 (cell-value (tx t t-chr))))
           ((int= cmd c-toks-register) (pair 5 (cell-value (vref (scan-eight-bit-int t) (registers t 5)))))
           ((if (int= cmd c-char-given) #t (int= cmd c-math-given)) (pair 0 (tx t t-chr)))
           ((int= cmd c-assign-font-dimen)
             ((fn (_ place) (pair 1 (vref (rest place) (first place)))) (scan-font-dimen t #f)))
           ((int= cmd c-assign-font-int)
             ((fn (_ which) (pair 0 (vref which ((tx t t-font-ints) get (scan-font-ident t))))) (tx t t-chr)))
           ; A font's identifier is the font's number.
           ((if (int= cmd c-def-family) #t (if (int= cmd c-set-font) #t (int= cmd c-def-font)))
             (do (back-input! t) (pair 4 (scan-font-ident t))))
           ; What the list being built ends with: \lastpenalty, \lastkern
           ; and \lastskip are nothing when it ends with something else.
           ; Then \inputlineno and \badness (tex.web 424).
           ; On the page itself, when nothing waits to go on it, they are
           ; of what last went.
           ((int= cmd c-last-item)
             ((fn (_ which tail page?)
                (def kind (if (null? tail) -1 (node-kind tail)))
                (match ((int= which 3) (pair 0 (line-number t)))
                       ((int< 3 which) (pair 0 (tx t t-last-badness)))
                       (page? ((fn (_ last) (pair which (if (null? last) spec-zero last))) (page-last t which)))
                       ((int= which 0) (pair 0 (if (int= kind n-penalty) (vref 1 tail) 0)))
                       ((int= which 1) (pair 1 (if (int= kind n-kern) (vref 1 tail) 0)))
                       (#t (pair 2 (if (int= kind n-glue) (vref 1 tail) spec-zero)))))
              (tx t t-chr) ((fn (_ l) (if (null? l) () (first l))) (vref 1 (first (tx t t-nest))))
              (if (int= 1 (vref 0 (first (tx t t-nest)))) (null? (vref 1 (first (tx t t-nest)))) #f)))
           ; The page's dimensions, \deadcycles and \insertpenalties
           ; (tex.web 419, 421).
           ((int= cmd c-set-page-dimen) (pair 1 (page-dimen t (tx t t-chr))))
           ((int= cmd c-set-page-int)
             (pair 0 (if (int= 0 (tx t t-chr)) (page-dead-cycles t) (page-insert-penalties t))))
           ; \wd, \ht and \dp of a box register, nothing when it is void.
           ((int= cmd c-set-box-dimen)
             ((fn (_ which)
                ((fn (_ box) (pair 1 (if (null? box) 0 (vref which box))))
                 (cell-value (vref (scan-eight-bit-int t) (tx t t-boxes)))))
              (tx t t-chr)))
           ; \prevdepth in a vertical list and \spacefactor in a horizontal
           ; one: the command's number is the mode it belongs to (tex.web
           ; 418).
           ((int= cmd c-set-aux)
             ((fn (_ frame vertical?)
                (unless (int= (if vertical? 1 102) ((fn (_ m) (if (int< m 0) (int- 0 m) m)) (vref 0 frame)))
                  (tex-error t (if vertical? "Improper \\prevdepth" "Improper \\spacefactor")))
                (pair (if vertical? 1 0) (vref 2 frame)))
              (first (tx t t-nest)) (int= (tx t t-chr) 1)))
           ; \prevgraf, of the vertical list the paragraph is in, and
           ; \parshape, the number of lines it shapes (tex.web 422, 423).
           ((int= cmd c-set-prev-graf)
             (pair 0 (vref 3 ((fn (self l) (if ((fn (_ m) (if (int= m 1) #t (int= m -1))) (vref 0 (first l))) (first l)
                                               (self (rest l))))
                              (tx t t-nest)))))
           ((int= cmd c-set-shape)
             (pair 0 ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) (cell-value (tx t t-par-shape)) 0)))
           ((int= cmd c-register)
             ((fn (_ kind) (pair kind (cell-value (vref (scan-eight-bit-int t) (registers t kind))))) (tx t t-chr)))
           ((int= cmd c-def-code)
             ((fn (_ table) (pair 0 (code-of t table (scan-char-num t)))) (tx t t-chr)))
           (#t (tex-missing t "every internal quantity")))))

; The same, made no more than LEVEL: glue counts as its width where a
; dimension is wanted, and a dimension as its scaled points where a whole
; number is; a font or a token list is no number, and math glue is no
; other kind of glue (tex.web 429).
(def %internal-to
  (fn (_ t level)
    ((fn (_ got)
       (match ((if (int< 3 (first got)) (int< level 5) #f) (tex-error t "Missing number, treated as zero"))
              ((if (int= (first got) 3) (int< level 3) #f) (tex-error t "Incompatible glue units"))
              ((if (int= (first got) 2) (int< level 2) #f) (pair (if (int< level 1) 0 1) (spec-width (rest got))))
              ((if (int= (first got) 1) (int< level 1) #f) (pair 0 (rest got)))
              (#t got)))
     (scan-internal t))))

; A whole number: signs, then a character constant after `, an internal
; quantity, or digits, octal after ' and hexadecimal after " (tex.web
; 440-445).  A constant past 2147483647 is TeX's error.
(def scan-int
  (fn (_ t)
    (tx! t t-radix 0)
    (def negative?
      ((fn (self neg?)
         (get-non-blank t)
         (match ((%other? t 45) (self (not neg?)))
                ((%other? t 43) (self neg?))
                (#t neg?)))
       #f))
    (def value
      (match
        ((%other? t 96)
          (do (get-next t)
              ((fn (_ c)
                 (when (if (int< c 0) #t (int< 255 c)) (tex-error t "Improper alphabetic constant"))
                 (%scan-optional-space t)
                 c)
               (match ((null? (tx t t-cs))
                        ; A brace taken as a character is not a brace.
                        (do (match ((int= (tx t t-cmd) c-left-brace) (tx! t t-align (int- (tx t t-align) 1)))
                                   ((int= (tx t t-cmd) c-right-brace) (tx! t t-align (int+ (tx t t-align) 1)))
                                   (#t ()))
                            (tx t t-chr)))
                      (#t (cell-code (tx t t-cs)))))))
        ((if (int< (tx t t-cmd) c-min-internal) #f (not (int< c-max-internal (tx t t-cmd))))
          (rest (%internal-to t 0)))
        (#t
          ((fn (_ radix)
             (tx! t t-radix radix)
             (unless (int= radix 10) (get-x-token t))
             (def most (match ((int= radix 10) 214748364) ((int= radix 8) 268435456) (#t 134217728)))
             (def digit
               (fn (_ tok)
                 (match ((cs-token? tok) ())
                        ((if (int< tok (int+ %other 48)) #f (if (int< tok (int+ %other (int+ 48 radix))) (int< tok (int+ %other 58)) #f))
                          (int- tok (int+ %other 48)))
                        ((not (int= radix 16)) ())
                        ((if (int< tok (int+ %letter 65)) #f (int< tok (int+ %letter 71))) (int- tok (int+ %letter 55)))
                        ((if (int< tok (int+ %other 65)) #f (int< tok (int+ %other 71))) (int- tok (int+ %other 55)))
                        (#t ()))))
             ((fn (self n any?)
                ((fn (_ d)
                   (match
                     ((null? d)
                       (do (unless any? (tex-error t "Missing number, treated as zero"))
                           (unless (int= (tx t t-cmd) c-spacer) (back-input! t))
                           n))
                     ((if (int< n most) #f (if (int< most n) #t (if (int< 7 d) #t (not (int= radix 10)))))
                       (tex-error t "Number too big"))
                     (#t (do (get-x-token t) (self (int+ (int* n radix) d) #t)))))
                 (digit (tx t t-tok))))
              0 #f))
           (match ((%other? t 39) 8) ((%other? t 34) 16) (#t 10))))))
    (if negative? (int- 0 value) value)))

; TeX's error for a number N out of its range: the words WHAT and the
; number (tex.web 91).
(def %bad (fn (_ t what n) (tex-error t (Str8 append what " (" (Str8 str n) ")"))))

; A character's number, 0 to 255 (tex.web 434).
(def scan-char-num
  (fn (_ t)
    (def n (scan-int t))
    (when (if (int< n 0) #t (int< 255 n)) (%bad t "Bad character code" n))
    n))

; A register's number, 0 to 255 (tex.web 433).
(def scan-eight-bit-int
  (fn (_ t)
    (def n (scan-int t))
    (when (if (int< n 0) #t (int< 255 n)) (%bad t "Bad register code" n))
    n))

; A number from 0 to 15, a math family's, and one from 0 to 32767, a math
; character's (tex.web 434, 436).
(def scan-four-bit-int
  (fn (_ t) ((fn (_ n) (when (if (int< n 0) #t (int< 15 n)) (%bad t "Bad number" n)) n) (scan-int t))))
(def scan-fifteen-bit-int
  (fn (_ t) ((fn (_ n) (when (if (int< n 0) #t (int< 32767 n)) (%bad t "Bad mathchar" n)) n) (scan-int t))))

; --- dimensions and glue -----------------------------------------------------

; Signs before a quantity: whether they make it negative.  The token after
; them is the one last read (tex.web 441).
(def %scan-signs
  (fn (self t negative?)
    (get-non-blank t)
    (match ((%other? t 45) (self t (not negative?)))
           ((%other? t 43) (self t negative?))
           (#t negative?))))

; Whether the token last read is a decimal point, a full stop or a comma.
(def %point? (fn (_ t) (if (%other? t 46) #t (%other? t 44))))

; The digits after a decimal point, which is read again first: their
; value in 65536ths (tex.web 452).
(def %fraction
  (fn (_ t)
    (get-next t)
    (def digits
      ((fn (self k acc)
         (get-x-token t)
         ((fn (_ tok)
            (match ((if (tok<? tok (int+ %other 48)) #f (tok<? tok (int+ %other 58)))
                     (self (int+ k 1) (if (int< k 17) (pair (int- tok (int+ %other 48)) acc) acc)))
                   (#t acc)))
          (tx t t-tok)))
       0 ()))
    (unless (int= (tx t t-cmd) c-spacer) (back-input! t))
    (round-decimals digits)))

(def %too-large (fn (_ t) (tex-error t "Dimension too large")))

; V and F 65536ths of a unit that is NUM over DEN points: (V . F) in
; points (tex.web 458).
(def %convert
  (fn (_ v f num den)
    ((fn (_ got)
       ((fn (_ f2) (pair (int+ (first got) (int/ f2 65536)) (int% f2 65536)))
        (int/ (int+ (int* num f) (int* 65536 (rest got))) den)))
     (xn-over-d v num den))))

; The units after the number V and F 65536ths, and the dimension they
; make it: (VALUE . ORDER), the order past 0 for fil, fill or filll, which
; INF? allows (tex.web 453-460).
(def %units
  (fn (_ t mu? inf? v f)
    (def font (cell-value (tx t t-cur-font)))
    ; Math glue's width, the only internal quantity that is in math units.
    (def mu-width
      (fn (_ got)
        (unless (int= (first got) 3) (tex-error t "Incompatible glue units"))
        (spec-width (rest got))))
    ; V and F of a unit that is U scaled points.
    (def of
      (fn (_ u)
        ((fn (_ got) (when (null? got) (%too-large t)) (pair got 0))
         (nx-plus-y v u (first (xn-over-d u f 65536)) 1073741823))))
    (def whole (fn (_ vf) (when (not (int< (first vf) 16384)) (%too-large t)) (pair (int+ (int* (first vf) 65536) (rest vf)) 0)))
    (def space-after (fn (_ got) (%scan-optional-space t) got))
    (match
      ((if inf? (scan-keyword t "fil") #f)
        (space-after
          (pair (first (whole (pair v f)))
                ((fn (self order)
                   (match ((not (scan-keyword t "l")) order)
                          ((int= order 3) (tex-error t "Illegal unit of measure (replaced by filll)"))
                          (#t (self (int+ order 1)))))
                 1))))
      (#t
        (do (get-non-blank t)
            (match
              ((%internal? t) (of (if mu? (mu-width (%internal-to t 3)) (rest (%internal-to t 1)))))
              (#t
                (do (back-input! t)
                    (match
                      (mu?
                        (if (scan-keyword t "mu") (space-after (whole (pair v f)))
                            (tex-error t "Illegal unit of measure (mu inserted)")))
                      ((scan-keyword t "em") (space-after (of (font-param t font 6))))
                      ((scan-keyword t "ex") (space-after (of (font-param t font 5))))
                      (#t
                        ((fn (_ vf)
                           (def as (fn (_ num den) (whole (%convert (first vf) (rest vf) num den))))
                           (space-after
                             (match ((scan-keyword t "pt") (whole vf))
                                    ((scan-keyword t "in") (as 7227 100))
                                    ((scan-keyword t "pc") (as 12 1))
                                    ((scan-keyword t "cm") (as 7227 254))
                                    ((scan-keyword t "mm") (as 7227 2540))
                                    ((scan-keyword t "bp") (as 7227 7200))
                                    ((scan-keyword t "dd") (as 1238 1157))
                                    ((scan-keyword t "cc") (as 14856 1157))
                                    ((scan-keyword t "sp") (pair (first vf) 0))
                                    (#t (tex-error t "Illegal unit of measure (pt inserted)")))))
                         (match ((scan-keyword t "true")
                                  (do (prepare-mag! t)
                                      (if (int= (int-par t i-mag) 1000) (pair v f) (%convert v f 1000 (int-par t i-mag)))))
                                (#t (pair v f))))))))))))))

; A dimension: (VALUE . ORDER) (tex.web 448).  With a COEFFICIENT, a
; whole number already read, only its units are read.  When MU? it is in
; math units, and when INF? it may be fil, fill or filll.
(def scan-dimen
  (fn (_ t mu? inf? coefficient)
    ; (NEGATIVE? VALUE FRACTION WHOLE?): WHOLE? when VALUE is the dimension
    ; itself, an internal one.
    (def head
      (match
        ((not (null? coefficient)) (list #f coefficient 0 #f))
        (#t
          ((fn (_ negative?)
             (match
               ((%internal? t)
                 ((fn (_ got)
                    (match ((not mu?) (list negative? (rest got) 0 (int= (first got) 1)))
                           ((int= (first got) 3) (list negative? (spec-width (rest got)) 0 #t))
                           ((int= (first got) 0) (list negative? (rest got) 0 #f))
                           (#t (tex-error t "Incompatible glue units"))))
                  (%internal-to t (if mu? 3 1))))
               (#t
                 (do (back-input! t)
                     ((fn (_ v) (list negative? v (if (if (int= (tx t t-radix) 10) (%point? t) #f) (%fraction t) 0) #f))
                      (if (%point? t) (do (tx! t t-radix 10) 0) (scan-int t)))))))
           (%scan-signs t #f)))))
    (def v (first (rest head)))
    (def negative? (if (int< v 0) (not (first head)) (first head)))
    (def got
      (match ((first (rest (rest (rest head)))) (pair (if (int< v 0) (int- 0 v) v) 0))
             (#t (%units t mu? inf? (if (int< v 0) (int- 0 v) v) (first (rest (rest head)))))))
    (when (not (int< (first got) 1073741824)) (%too-large t))
    (pair (if negative? (int- 0 (first got)) (first got)) (rest got))))

; A dimension with no fil (tex.web 448).
(def scan-normal-dimen (fn (_ t) (first (scan-dimen t #f #f ()))))

; Glue G with each part negated.
(def spec-negate
  (fn (_ g)
    (spec-make (int- 0 (spec-width g)) (int- 0 (spec-stretch g)) (int- 0 (spec-shrink g))
               (spec-stretch-order g) (spec-shrink-order g))))

; Glue of LEVEL, 2 or 3 for math glue: a dimension, then plus a stretch
; and minus a shrink when they are given (tex.web 461).
(def scan-glue
  (fn (_ t level)
    (def mu? (int= level 3))
    (def negative? (%scan-signs t #f))
    (def signed (fn (_ v) (if negative? (int- 0 v) v)))
    ; (WHOLE? . VALUE): glue itself when an internal quantity is glue, else
    ; the width.
    (def head
      (match
        ((%internal? t)
          ((fn (_ got)
             (match ((not (int< (first got) 2))
                      (do (unless (int= (first got) level) (tex-error t "Incompatible glue units"))
                          (pair #t (if negative? (spec-negate (rest got)) (rest got)))))
                    ((int= (first got) 1)
                      (do (when mu? (tex-error t "Incompatible glue units"))
                          (pair #f (signed (rest got)))))
                    (#t (pair #f (first (scan-dimen t mu? #f (signed (rest got))))))))
           (%internal-to t level)))
        (#t (do (back-input! t) (pair #f (signed (first (scan-dimen t mu? #f ()))))))))
    (match
      ((first head) (rest head))
      (#t
        ((fn (_ stretch)
           ((fn (_ shrink) (spec-make (rest head) (first stretch) (first shrink) (rest stretch) (rest shrink)))
            (if (scan-keyword t "minus") (scan-dimen t mu? #t ()) (pair 0 0))))
         (if (scan-keyword t "plus") (scan-dimen t mu? #t ()) (pair 0 0)))))))

; A file's name: the characters up to a space, or to a token that is not
; a character (tex.web 526).  While it is read the run says so, for an
; \input met then does not start (tex.web 378).
(def scan-file-name
  (fn (_ t)
    (tx! t t-naming #t)
    (get-non-blank t)
    (def w (Bytes writer))
    (def name (fn (_) (tx! t t-naming #f) (Bytes put-u8 w 0) (first (Bytes written w))))
    ((fn (self)
       (match
         ((if (int< c-other-char (tx t t-cmd)) #t (not (null? (tx t t-cs)))) (do (back-input! t) (name)))
         ((int= (tx t t-chr) 32) (name))
         (#t (do (Bytes put-u8 w (tx t t-chr)) (get-x-token t) (self))))))))

(provide tex/scan font-param-count get-x-token get-non-blank get-non-blank-non-relax scan-optional-equals
         scan-left-brace scan-keyword scan-internal scan-int scan-char-num scan-eight-bit-int
         scan-dimen scan-normal-dimen scan-glue spec-negate scan-four-bit-int scan-fifteen-bit-int
         scan-font-ident scan-font-dimen font-param
         scan-file-name)
