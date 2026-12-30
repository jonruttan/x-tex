; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/expand.x -- what the reader expands before a command is obeyed
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A macro, a conditional, \expandafter, \noexpand, \csname, \number and
; the like are not commands to obey: the reader replaces each by tokens
; and reads on (tex.web parts 25, 27 and 28).
;
; A macro's meaning is one token list.  First its parameter text: the
; tokens that must be matched in the input, with a c-match token where a
; parameter stands, ended by the c-end-match token.  Then its body, with a
; c-out-param token where an argument goes.
;
; A conditional not yet ended is a vector (LIMIT KIND): KIND the number
; of the test that began it, and LIMIT what may end its current part, 1
; while the test is still being read, 2 when only \fi may, 3 when \else
; may, 4 when \or may.  \fi, \else and \or have those numbers 2, 3 and 4.
(module tex/expand)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import tex/state
  c-relax c-left-brace c-right-brace c-mac-param c-spacer c-letter c-active-char c-min-internal
  c-max-internal c-max-command c-undefined-cs c-end-cs-name c-expand-after c-no-expand c-if-test
  c-fi-or-else c-cs-name c-convert c-the c-call t-conds t-frozen-relax tok=? tok<? spec-width
  spec-stretch spec-shrink spec-stretch-order spec-shrink-order c-input t-open-input t-force-eof
  t-naming t-boxes t-font-ids c-top-bot-mark t-marks t-null-cs t-fonts t-cmd t-chr t-cs t-tok
  t-align t-nest t-par tx tx! cell-cmd cell-value cell-name cell-code tex-error tex-missing
  define! cs-cell i-escape-char int-par cat-code)
(import tex/mouth get-next back-list! back-token! macro-input! noexpand-input! input-file!)
(import tex/scan get-x-token scan-int scan-internal scan-normal-dimen scan-left-brace scan-file-name
        scan-eight-bit-int scan-font-ident)
(import tex/tfm tfm-name tfm-size tfm-design-size)
(import tex/arith scaled-string)
(import x/core/doors int+ int- int/ int% int< int= char->int str-byte-ref str-byte-len str-byte-sub obj-same?)

(def %left-brace-limit 512)
(def %right-brace-limit 768)
(def %tk-out 1280)
(def %tk-space 2592)
(def %tk-other 3072)
(def %tk-param 3328)
(def %tk-end 3584)

