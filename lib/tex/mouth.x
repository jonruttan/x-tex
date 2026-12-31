; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/mouth.x -- lines of a file made into tokens
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; TeX reads a file a line at a time and makes each character a token by
; its category code as that code stands when the character is reached
; (tex.web part 24): a \catcode in the middle of a line changes how the
; rest of the line is read.  So the reader is a walk a token at a time
; over the line's bytes against the run's table, not a lexer built once
; from fixed rules.
;
; A token is a whole number, 256 times a command plus a character, or the
; cell of a control sequence.  The input stack's levels are vectors: a
; file's is (0 SOURCE LINE LOC LIMIT STATE NUMBER), LINE the buffer the
; current line is in, LOC the next byte to read and LIMIT the last; a
; token list's is (1 TOKENS ARGS), read before whatever is under it, ARGS
; a macro's arguments when the list is a macro's body, and 0 when it is the
; part of a column's template that stands before an entry; and (2 CELL) is a
; control sequence \noexpand has marked.
(module tex/mouth)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import x/sys/file)
(import tex/state
  c-relax c-left-brace c-right-brace c-car-ret c-sup-mark c-ignore c-spacer c-letter
  c-active-char c-comment c-invalid-char c-max-command c-out-param cs-token? t-force-eof c-omit
  t-aligns t-endv t-null-cs t-input t-cmd t-chr t-cs t-tok t-align t-par tx tx! cell-cmd
  cell-value tex-error cs-cell active-cell i-end-line-char int-par cat-code)
(import x/core/doors int+ int- int* int/ int% int< int= char->int str-byte-ref str-byte-sub str-byte-len str-make str->ptr ptr-set!)

; --- lines -------------------------------------------------------------------

