; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/state.x -- what a run of TeX knows
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A run is a vector, made by tex-make and handed to everything: nothing
; here is the module's own, so two runs in one process do not meet.
;
; What TeX keeps in its table of equivalents (tex.web part 17) is kept in
; cells.  A cell is a vector (LEVEL COMMAND VALUE NAME CODE): a control
; sequence's meaning is its command and value, a parameter's or a code's
; is its value alone.  LEVEL is the depth of grouping the meaning was given
; at; an assignment inside a group saves the cell's old contents, and the
; group's end puts them back unless the cell was since assigned globally
; (tex.web part 19).  NAME is a control sequence's name, and CODE the
; character an active character or a one-character control sequence is
; named by, else -1.
;
; A command is TeX's number for it (tex.web 207-210); the numbers' order
; matters to TeX, which asks whether a command is below or above another.
(module tex/state)

(import x/type/dict)
(import x/type/err)
(import x/core/doors int+ int- int< int= char->int str-byte-len str-byte-ref)

; --- commands ----------------------------------------------------------------
(def c-relax 0) (def c-left-brace 1) (def c-right-brace 2) (def c-math-shift 3)
(def c-tab-mark 4) (def c-car-ret 5) (def c-mac-param 6) (def c-sup-mark 7)
(def c-sub-mark 8) (def c-ignore 9) (def c-spacer 10) (def c-letter 11)
(def c-other-char 12) (def c-active-char 13) (def c-par-end 13) (def c-comment 14)
(def c-stop 14) (def c-invalid-char 15) (def c-char-num 16) (def c-make-box 20)
(def c-leader-ship 31) (def c-ex-space 64) (def c-no-boundary 65)
(def c-min-internal 68) (def c-char-given 68) (def c-max-non-prefixed 70)
(def c-assign-int 73) (def c-def-code 85) (def c-set-font 87) (def c-def-font 88)
(def c-max-internal 89) (def c-max-command 100) (def c-undefined-cs 101)

; --- a run's slots -----------------------------------------------------------
(def t-cats 0)       ; the category codes, a cell a character
(def t-sfs 1)        ; the space factor codes
(def t-ints 2)       ; the integer parameters, a cell each, in TeX's order
(def t-names 3)      ; the control sequences by name
(def t-actives 4)    ; the active characters' cells
(def t-null-cs 5)    ; the control sequence with no name
(def t-save 6)       ; the save stack, most recent first
(def t-level 7)      ; the depth of grouping, 1 outside every group
(def t-fonts 8)      ; the fonts loaded, by number from 1; 0 is \nullfont
(def t-font-count 9)
(def t-cur-font 10)  ; the current font's cell: its value is a font number
(def t-input 11)     ; the input stack, innermost first
(def t-cmd 12)       ; the token last read: its command, its value,
(def t-chr 13)
(def t-cs 14)        ; its cell when it is a control sequence, else nil,
(def t-tok 15)       ; and the token itself
(def t-align 16)     ; braces opened less braces closed, as the reader counts
(def t-nest 17)      ; the lists being built, innermost first
(def t-dvi 18)       ; the DVI writer
(def t-find-font 19) ; the function that answers a font name's TFM bytes
(def t-font-glue 20) ; each font's interword glue, once made
(def t-par 21)       ; the cell of \par
(def t-done 22)      ; whether \end has been obeyed
(def t-slots 23)

(def tx (fn (_ t k) (Vector ref k t)))
(def tx! (fn (_ t k v) (Vector set! k v t)))

; --- cells -------------------------------------------------------------------
(def cell-make (fn (_ level cmd value name code) (Vector of level cmd value name code)))
(def cell-level (fn (_ c) (Vector ref 0 c)))
(def cell-cmd (fn (_ c) (Vector ref 1 c)))
(def cell-value (fn (_ c) (Vector ref 2 c)))
(def cell-name (fn (_ c) (Vector ref 3 c)))
(def cell-code (fn (_ c) (Vector ref 4 c)))

; --- errors ------------------------------------------------------------------
; TeX's error message TEXT.  A run stops at its first error.
(def tex-error (fn (_ t text) (Err raise (lit tex) text ())))
; A part of TeX that is not written yet.
(def tex-missing (fn (_ t what) (Err raise (lit tex) (Str8 append "x-tex does not yet have " what) ())))