; Whether TOK stands for a parameter in a parameter text, and whether it
; stands for one or ends the text.
(def %param? (fn (_ tok) (if (tok<? tok %tk-param) #f (tok<? tok %tk-end))))
(def %mark? (fn (_ tok) (if (tok<? tok %tk-param) #f (tok<? tok (int+ %tk-end 1)))))

; --- text made of tokens -----------------------------------------------------

(def %put-str! (fn (_ w s) (Bytes put w (list s 0 (str-byte-len s)))))
(def %put-escape!
  (fn (_ t w)
    (def c (int-par t i-escape-char))
    (unless (if (int< c 0) #t (int< 255 c)) (Bytes put-u8 w c))))

; What W has been given, a string.
(def %w-string
  (fn (_ w)
    ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written w))))

; The control sequence CELL as TeX prints it, onto W: the escape character
; and its name, or the character an active one is (tex.web 263).
(def cs-write!
  (fn (_ t w cell)
    (match ((null? (cell-name cell)) (Bytes put-u8 w (cell-code cell)))
           ((obj-same? cell (tx t t-null-cs))
             (do (%put-escape! t w) (%put-str! w "csname") (%put-escape! t w) (%put-str! w "endcsname")))
           ; A name of one character is written from the character: the
           ; null character is no string.
           (#t (do (%put-escape! t w)
                   (if (int< (cell-code cell) 0) (%put-str! w (cell-name cell)) (Bytes put-u8 w (cell-code cell))))))))

(def cs-string (fn (_ t cell) ((fn (_ w) (cs-write! t w cell) (%w-string w)) (Bytes writer))))

; The characters W has been given as tokens: a space is the space token
; and any other an other character (tex.web 464).
(def %str-toks
  (fn (_ w)
    (def r (Bytes written w))
    ((fn (self i l)
       (match ((int< i 0) l)
              (#t (self (int- i 1) ((fn (_ c) (pair (if (int= c 32) %tk-space (int+ %tk-other c)) l)) (Bytes ref r i))))))
     (int- (Bytes size w) 1) ())))

; N in small roman numerals, onto W (tex.web 69).
(def %put-roman!
  (fn (_ w n)
    (def s "m2d5c2l5x2v5i")
    (def at (fn (_ k) (char->int (str-byte-ref s k))))
    ((fn (self j v n)
       (match
         ((not (int< n v)) (do (Bytes put-u8 w (at j)) (self j v (int- n v))))
         ((int< 0 n)
           ((fn (_ k u)
              (match ((not (int< (int+ n u) v)) (do (Bytes put-u8 w (at k)) (self j v (int+ n u))))
                     (#t (self (int+ j 2) (int/ v (int- (at (int+ j 1)) 48)) n))))
            (if (int= (at (int+ j 1)) 50) (int+ j 4) (int+ j 2))
            (if (int= (at (int+ j 1)) 50) (int/ (int/ v 2) (int- (at (int+ j 3)) 48)) (int/ v (int- (at (int+ j 1)) 48)))))
         (#t ())))
     0 1000 n)))

; --- macros ------------------------------------------------------------------

; A macro's use that its parameter text does not allow ends the run.
(def %runaway!
  (fn (_ t cell tok long?)
    (when (if long? #f (tok=? tok (tx t t-par)))
      (tex-error t (Str8 append "Paragraph ended before " (cs-string t cell) " was complete")))))

; The rest of a group whose left brace is on ACC is put there too, to the
; right brace that closes it (tex.web 399).
(def %arg-group
  (fn (self t cell long? acc depth)
    (get-next t)
    (def tok (tx t t-tok))
    (%runaway! t cell tok long?)
    (match ((not (tok<? tok %right-brace-limit)) (self t cell long? (pair tok acc) depth))
           ((tok<? tok %left-brace-limit) (self t cell long? (pair tok acc) (int+ depth 1)))
           ((int= depth 1) (pair tok acc))
           (#t (self t cell long? (pair tok acc) (int- depth 1))))))

; Tokens that matched the start of a delimiter and then did not are part
; of the argument after all; but its end may be the start of another
; match.  S is the delimiter's first token's place and R where the match
; stopped, at token TOK.  The answer is (AGAIN R M ACC): AGAIN when the
; match goes on, from the place R (tex.web 397).
(def %rematch
  (fn (_ s r tok m acc)
    ((fn (outer at m acc)
       (def hit
         ((fn (inner u v)
            (match ((obj-same? u r) (if (tok=? tok (first v)) (rest v) ()))
                   ((not (tok=? (first u) (first v))) ())
                   (#t (inner (rest u) (rest v)))))
          (rest at) s))
       (match ((not (null? hit)) (list #t hit (int+ m 1) (pair (first at) acc)))
              ((obj-same? (rest at) r) (list #f s (int+ m 1) (pair (first at) acc)))
              (#t (outer (rest at) (int+ m 1) (pair (first at) acc)))))
     s m acc)))

; One argument is read, or a stretch of the parameter text that stands
; before the first parameter is matched (tex.web 392-399).  R is the place
; in the parameter text; S is nil for such a stretch, else the place after
; the parameter's token, where its delimiter begins; M counts what is on
; ACC, the argument's tokens most recent first, a group counting as one.
; The answer is (R . ACC) at the next parameter or the text's end, with
; the braces taken off an argument that is one group.
(def %argument
  (fn (self t cell long? r s m acc)
    (get-next t)
    (def tok (tx t t-tok))
    (def found
      (fn (_ r m acc)
        (pair r
          (match ((null? s) ())
                 ((if (int= m 1) (if (null? acc) #f (tok<? (first acc) %right-brace-limit)) #f)
                   (rest (List reverse (rest acc))))
                 (#t (List reverse acc))))))
    ; TOK is not the next of the delimiter at R.
    (def other
      (fn (_ r m acc)
        (%runaway! t cell tok long?)
        (match
          ((tok<? tok %left-brace-limit)
            ((fn (_ acc) (if (%mark? (first r)) (found r (int+ m 1) acc) (self t cell long? r s (int+ m 1) acc)))
             (%arg-group t cell long? (pair tok acc) 1)))
          ((tok<? tok %right-brace-limit)
            (tex-error t (Str8 append "Argument of " (cs-string t cell) " has an extra }")))
          ((if (tok=? tok %tk-space) (%mark? (first r)) #f) (self t cell long? r s m acc))
          ((%mark? (first r)) (found r (int+ m 1) (pair tok acc)))
          (#t (self t cell long? r s (int+ m 1) (pair tok acc))))))
    (match
      ((tok=? tok (first r))
        (match ((%mark? (first (rest r)))
                 (do (when (tok<? tok %left-brace-limit) (tx! t t-align (int- (tx t t-align) 1)))
                     (found (rest r) m acc)))
               (#t (self t cell long? (rest r) s m acc))))
      ((null? s) (tex-error t (Str8 append "Use of " (cs-string t cell) " doesn't match its definition")))
      ((obj-same? s r) (other r m acc))
      (#t
        ((fn (_ got)
           (match ((first got) (self t cell long? (first (rest got)) s (first (rest (rest got))) (first (rest (rest (rest got))))))
                  (#t (other (first (rest got)) (first (rest (rest got))) (first (rest (rest (rest got))))))))
         (%rematch s r tok m acc))))))

; The macro the token last read names is called: its arguments are read
; as its parameter text asks, and its body is read next (tex.web 389).
(def %macro-call
  (fn (_ t)
    (def cell (tx t t-cs))
    (def long? (int= 1 (int% (int- (tx t t-cmd) c-call) 2)))
    ((fn (self r args)
       (match
         ((tok=? (first r) %tk-end)
           (macro-input! t (rest r) (if (null? args) () (Vector from-list (List reverse args)))))
         (#t
           ((fn (_ s)
              ((fn (_ got) (self (first got) (if (null? s) args (pair (rest got) args))))
               (%argument t cell long? (if (null? s) r s) s 0 ())))
            (if (%param? (first r)) (rest r) ())))))
     (tx t t-chr) ())))

; --- token lists read from the input -----------------------------------------

; The parameter text of a definition, up to the left brace of its body:
; (ACC COUNT BRACE), the text's tokens most recent first, how many
; parameters it has, and the left brace when the text ends with #{, which
; the body is to end with too (tex.web 474-476).
(def %parameter-text
  (fn (self t acc count)
    (get-next t)
    (def tok (tx t t-tok))
    (match
      ((tok<? tok %right-brace-limit)
        (do (when (int= (tx t t-cmd) c-right-brace) (tex-error t "Missing { inserted"))
            (list (pair %tk-end acc) count ())))
      ((int= (tx t t-cmd) c-mac-param)
        ((fn (_ mark)
           (get-next t)
           ((fn (_ next)
              (match ((int= (tx t t-cmd) c-left-brace) (list (pair %tk-end (pair next acc)) count next))
                     ((int= count 9) (tex-error t "You already have nine parameters"))
                     ((not (tok=? next (int+ %tk-other (int+ 49 count))))
                       (tex-error t "Parameters must be numbered consecutively"))
                     (#t (self t (pair mark acc) (int+ count 1)))))
            (tx t t-tok)))
         (int+ %tk-param (tx t t-chr))))
      (#t (self t (pair tok acc) count)))))

; The next token of a list that is expanded as it is read, as \edef's
; is: what expands is expanded, but what \the makes is put on ACC as it
; stands.  The answer is ACC (tex.web 478).
(def %next-expanded
  (fn (self t acc)
    (get-next t)
    (match ((not (int< c-max-command (tx t t-cmd))) acc)
           ((int= (tx t t-cmd) c-the) (self t (List append (List reverse (the-toks t)) acc)))
           (#t (do (tex-expand t) (self t acc))))))

; A token list in braces, read from the input (tex.web 473).  With MACRO?
; it is a definition: a parameter text comes first, and in the body # and
; a digit is a parameter.  With EXPAND? it is expanded as it is read.
(def scan-toks
  (fn (_ t macro? expand? name)
    (def head (if macro? (%parameter-text t () 0) (do (scan-left-brace t) (list () 0 ()))))
    (def count (first (rest head)))
    (def body
      ((fn (self acc depth)
         ((fn (_ acc)
            (def tok (tx t t-tok))
            (match
              ((tok<? tok %right-brace-limit)
                (match ((int< (tx t t-cmd) c-right-brace) (self (pair tok acc) (int+ depth 1)))
                       ((int= depth 1) acc)
                       (#t (self (pair tok acc) (int- depth 1)))))
              ((if macro? (int= (tx t t-cmd) c-mac-param) #f)
                (do (if expand? (get-x-token t) (get-next t))
                    ((fn (_ next)
                       (self
                         (pair
                           (match ((int= (tx t t-cmd) c-mac-param) next)
                                  ((if (tok<? next (int+ %tk-other 49)) #t (not (tok<? next (int+ %tk-other (int+ 49 count)))))
                                    (tex-error t (Str8 append "Illegal parameter number in definition of " name)))
                                  (#t (int+ %tk-out (int- (tx t t-chr) 48))))
                           acc)
                         depth))
                     (tx t t-tok))))
              (#t (self (pair tok acc) depth))))
          (if expand? (%next-expanded t acc) (do (get-next t) acc))))
       (first head) 1))
    (def brace (first (rest (rest head))))
    (List reverse (if (null? brace) body (pair brace body)))))

; The token list TOKS as TeX shows it, a string: a control sequence with
; its escape and a space after it, unless its name is one character that
; is not a letter; a character as itself, and one that marks a macro's
; parameter twice (tex.web 262, 292-294).
(def tokens-string
  (fn (_ t toks)
    (def w (Bytes writer))
    ((fn (self l)
       (unless (null? l)
         (do ((fn (_ tok)
                (match ((number? tok)
                         ((fn (_ c) (Bytes put-u8 w c) (when (int= (int/ tok 256) 6) (Bytes put-u8 w c)))
                          (int% tok 256)))
                       ((null? (cell-name tok)) (Bytes put-u8 w (cell-code tok)))
                       (#t (do (cs-write! t w tok)
                               (when (if (int< (cell-code tok) 0) #t (int= (cat-code t (cell-code tok)) c-letter))
                                 (Bytes put-u8 w 32))))))
              (first l))
             (self (rest l)))))
     toks)
    (if (int= (Bytes size w) 0) "" (%w-string w))))

; Glue G as TeX prints it, in UNIT: pt, or mu for math glue (tex.web
; 177-178).
(def %spec-string
  (fn (_ g unit)
    (def part
      (fn (_ word amount order)
        (match ((int= amount 0) "")
               (#t (Str8 append word (scaled-string amount)
                                (match ((int= order 0) unit) ((int= order 1) "fil") ((int= order 2) "fill") (#t "filll")))))))
    (Str8 append (scaled-string (spec-width g)) unit
                 (part " plus " (spec-stretch g) (spec-stretch-order g))
                 (part " minus " (spec-shrink g) (spec-shrink-order g)))))

; The tokens \the makes of what follows it: the characters of an internal
; quantity's value, a font's identifier, or a token list itself (tex.web
; 465).
(def the-toks
  (fn (_ t)
    (get-x-token t)
    (when (if (int< (tx t t-cmd) c-min-internal) #t (int< c-max-internal (tx t t-cmd)))
      (tex-missing t "TeX's words for what cannot follow \\the"))
    ((fn (_ got)
       (match
         ((int= (first got) 5) (rest got))
         ((int= (first got) 4) (list ((tx t t-font-ids) get (rest got))))
         (#t
           ((fn (_ w)
              (%put-str! w
                (match ((int= (first got) 0) (Str8 str (rest got)))
                       ((int= (first got) 1) (Str8 append (scaled-string (rest got)) "pt"))
                       (#t (%spec-string (rest got) (if (int= (first got) 3) "mu" "pt")))))
              (%str-toks w))
            (Bytes writer)))))
     (scan-internal t))))

; \number, \romannumeral and \string: the characters of what follows are
; read next (tex.web 470).
(def %conv-toks
  (fn (_ t)
    (def c (tx t t-chr))
    (def w (Bytes writer))
    (match ((int= c 0) (%put-str! w (Str8 str (scan-int t))))
           ((int= c 1) (%put-roman! w (scan-int t)))
           ((int= c 2)
             (do (get-next t)
                 (if (null? (tx t t-cs)) (Bytes put-u8 w (tx t t-chr)) (cs-write! t w (tx t t-cs)))))
           ; A font's name, and its size when that is not the size it was
           ; designed at (tex.web 472).
           ((int= c 4)
             ((fn (_ f)
                (match ((int= f 0) (%put-str! w "nullfont"))
                       (#t ((fn (_ font)
                              (%put-str! w (tfm-name font))
                              (unless (int= (tfm-size font) (tfm-design-size font))
                                (%put-str! w (Str8 append " at " (scaled-string (tfm-size font)) "pt"))))
                            ((tx t t-fonts) get f)))))
              (scan-font-ident t)))
           (#t (tex-missing t "\\meaning and \\jobname")))
    (back-list! t (%str-toks w))))

; \csname: the characters up to \endcsname name a control sequence, which
; is read next, and means \relax when it meant nothing (tex.web 372).
(def %cs-name
  (fn (_ t)
    (def w (Bytes writer))
    ((fn (self) (get-x-token t) (when (null? (tx t t-cs)) (do (Bytes put-u8 w (tx t t-chr)) (self)))))
    (unless (int= (tx t t-cmd) c-end-cs-name) (tex-error t "Missing \\endcsname inserted"))
    (def cell (if (int= (Bytes size w) 0) (tx t t-null-cs) (cs-cell t (%w-string w))))
    (when (int= (cell-cmd cell) c-undefined-cs) (define! t cell c-relax 256))
    (back-token! t cell)))

; --- conditionals ------------------------------------------------------------

(def %if-limit (fn (_ t) (if (null? (tx t t-conds)) 0 (vref 0 (first (tx t t-conds))))))
(def %pop-cond! (fn (_ t) (tx! t t-conds (rest (tx t t-conds)))))

; Tokens are passed over to the \fi, \else or \or that belongs to the
; conditional being skipped; whole conditionals inside it are passed over
; too (tex.web 494).
(def %pass-text!
  (fn (self t depth)
    (get-next t)
    (match ((int= (tx t t-cmd) c-fi-or-else)
             (match ((int= depth 0) ())
                    ((int= (tx t t-chr) 2) (self t (int- depth 1)))
                    (#t (self t depth))))
           ((int= (tx t t-cmd) c-if-test) (self t (int+ depth 1)))
           (#t (self t depth)))))

; The next token for \if and \ifcat, (COMMAND . CHARACTER): a control
; sequence counts as \relax and no character, but an active character
; that \noexpand kept from expanding counts as itself (tex.web 506).
(def %char-or-active
  (fn (_ t)
    (get-x-token t)
    (def cmd (tx t t-cmd))
    (def cell (tx t t-cs))
    (match ((if (int= cmd c-relax) (int= (tx t t-chr) 257) #f)
             (if (null? (cell-name cell)) (pair c-active-char (cell-code cell)) (pair c-relax 256)))
           ((int< c-active-char cmd) (pair c-relax 256))
           ((int< 255 (tx t t-chr)) (pair c-relax 256))
           (#t (pair cmd (tx t t-chr))))))

; Whether two meanings' values are the same: numbers, or the same symbol,
; cell or nothing.
(def %same-value?
  (fn (_ a b)
    (match ((number? a) (if (number? b) (int= a b) #f))
           ((number? b) #f)
           ((null? a) (null? b))
           ((null? b) #f)
           ((symbol? a) (if (symbol? b) (eq? a b) #f))
           ((symbol? b) #f)
           (#t (obj-same? a b)))))

; Whether two macros' token lists are the same, token for token.
(def %same-list?
  (fn (self a b)
    (match ((null? a) (null? b))
           ((null? b) #f)
           ((tok=? (first a) (first b)) (self (rest a) (rest b)))
           (#t #f))))

; \ifx: whether the next two tokens, unexpanded, mean the same (tex.web
; 507).
(def %ifx
  (fn (_ t)
    (get-next t)
    (def cmd (tx t t-cmd))
    (def chr (tx t t-chr))
    (get-next t)
    (match ((not (int= (tx t t-cmd) cmd)) #f)
           ((int< cmd c-call) (%same-value? (tx t t-chr) chr))
           (#t (%same-list? (tx t t-chr) chr)))))

; --- \input ------------------------------------------------------------------

; Whether NAME has an ending: a full stop after its last solidus.
(def %ending?
  (fn (_ name)
    ((fn (self i found?)
       (match ((not (int< i (str-byte-len name))) found?)
              (#t ((fn (_ c) (self (int+ i 1) (match ((int= c 47) #f) ((int= c 46) #t) (#t found?))))
                   (char->int (str-byte-ref name i))))))
     0 #f)))

; \input: the file whose name follows is read next.  A name with no
; ending is given .tex (tex.web 537), and when there is no such file the
; name as it stands is tried, as web2c does.
(def %start-input
  (fn (_ t)
    (def name (scan-file-name t))
    (def full (if (%ending? name) name (Str8 append name ".tex")))
    ((fn (_ opened)
       (when (null? opened) (tex-error t (Str8 append "I can't find file `" full "'")))
       (input-file! t (first opened) (rest opened)))
     ((fn (_ first-try) (if (if (null? first-try) (not (%ending? name)) #f) ((tx t t-open-input) name) first-try))
      ((tx t t-open-input) full)))))

; \ifnum and \ifdim: two quantities that SCAN reads, with <, = or >
; between them (tex.web 503).
(def %ifnum
  (fn (_ t scan name)
    (def n (scan t))
    ((fn (self) (get-x-token t) (when (int= (tx t t-cmd) c-spacer) (self))))
    (def tok (tx t t-tok))
    (when (if (tok<? tok (int+ %tk-other 60)) #t (not (tok<? tok (int+ %tk-other 63))))
      (tex-error t (Str8 append "Missing = inserted for " name)))
    (def m (scan t))
    (match ((int= tok (int+ %tk-other 60)) (int< n m))
           ((int= tok (int+ %tk-other 61)) (int= n m))
           (#t (int< m n)))))

; Whether the test of kind KIND holds (tex.web 501).
(def %if-test
  (fn (_ t kind)
    (def mode (vref 0 (first (tx t t-nest))))
    (def in? (fn (_ m) (if (int= mode m) #t (int= mode (int- 0 m)))))
    (match
      ((int< kind 2)
        ((fn (_ a)
           ((fn (_ b) (if (int= kind 0) (int= (rest a) (rest b)) (int= (first a) (first b))))
            (%char-or-active t)))
         (%char-or-active t)))
      ((int= kind 2) (%ifnum t scan-int "\\ifnum"))
      ((int= kind 3) (%ifnum t scan-normal-dimen "\\ifdim"))
      ((int= kind 4) (not (int= 0 (int% (scan-int t) 2))))
      ((int= kind 5) (in? 1))
      ((int= kind 6) (in? 102))
      ((int= kind 7) (in? 203))
      ((int= kind 8) (int< mode 0))
      ((int= kind 12) (%ifx t))
      ((int= kind 14) #t)
      ((int= kind 15) #f)
      ; \ifvoid, \ifhbox and \ifvbox: a box register's state (tex.web 505).
      ((if (int< 8 kind) (int< kind 12) #f)
        ((fn (_ box)
           (match ((int= kind 9) (null? box))
                  ((null? box) #f)
                  (#t (int= (vref 0 box) (if (int= kind 10) 0 1)))))
         (cell-value (vref (scan-eight-bit-int t) (tx t t-boxes)))))
      (#t (tex-missing t "\\ifeof")))))

; A conditional begins: its test is made, and what the test rules out is
; passed over (tex.web 498, 500, 509).
(def %conditional
  (fn (_ t)
    (def kind (tx t t-chr))
    (def me (Vector of 1 kind))
    (tx! t t-conds (pair me (tx t t-conds)))
    (def mine? (fn (_) (obj-same? (first (tx t t-conds)) me)))
    ; The part passed over ended at \fi, or at an \else or \or whose part
    ; is now read.
    (def ending! (fn (_) (if (int= (tx t t-chr) 2) (%pop-cond! t) (vset! 0 2 me))))
    (match
      ((int= kind 16)
        ((fn (self n)
           (match ((int= n 0) (vset! 0 4 me))
                  (#t (do (%pass-text! t 0)
                          (match ((mine?) (if (int= (tx t t-chr) 4) (self (int- n 1)) (ending!)))
                                 (#t (do (when (int= (tx t t-chr) 2) (%pop-cond! t)) (self n))))))))
         (scan-int t)))
      ((%if-test t kind) (vset! 0 3 me))
      (#t
        ((fn (self)
           (%pass-text! t 0)
           (match ((mine?) (if (int= (tx t t-chr) 4) (tex-error t "Extra \\or") (ending!)))
                  (#t (do (when (int= (tx t t-chr) 2) (%pop-cond! t)) (self))))))))))

; \fi, \else or \or met where it is read, not passed over: it ends the
; part of its conditional being read, and the rest is passed over to \fi
; (tex.web 510).  One met while its conditional's test is still being read
; ends the test: \relax is read before it.
(def %fi-or-else
  (fn (_ t)
    (def c (tx t t-chr))
    (match
      ((not (int< (%if-limit t) c))
        (do ((fn (self) (unless (int= (tx t t-chr) 2) (do (%pass-text! t 0) (self)))))
            (%pop-cond! t)))
      ((int= (%if-limit t) 1)
        (do (back-token! t (tx t t-cs)) (back-token! t (tx t t-frozen-relax))))
      (#t (tex-error t (Str8 append "Extra " (match ((int= c 2) "\\fi") ((int= c 3) "\\else") (#t "\\or"))))))))

; --- expansion ---------------------------------------------------------------

; The token last read, which is not a command, is expanded (tex.web 366).
(def tex-expand
  (fn (self t)
    (def cmd (tx t t-cmd))
    (match
      ((not (int< cmd c-call)) (%macro-call t))
      ((int= cmd c-expand-after)
        (do (get-next t)
            ((fn (_ tok)
               (get-next t)
               (if (int< c-max-command (tx t t-cmd)) (self t) (back-token! t (tx t t-tok)))
               (back-token! t tok))
             (tx t t-tok))))
      ((int= cmd c-no-expand)
        (do (get-next t)
            (if (null? (tx t t-cs)) (back-token! t (tx t t-tok)) (noexpand-input! t (tx t t-cs)))))
      ((int= cmd c-cs-name) (%cs-name t))
      ((int= cmd c-convert) (%conv-toks t))
      ((int= cmd c-the) (back-list! t (the-toks t)))
      ((int= cmd c-if-test) (%conditional t))
      ((int= cmd c-fi-or-else) (%fi-or-else t))
      ((int= cmd c-undefined-cs) (tex-error t "Undefined control sequence"))
      ((int= cmd c-input)
        (match ((int= (tx t t-chr) 1) (tx! t t-force-eof #t))
               ; Inside a file's name \input ends the name and waits its
               ; turn (tex.web 379).
               ((tx t t-naming)
                 (do (back-token! t (tx t t-tok)) (back-token! t (tx t t-frozen-relax))))
               (#t (%start-input t))))
      ; A mark is its tokens, and nothing when there is none (tex.web 386).
      ((int= cmd c-top-bot-mark)
        ((fn (_ mark) (unless (null? mark) (back-list! t mark))) (vref (tx t t-chr) (tx t t-marks))))
      (#t (tex-missing t "every expandable command")))))

(provide tex/expand tex-expand scan-toks cs-write! cs-string tokens-string)