; The lines of the open file FD, one a call: a function that answers the
; next as (BUFFER . LENGTH), and nil when there are no more.  A line is
; what a line feed ends, less the spaces and carriage returns at its end
; (web2c's input_line), and the buffer has room for one byte after it,
; where the reader puts \endlinechar.  The file is read a block at a time.
(def line-source
  (fn (_ fd)
    (def room 4096)
    (def block (str-make room))
    ; (AT . END): what of the block is not yet given out.  END is -1 once
    ; the file has ended.
    (def have (pair 0 0))
    (def fill! (fn (_) (def n (File read fd block room)) (%set-first! have 0) (%set-rest! have (if (int< 0 n) n -1))))
    (def finish
      (fn (_ w)
        (def n ((fn (self n) (match ((int= n 0) 0)
                                    ((int= (Bytes ref (Bytes written w) (int- n 1)) 32) (self (int- n 1)))
                                    ((int= (Bytes ref (Bytes written w) (int- n 1)) 13) (self (int- n 1)))
                                    (#t n)))
                 (Bytes size w)))
        (Bytes put-u8 w 0)
        (pair (first (Bytes written w)) n)))
    (fn (_)
      (def w (Bytes writer))
      ((fn (self any?)
         (when (int= (first have) (rest have)) (unless (int< (rest have) 0) (fill!)))
         (match
           ((int< (rest have) 0) (if any? (finish w) ()))
           (#t
             ((fn (_ from end)
                (def stop ((fn (scan i) (match ((int= i end) i) ((int= (char->int (str-byte-ref block i)) 10) i) (#t (scan (int+ i 1))))) from))
                (Bytes put w (list block from (int- stop from)))
                (match ((int= stop end) (do (%set-first! have end) (self #t)))
                       (#t (do (%set-first! have (int+ stop 1)) (finish w)))))
              (first have) (rest have)))))
       #f))))

; The lines of the string TEXT, as line-source gives a file's.
(def string-source
  (fn (_ text)
    (def end (str-byte-len text))
    ; (AT): where the next line starts.
    (def at (pair 0 ()))
    (fn (_)
      (def from (first at))
      (def stop
        ((fn (scan i) (match ((not (int< i end)) end) ((int= (%byte text i) 10) i) (#t (scan (int+ i 1))))) from))
      (def n
        ((fn (self n)
           (match ((int= n 0) 0)
                  ((int= (%byte text (int+ from (int- n 1))) 32) (self (int- n 1)))
                  ((int= (%byte text (int+ from (int- n 1))) 13) (self (int- n 1)))
                  (#t n)))
         (int- stop from)))
      (match ((not (int< from end)) ())
             (#t
               ((fn (_ w)
                  (%set-first! at (int+ stop 1))
                  (when (int< 0 n) (Bytes put w (list text from n)))
                  (Bytes put-u8 w 0)
                  (pair (first (Bytes written w)) n))
                (Bytes writer)))))))

; --- the input stack ---------------------------------------------------------
(def %kind 0)
(def %source 1) (def %line 2) (def %loc 3) (def %limit 4) (def %state 5) (def %number 6) (def %close 7)
(def %tokens 1) (def %args 2)

; The reader's states: in the middle of a line, skipping blanks, and at
; the start of a line.
(def %mid-line 1) (def %skip-blanks 2) (def %new-line 3)

; The line GOT, (BUFFER . LENGTH), is the one the file of LV reads, with
; \endlinechar after it when that is a character (tex.web 360).
(def %set-line!
  (fn (_ t lv got)
    ((fn (_ end)
       (vset! %line (first got) lv)
       (vset! %state %new-line lv)
       (vset! %loc 0 lv)
       (match ((if (int< end 0) #t (int< 255 end)) (vset! %limit (int- (rest got) 1) lv))
              (#t (do (%byte! (first got) (rest got) end) (vset! %limit (rest got) lv)))))
     (int-par t i-end-line-char))))

; The lines SOURCE gives are read next, and CLOSE is called when they
; have been.  The first is read now, and a file with none has one empty
; line (tex.web 538).
(def input-file!
  (fn (_ t source close)
    ((fn (_ lv)
       (tx! t t-input (pair lv (tx t t-input)))
       ((fn (_ got) (%set-line! t lv (if (null? got) (pair (str-make 1) 0) got))) (source)))
     (Vector of 0 source () 1 0 %new-line 1 close))))

; The file being read ends: its level is dropped and it is closed.
(def %end-file!
  (fn (_ t lv)
    (tx! t t-input (rest (tx t t-input)))
    ((vref %close lv))))

; Every file still being read is closed, as when a run stops.
(def input-close!
  (fn (_ t)
    ((fn (self l)
       (unless (null? l)
         (do (when (int= (vref %kind (first l)) 0) ((vref %close (first l))))
             (self (rest l)))))
     (tx t t-input))
    (tx! t t-input ())))

; A token list has been read to its end.  After the part of a template
; that stands before an entry the entry itself is read, and an alignment
; tab or a \cr outside its braces ends it (tex.web 324).
(def %end-list!
  (fn (_ t lv)
    (when (number? (vref %args lv))
      (if (int< 500000 (tx t t-align)) (tx! t t-align 0)
          (tex-error t "(interwoven alignment preambles are not allowed)")))))

; A token list that has been read to its end is dropped before another
; goes on the stack, so a macro whose last act is to call itself does not
; deepen it (tex.web 325, 390).
(def %push!
  (fn (_ t level)
    (tx! t t-input
      (pair level
        ((fn (self l)
           (match ((null? l) l)
                  ((if (int= (vref %kind (first l)) 1) (null? (vref %tokens (first l))) #f)
                    (do (%end-list! t (first l)) (self (rest l))))
                  (#t l)))
         (tx t t-input))))))

; The list TOKENS is read next.
(def back-list! (fn (_ t tokens) (%push! t (Vector of 1 tokens ()))))

; The body of a macro is read next, TOKENS, with the vector ARGS of its
; arguments, each a token list.
(def macro-input! (fn (_ t tokens args) (%push! t (Vector of 1 tokens args))))

; The part of a column's template that stands before an entry is read
; next, TOKENS.
(def template-input! (fn (_ t tokens) (%push! t (Vector of 1 tokens 0))))

; The control sequence CELL is read next, and as \relax when it would
; expand: what \noexpand leaves (tex.web 358, 369).
(def noexpand-input! (fn (_ t cell) (%push! t (Vector of 2 cell))))

; The number of the line being read, 0 when no file is.
(def line-number
  (fn (_ t)
    ((fn (self l) (match ((null? l) 0) ((int= (vref %kind (first l)) 0) (vref %number (first l))) (#t (self (rest l)))))
     (tx t t-input))))

; --- tokens ------------------------------------------------------------------

; The token last read is a character token of COMMAND and CHARACTER.
(def %char!
  (fn (_ t cmd chr)
    (tx! t t-cmd cmd)
    (tx! t t-chr chr)
    (tx! t t-cs ())
    (tx! t t-tok (int+ (int* 256 cmd) chr))))

; It is the control sequence CELL.
(def %cs!
  (fn (_ t cell)
    (tx! t t-cmd (cell-cmd cell))
    (tx! t t-chr (cell-value cell))
    (tx! t t-cs cell)
    (tx! t t-tok cell)))

; It is TOKEN, from a list: a brace is counted (tex.web 357).
(def %token!
  (fn (_ t tok)
    (match ((cs-token? tok) (%cs! t tok))
           (#t
             ((fn (_ cmd)
                (match ((int= cmd c-left-brace) (tx! t t-align (int+ (tx t t-align) 1)))
                       ((int= cmd c-right-brace) (tx! t t-align (int- (tx t t-align) 1)))
                       (#t ()))
                (%char! t cmd (int% tok 256)))
              (int/ tok 256))))))

(def %byte (fn (_ b i) (char->int (str-byte-ref b i))))
(def %byte! (fn (_ b i x) (ptr-set! (str->ptr b) i x 1)))
; Whether C is a digit of a ^^ pair, 0-9 or a-f, and its value.
(def %hex? (fn (_ c) (if (int< 47 c) (if (int< c 58) #t (if (int< 96 c) (int< c 103) #f)) #f)))
(def %hex (fn (_ c) (if (int< c 58) (int- c 48) (int- c 87))))

; The ^^ notation at K of the line of LV, after the character CH of
; category CAT at K - 1, is taken out of the buffer: the character it
; means stands at K - 1 and the rest of the line moves down.  #t when
; there was one (tex.web 355).
(def %reduce!
  (fn (_ lv k ch cat)
    (def b (vref %line lv))
    (def limit (vref %limit lv))
    (match
      ((not (int= cat c-sup-mark)) #f)
      ((not (int< k limit)) #f)
      ((not (int= (%byte b k) ch)) #f)
      ((int< 127 (%byte b (int+ k 1))) #f)
      (#t
        ((fn (_ c)
           (def d (if (if (%hex? c) (if (int< (int+ k 1) limit) (%hex? (%byte b (int+ k 2))) #f) #f) 3 2))
           (%byte! b (int- k 1)
             (match ((int= d 3) (int+ (int* 16 (%hex c)) (%hex (%byte b (int+ k 2)))))
                    ((int< c 64) (int+ c 64))
                    (#t (int- c 64))))
           (vset! %limit (int- limit d) lv)
           ((fn (self i) (unless (int< (int- limit d) i) (do (%byte! b i (%byte b (int+ i d))) (self (int+ i 1))))) k)
           #t)
         (%byte b (int+ k 1)))))))

; The control sequence that starts at the LOC of LV, after an escape
; character: its cell (tex.web 354-356).  Letters make a name as long as
; they last, and any other character is a name by itself; after letters or
; a space the blanks that follow are skipped.
(def %control-sequence
  (fn (self t lv)
    (def b (vref %line lv))
    (def loc (vref %loc lv))
    (match
      ((int< (vref %limit lv) loc) (tx t t-null-cs))
      (#t
        ((fn (_ ch)
           (def cat (cat-code t ch))
           (vset! %state (if (if (int= cat c-letter) #t (int= cat c-spacer)) %skip-blanks %mid-line) lv)
           (def one (fn (_) (vset! %loc (int+ loc 1) lv) (cs-cell t (str-byte-sub b loc 1))))
           (match
             ((if (int= cat c-letter) (not (int< (vref %limit lv) (int+ loc 1))) #f)
               ; K is one past the last character looked at, and CAT2 that
               ; character's category.
               ((fn (_ k)
                  (def cat2 (cat-code t (%byte b (int- k 1))))
                  (match ((%reduce! lv k (%byte b (int- k 1)) cat2) (self t lv))
                         (#t
                           ((fn (_ stop)
                              (match ((int< (int+ loc 1) stop)
                                       (do (vset! %loc stop lv) (cs-cell t (str-byte-sub b loc (int- stop loc)))))
                                     (#t (one))))
                            (if (int= cat2 c-letter) k (int- k 1))))))
                ((fn (scan k)
                   (match ((int< (vref %limit lv) k) k)
                          ((int= (cat-code t (%byte b k)) c-letter) (scan (int+ k 1)))
                          (#t (int+ k 1))))
                 (int+ loc 1))))
             ((%reduce! lv (int+ loc 1) ch cat) (self t lv))
             (#t (one))))
         (%byte b loc))))))

; The next line of the file of LV is the one read, or the file is ended
; when it has no more, or when \endinput has said so: by any file, for
; what it says holds for whichever file next wants a line (tex.web 360,
; 362).
(def %next-line!
  (fn (_ t lv)
    (def got (if (tx t t-force-eof) () ((vref %source lv))))
    (match
      ((null? got)
        (do (tx! t t-force-eof #f)
            (%end-file! t lv)
            (when (null? (tx t t-input)) (tex-error t "*** (job aborted, no legal \\end found)"))))
      (#t (do (vset! %number (int+ 1 (vref %number lv)) lv)
              (%set-line! t lv got))))))

; The next token, unexpanded: the run's command, character, cell and
; token are set to it (tex.web 341-357).
(def %next
  (fn (self t)
    (def lv (first (tx t t-input)))
    (match
      ((int= (vref %kind lv) 1)
        ((fn (_ tokens)
           (match ((null? tokens) (do (%end-list! t lv) (tx! t t-input (rest (tx t t-input))) (self t)))
                  (#t
                    ((fn (_ tok)
                       (vset! %tokens (rest tokens) lv)
                       (match
                         ; A parameter in a macro's body: its argument is
                         ; read in its place (tex.web 359).
                         ((if (cs-token? tok) #f (int= (int/ tok 256) c-out-param))
                           (do (%push! t (Vector of 1 (vref (int- (int% tok 256) 1) (vref %args lv)) ()))
                               (self t)))
                         (#t (%token! t tok))))
                     (first tokens)))))
         (vref %tokens lv)))
      ((int= (vref %kind lv) 2)
        (do (tx! t t-input (rest (tx t t-input)))
            (%cs! t (vref %tokens lv))
            (when (int< c-max-command (tx t t-cmd))
              (do (tx! t t-cmd c-relax) (tx! t t-chr 257)))))
      ((int< (vref %limit lv) (vref %loc lv)) (do (%next-line! t lv) (self t)))
      (#t
        ((fn (again c)
           (def cat (cat-code t c))
           (def state (vref %state lv))
           (def end-line! (fn (_) (vset! %loc (int+ 1 (vref %limit lv)) lv)))
           (match
             ((int= cat c-ignore) (self t))
             ((int= cat 0) (%cs! t (%control-sequence t lv)))
             ((int= cat c-active-char) (do (vset! %state %mid-line lv) (%cs! t (active-cell t c))))
             ((int= cat c-sup-mark)
               ((fn (_ b loc limit)
                  (match
                    ((if (int< loc limit) (if (int= (%byte b loc) c) (int< (%byte b (int+ loc 1)) 128) #f) #f)
                      ((fn (_ c1)
                         (match ((if (%hex? c1) (if (int< (int+ loc 1) limit) (%hex? (%byte b (int+ loc 2))) #f) #f)
                                  (do (vset! %loc (int+ loc 3) lv)
                                      (again (int+ (int* 16 (%hex c1)) (%hex (%byte b (int+ loc 2)))))))
                                (#t (do (vset! %loc (int+ loc 2) lv)
                                        (again (if (int< c1 64) (int+ c1 64) (int- c1 64)))))))
                       (%byte b (int+ loc 1))))
                    (#t (do (vset! %state %mid-line lv) (%char! t cat c)))))
                (vref %line lv) (vref %loc lv) (vref %limit lv)))
             ((int= cat c-invalid-char) (tex-error t "Text line contains an invalid character"))
             ((int= cat c-spacer)
               (match ((int= state %mid-line) (do (vset! %state %skip-blanks lv) (%char! t c-spacer 32)))
                      (#t (self t))))
             ((int= cat c-car-ret)
               (do (end-line!)
                   (match ((int= state %mid-line) (%char! t c-spacer 32))
                          ((int= state %skip-blanks) (self t))
                          (#t (%cs! t (tx t t-par))))))
             ((int= cat c-comment) (do (end-line!) (self t)))
             ((int= cat c-left-brace)
               (do (vset! %state %mid-line lv) (tx! t t-align (int+ (tx t t-align) 1)) (%char! t cat c)))
             ((int= cat c-right-brace)
               (do (vset! %state %mid-line lv) (tx! t t-align (int- (tx t t-align) 1)) (%char! t cat c)))
             (#t (do (vset! %state %mid-line lv) (%char! t cat c)))))
         ((fn (_ loc) (vset! %loc (int+ loc 1) lv) (%byte (vref %line lv) loc))
          (vref %loc lv)))))))

; An entry of an alignment has ended at the alignment tab or \cr last
; read: the rest of its column's template is read next, or nothing but
; the template's end when the entry began with \omit, and the column
; keeps what ended the entry (tex.web 789).
(def %end-entry!
  (fn (_ t)
    ((fn (_ column)
       (when (null? column) (tex-error t "(interwoven alignment preambles are not allowed)"))
       ((fn (_ began)
          (vset! 2 (tx t t-chr) column)
          (%push! t (Vector of 1 (if (int= began c-omit) (list (tx t t-endv)) (vref 1 column)) ()))
          (tx! t t-align 1000000))
        (vref 2 column)))
     (if (null? (tx t t-aligns)) () (vref 0 (first (tx t t-aligns)))))))

; The next token, unexpanded.  An alignment tab or a \cr that no brace
; of its entry encloses is not that token: it ends the entry (tex.web
; 342).
(def get-next
  (fn (self t)
    (%next t)
    (when (if (int= 0 (tx t t-align)) (if (int< 3 (tx t t-cmd)) (int< (tx t t-cmd) 6) #f) #f)
      (do (%end-entry! t) (self t)))))

; The token TOK is read next, and the token last read is read again next
; (tex.web 325).
(def back-token!
  (fn (_ t tok)
    (back-list! t (list tok))
    (unless (cs-token? tok)
      ((fn (_ cmd)
         (match ((int= cmd c-left-brace) (tx! t t-align (int- (tx t t-align) 1)))
                ((int= cmd c-right-brace) (tx! t t-align (int+ (tx t t-align) 1)))
                (#t ())))
       (int/ tok 256)))))
(def back-input! (fn (_ t) (back-token! t (tx t t-tok))))

(provide tex/mouth line-source string-source input-file! back-list! macro-input! noexpand-input! back-token!
         back-input! line-number get-next input-close! template-input!)