; --- groups ------------------------------------------------------------------
; The save stack holds a saved cell as (CELL LEVEL COMMAND VALUE), and a
; group's beginning as (nil CODE . WORDS): what kind of group it is, and
; what its opener left for its end.

; A group of kind CODE begins.
(def group-begin!
  (fn (_ t code words)
    (tx! t t-save (pair (pair () (pair code words)) (tx t t-save)))
    (tx! t t-level (int+ (tx t t-level) 1))))

; The kind of the innermost group, or nil outside every group.
(def group-code
  (fn (_ t)
    ((fn (self l) (match ((null? l) ()) ((null? (first (first l))) (first (rest (first l)))) (#t (self (rest l)))))
     (tx t t-save))))

; The innermost group ends: what was saved in it is put back, and the
; answer is the words its opener left (tex.web 281-283).
(def group-end!
  (fn (_ t)
    ((fn (self l)
       (match
         ((null? l) (tex-error t "Extra }, or forgotten \\endgroup"))
         ((null? (first (first l)))
           (do (tx! t t-save (rest l))
               (tx! t t-level (int- (tx t t-level) 1))
               (rest (rest (first l)))))
         (#t
           ((fn (_ e)
              (def c (first e))
              (unless (int= (cell-level c) 1)
                (do (Vector set! 0 (first (rest e)) c)
                    (Vector set! 1 (first (rest (rest e))) c)
                    (Vector set! 2 (first (rest (rest (rest e)))) c)))
              (self (rest l)))
            (first l)))))
     (tx t t-save))))

; CELL is given the meaning COMMAND and VALUE at this level (tex.web 277).
(def define!
  (fn (_ t cell cmd value)
    (def level (tx t t-level))
    (unless (int= (cell-level cell) level)
      (do (tx! t t-save (pair (list cell (cell-level cell) (cell-cmd cell) (cell-value cell)) (tx t t-save)))
          (Vector set! 0 level cell)))
    (Vector set! 1 cmd cell)
    (Vector set! 2 value cell)))

; And at every level (tex.web 279).
(def define-global!
  (fn (_ t cell cmd value)
    (Vector set! 0 1 cell)
    (Vector set! 1 cmd cell)
    (Vector set! 2 value cell)))

; CELL, a parameter's or a code's, is given VALUE.
(def cell-set! (fn (_ t cell value) (define! t cell (cell-cmd cell) value)))

; --- control sequences -------------------------------------------------------

; The cell of the control sequence NAME, made undefined when it is new.
(def cs-cell
  (fn (_ t name)
    (def names (tx t t-names))
    (def got (names get name))
    (match ((null? got)
             ((fn (_ c) (names set! name c) c)
              (cell-make 0 c-undefined-cs 0 name
                         (if (int= (str-byte-len name) 1) (char->int (str-byte-ref name 0)) -1))))
           (#t got))))

; The cell of the active character C.
(def active-cell (fn (_ t c) (Vector ref c (tx t t-actives))))

; The primitive NAME means COMMAND with VALUE (tex.web 264).
(def primitive!
  (fn (_ t name cmd value)
    (define-global! t (cs-cell t name) cmd value)))

; --- parameters --------------------------------------------------------------
; The integer parameters, in the order of tex.web 230.
(def %int-names
  (list "pretolerance" "tolerance" "linepenalty" "hyphenpenalty" "exhyphenpenalty"
        "clubpenalty" "widowpenalty" "displaywidowpenalty" "brokenpenalty" "binoppenalty"
        "relpenalty" "predisplaypenalty" "postdisplaypenalty" "interlinepenalty"
        "doublehyphendemerits" "finalhyphendemerits" "adjdemerits" "mag" "delimiterfactor"
        "looseness" "time" "day" "month" "year" "showboxbreadth" "showboxdepth" "hbadness"
        "vbadness" "pausing" "tracingonline" "tracingmacros" "tracingstats"
        "tracingparagraphs" "tracingpages" "tracingoutput" "tracinglostchars"
        "tracingcommands" "tracingrestores" "uchyph" "outputpenalty" "maxdeadcycles"
        "hangafter" "floatingpenalty" "globaldefs" "fam" "escapechar" "defaulthyphenchar"
        "defaultskewchar" "endlinechar" "newlinechar" "language" "lefthyphenmin"
        "righthyphenmin" "holdinginserts" "errorcontextlines"))

(def i-tolerance 1) (def i-mag 17) (def i-time 20) (def i-day 21) (def i-month 22)
(def i-year 23) (def i-max-dead-cycles 40) (def i-hang-after 41) (def i-escape-char 45)
(def i-end-line-char 48)

; The value of integer parameter N.
(def int-par (fn (_ t n) (cell-value (Vector ref n (tx t t-ints)))))

; The category code and the space factor code of character C.
(def cat-code (fn (_ t c) (cell-value (Vector ref c (tx t t-cats)))))
(def sf-code (fn (_ t c) (cell-value (Vector ref c (tx t t-sfs)))))

; --- a run -------------------------------------------------------------------

; A run as IniTeX begins one (tex.web 222, 232, 240): every character an
; other character but the letters, the reverse solidus that escapes, the
; per cent that comments, the space, the end of a line, the null that is
; ignored and the delete that is invalid; the capitals' space factor 999;
; the parameters 0 but a few.  FIND-FONT answers the bytes of a font's TFM
; file from its name, a region, or nil.  DATE is the time the run began,
; an alist of year, month, day, hour and minute.
(def tex-make
  (fn (_ find-font date)
    (def t (Vector make t-slots ()))
    (def letter? (fn (_ c) (if (int< 64 c) (if (int< c 91) #t (if (int< 96 c) (int< c 123) #f)) #f)))
    (tx! t t-cats
      (Vector build 256
        (fn (_ c)
          (cell-make 1 0
            (match ((letter? c) c-letter) ((int= c 92) 0) ((int= c 37) c-comment) ((int= c 32) c-spacer)
                   ((int= c 13) c-car-ret) ((int= c 0) c-ignore) ((int= c 127) c-invalid-char)
                   (#t c-other-char))
            () -1))))
    (tx! t t-sfs
      (Vector build 256 (fn (_ c) (cell-make 1 0 (if (if (int< 64 c) (int< c 91) #f) 999 1000) () -1))))
    (tx! t t-names (Dict make 512))
    (tx! t t-actives (Vector build 256 (fn (_ c) (cell-make 0 c-undefined-cs 0 () c))))
    (tx! t t-null-cs (cell-make 0 c-undefined-cs 0 "" -1))
    (tx! t t-level 1)
    (tx! t t-fonts (Dict make))
    (tx! t t-font-count 0)
    (tx! t t-cur-font (cell-make 1 0 0 () -1))
    (tx! t t-align 1000000)
    (tx! t t-find-font find-font)
    (tx! t t-font-glue (Dict make))
    (tx! t t-done #f)
    (def field (fn (_ k) (if (null? date) 0 (Assoc get k date))))
    (tx! t t-ints
      (Vector from-list
        (List map
          (fn (_ name)
            ((fn (_ c) (primitive! t name c-assign-int c) c)
             (cell-make 1 0
               (match ((str=? name "tolerance") 10000) ((str=? name "mag") 1000)
                      ((str=? name "maxdeadcycles") 25) ((str=? name "hangafter") 1)
                      ((str=? name "escapechar") 92) ((str=? name "endlinechar") 13)
                      ((str=? name "time") (int+ (* 60 (field (lit hour))) (field (lit minute))))
                      ((str=? name "day") (field (lit day))) ((str=? name "month") (field (lit month)))
                      ((str=? name "year") (field (lit year)))
                      (#t 0))
               () -1)))
          %int-names)))
    t))

(provide tex/state
  c-relax c-left-brace c-right-brace c-math-shift c-tab-mark c-car-ret c-mac-param c-sup-mark
  c-sub-mark c-ignore c-spacer c-letter c-other-char c-active-char c-par-end c-comment c-stop
  c-invalid-char c-char-num c-make-box c-leader-ship c-ex-space c-no-boundary c-min-internal
  c-char-given c-max-non-prefixed c-assign-int c-def-code c-set-font c-def-font c-max-internal
  c-max-command c-undefined-cs
  t-cats t-sfs t-ints t-names t-actives t-null-cs t-save t-level t-fonts t-font-count t-cur-font
  t-input t-cmd t-chr t-cs t-tok t-align t-nest t-dvi t-find-font t-font-glue t-par t-done
  tx tx! cell-make cell-level cell-cmd cell-value cell-name cell-code tex-error tex-missing
  group-begin! group-code group-end! define! define-global! cell-set! cs-cell active-cell primitive!
  i-tolerance i-mag i-time i-day i-month i-year i-max-dead-cycles i-hang-after i-escape-char
  i-end-line-char int-par cat-code sf-code tex-make)
