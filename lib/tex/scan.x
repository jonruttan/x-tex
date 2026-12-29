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
  c-assign-int c-def-code c-max-internal c-max-command c-register t-counts t-expand tick!
  cs-token? t-cmd t-chr t-cs t-tok t-align tx tx! cell-value cell-code tex-error tex-missing
  cat-code sf-code)
(import tex/mouth get-next back-input! back-list!)
(import x/codec/bytes)
(import x/core/doors int+ int- int* int< int= char->int str-byte-ref)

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

; The value of the internal quantity the token last read names, a whole
; number (tex.web 413).
(def scan-internal-int
  (fn (_ t)
    (def cmd (tx t t-cmd))
    (match ((int= cmd c-assign-int) (cell-value (tx t t-chr)))
           ((int= cmd c-char-given) (tx t t-chr))
           ((int= cmd c-register) (cell-value (vref (scan-eight-bit-int t) (tx t t-counts))))
           ((int= cmd c-def-code)
             (match ((eq? (tx t t-chr) (lit cat)) (cat-code t (scan-char-num t)))
                    ((eq? (tx t t-chr) (lit sf)) (sf-code t (scan-char-num t)))
                    (#t (tex-missing t "every code table as a number"))))
           (#t (tex-missing t "every internal quantity as a number")))))

; A whole number: signs, then a character constant after `, an internal
; quantity, or digits, octal after ' and hexadecimal after " (tex.web
; 440-445).  A constant past 2147483647 is TeX's error.
(def scan-int
  (fn (_ t)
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
          (scan-internal-int t))
        (#t
          ((fn (_ radix)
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

; A character's number, 0 to 255 (tex.web 434).
(def scan-char-num
  (fn (_ t)
    (def n (scan-int t))
    (when (if (int< n 0) #t (int< 255 n)) (tex-error t "Bad character code"))
    n))

; A register's number, 0 to 255 (tex.web 433).
(def scan-eight-bit-int
  (fn (_ t)
    (def n (scan-int t))
    (when (if (int< n 0) #t (int< 255 n)) (tex-error t "Bad register code"))
    n))

; A file's name: the characters up to a space, or to a token that is not
; a character (tex.web 526).
(def scan-file-name
  (fn (_ t)
    (get-non-blank t)
    (def w (Bytes writer))
    (def name (fn (_) (Bytes put-u8 w 0) (first (Bytes written w))))
    ((fn (self)
       (match
         ((if (int< c-other-char (tx t t-cmd)) #t (not (null? (tx t t-cs)))) (do (back-input! t) (name)))
         ((int= (tx t t-chr) 32) (name))
         (#t (do (Bytes put-u8 w (tx t t-chr)) (get-x-token t) (self))))))))

(provide tex/scan get-x-token get-non-blank get-non-blank-non-relax scan-optional-equals
         scan-left-brace scan-keyword scan-internal-int scan-int scan-char-num scan-eight-bit-int
         scan-file-name)
