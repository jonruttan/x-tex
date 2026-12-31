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

(import tex/vec vref vset!)
(import x/type/dict)
(import x/type/err)
(import x/core/doors int+ int- int< int= char->int str-byte-len str-byte-ref obj-same? obj-ref obj-set!)

; --- commands ----------------------------------------------------------------
(def c-relax 0) (def c-left-brace 1) (def c-right-brace 2) (def c-math-shift 3)
(def c-tab-mark 4) (def c-car-ret 5) (def c-mac-param 6) (def c-sup-mark 7)
(def c-sub-mark 8) (def c-ignore 9) (def c-spacer 10) (def c-letter 11)
(def c-other-char 12) (def c-active-char 13) (def c-par-end 13) (def c-comment 14)
(def c-stop 14) (def c-invalid-char 15) (def c-char-num 16) (def c-make-box 20)
(def c-hskip 26) (def c-kern 29) (def c-leader-ship 31) (def c-ex-space 64) (def c-no-boundary 65)
(def c-hmove 21) (def c-vmove 22) (def c-un-hbox 23) (def c-un-vbox 24) (def c-vskip 27)
(def c-vrule 35) (def c-hrule 36) (def c-set-aux 79) (def c-set-box-dimen 83) (def c-set-box 98)
(def c-remove-item 25) (def c-ignore-spaces 39) (def c-after-assignment 40) (def c-after-group 41)
(def c-penalty 42) (def c-start-par 43)
(def c-discretionary 47) (def c-set-prev-graf 80) (def c-set-shape 84)
(def c-set-page-dimen 81) (def c-set-page-int 82) (def c-mark 18) (def c-insert 37) (def c-vadjust 38)
(def c-ital-corr 44) (def c-case-shift 57) (def c-message 58) (def c-extension 59)
(def c-math-given 69) (def c-last-item 70) (def c-assign-mu-glue 76) (def c-assign-font-dimen 77)
(def c-assign-font-int 78) (def c-def-family 86) (def c-hyph-data 99)
(def c-min-internal 68) (def c-char-given 68) (def c-max-non-prefixed 70)
(def c-assign-int 73) (def c-assign-dimen 74) (def c-assign-glue 75) (def c-def-code 85) (def c-set-font 87) (def c-def-font 88)
(def c-begin-group 61) (def c-end-group 62) (def c-end-cs-name 67) (def c-register 89)
(def c-max-internal 89) (def c-advance 90) (def c-multiply 91) (def c-divide 92)
(def c-prefix 93) (def c-let 94) (def c-shorthand-def 95) (def c-def 97)
(def c-max-command 100) (def c-undefined-cs 101)
; What the reader expands: at these a token is not a command to obey.
(def c-expand-after 102) (def c-no-expand 103) (def c-input 104) (def c-if-test 105) (def c-fi-or-else 106)
(def c-toks-register 71) (def c-assign-toks 72)
(def c-cs-name 107) (def c-convert 108) (def c-the 109) (def c-call 111)
(def c-top-bot-mark 110)
; The commands of alignments (tex.web 208): c-endv ends a column's template.
(def c-endv 9) (def c-halign 32) (def c-valign 33) (def c-no-align 34) (def c-omit 63)
; The commands of math (tex.web 208).
(def c-delim-num 15) (def c-math-char-num 17) (def c-mskip 28) (def c-mkern 30) (def c-accent 45)
(def c-math-accent 46) (def c-eq-no 48) (def c-left-right 49) (def c-math-comp 50) (def c-limit-switch 51)
(def c-above 52) (def c-math-style 53) (def c-math-choice 54) (def c-non-script 55) (def c-vcenter 56)
(def c-radical 66)

; In a macro's token list a parameter of its text is the token of command
; c-match, the end of that text the token of c-end-match, and parameter N
; in its body the token of c-out-param and N: numbers no character token
; has (tex.web 207).
(def c-out-param 5) (def c-match 13) (def c-end-match 14)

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
(def t-counts 23)    ; the \count registers, a cell each
(def t-conds 24)     ; the conditionals not yet ended, innermost first
(def t-expand 25)    ; the function that expands the token last read
(def t-frozen-relax 26) ; a \relax no definition changes
(def t-work 27)      ; commands and expansions since storage was last collected
(def t-dimens 28)    ; the dimension parameters, a cell each, in TeX's order
(def t-glues 29)     ; the glue parameters
(def t-dimen-regs 30) ; the \dimen registers
(def t-skip-regs 31) ; the \skip registers
(def t-radix 32)     ; 10 when the number last read was written in decimal digits
(def t-mag-set 33)   ; the magnification once it has been used, else 0
(def t-toks 34)      ; the token list parameters
(def t-toks-regs 35) ; the \toks registers
(def t-open-input 36) ; the function that opens a file to \input by its path
(def t-force-eof 37) ; whether \endinput has said the file being read ends with its line
(def t-naming 38)    ; whether a file's name is being read
(def t-boxes 39)     ; the box registers: a cell's value is a box, or nil when void
(def t-codes 40)     ; the code tables but \catcode and \sfcode: (LC UC MATH DEL), a cell a character
(def t-fams 41)      ; the math families' fonts: text, script and scriptscript, 16 cells each
(def t-font-ids 42)  ; each font's identifier, a cell no definition changes
(def t-font-ints 43) ; each font's (HYPHENCHAR SKEWCHAR), and for \nullfont its parameters after
(def t-mu-glues 44)  ; the math glue parameters
(def t-mu-regs 45)   ; the \muskip registers
(def t-terminal 46)  ; the function that is given what the run says on the terminal
(def t-after-token 47) ; the token \afterassignment has waiting, or nil
(def t-after-group 48) ; the tokens of \aftergroup a group's end has let go, first said first
(def t-hyph 49)      ; the patterns and exceptions, which tex/hyph keeps; nil until there are any
(def t-last-badness 50) ; how bad the glue of the box last made was
(def t-par-shape 51) ; the cell of \parshape: nil, or a list of (INDENT . WIDTH), a line each
(def t-page 52)      ; the page being made, which tex/page keeps
(def t-marks 53)     ; the marks: \topmark, \firstmark, \botmark, \splitfirstmark, \splitbotmark, each tokens or nil
(def t-aligns 54)    ; the alignments being built, innermost first, which tex/align keeps
(def t-endv 55)      ; the token a column's template ends with
(def t-slots 56)

(def tx (fn (_ t k) (obj-ref t (int+ k 1))))
(def tx! (fn (_ t k v) (obj-set! t (int+ k 1) v)))

; --- cells -------------------------------------------------------------------
(def cell-make (fn (_ level cmd value name code) (Vector of level cmd value name code)))
(def cell-level (fn (_ c) (vref 0 c)))
(def cell-cmd (fn (_ c) (vref 1 c)))
(def cell-value (fn (_ c) (vref 2 c)))
(def cell-name (fn (_ c) (vref 3 c)))
(def cell-code (fn (_ c) (vref 4 c)))

; --- tokens ------------------------------------------------------------------
; A token is a character's, the number 256 COMMAND + CHARACTER, or a
; control sequence's, its cell.

(def cs-token? (fn (_ tok) (not (number? tok))))

; Whether tokens A and B are the same token.
(def tok=?
  (fn (_ a b)
    (match ((cs-token? a) (if (cs-token? b) (obj-same? a b) #f))
           ((cs-token? b) #f)
           (#t (int= a b)))))

; Whether token TOK is a character's and its number is below N.
(def tok<? (fn (_ tok n) (if (cs-token? tok) #f (int< tok n))))

; --- storage -----------------------------------------------------------------
; x frees nothing until it is asked to, and reading a token leaves a few
; hundred objects behind it, so a run asks: once every so many commands
; obeyed and tokens expanded.  A turn of a macro that tests a number,
; advances a register and calls itself is 6 of those and was measured at
; 9,600 objects; a collection was measured at 3 ms for what is kept and
; 15 ns an object freed, against 85 ns to make one.  At 500 a collection
; frees some 800,000 objects and its fixed part is a few per cent of the
; time between two.
(def %collect-every 500)
(def tick!
  (fn (_ t)
    (def n (int+ (tx t t-work) 1))
    (match ((int< n %collect-every) (tx! t t-work n))
           (#t (do (tx! t t-work 0) (Heap collect))))))

; --- errors ------------------------------------------------------------------
; TeX's error message TEXT.  A run stops at its first error.
(def tex-error (fn (_ t text) (Err raise (lit tex) text ())))
; A part of TeX that is not written yet.
(def tex-missing (fn (_ t what) (Err raise (lit tex) (Str8 append "x-tex does not yet have " what) ())))

; --- groups ------------------------------------------------------------------
; The save stack holds a saved cell as (CELL LEVEL COMMAND VALUE), a
; group's beginning as (nil CODE . WORDS): what kind of group it is, and
; what its opener left for its end; and a token of \aftergroup as
; (0 . TOKEN).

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

; The innermost group ends: what was saved in it is put back, the tokens
; of \aftergroup are left in the run for whoever ended the group to read
; next, and the answer is the words its opener left (tex.web 281-283,
; 326).
(def group-end!
  (fn (_ t)
    ((fn (self l)
       (match
         ((null? l) (tex-error t "Extra }, or forgotten \\endgroup"))
         ((null? (first (first l)))
           (do (tx! t t-save (rest l))
               (tx! t t-level (int- (tx t t-level) 1))
               (rest (rest (first l)))))
         ((number? (first (first l)))
           (do (tx! t t-after-group (pair (rest (first l)) (tx t t-after-group)))
               (self (rest l))))
         (#t
           ((fn (_ e)
              (def c (first e))
              (unless (int= (cell-level c) 1)
                (do (vset! 0 (first (rest e)) c)
                    (vset! 1 (first (rest (rest e))) c)
                    (vset! 2 (first (rest (rest (rest e)))) c)))
              (self (rest l)))
            (first l)))))
     (tx t t-save))))

; TOKEN is to be read again when the group being built ends; outside
; every group it is dropped (tex.web 280).
(def group-after!
  (fn (_ t token)
    (when (int< 1 (tx t t-level)) (tx! t t-save (pair (pair 0 token) (tx t t-save))))))

; CELL is given the meaning COMMAND and VALUE at this level (tex.web 277).
(def define!
  (fn (_ t cell cmd value)
    (def level (tx t t-level))
    (unless (int= (cell-level cell) level)
      (do (tx! t t-save (pair (list cell (cell-level cell) (cell-cmd cell) (cell-value cell)) (tx t t-save)))
          (vset! 0 level cell)))
    (vset! 1 cmd cell)
    (vset! 2 value cell)))

; And at every level (tex.web 279).
(def define-global!
  (fn (_ t cell cmd value)
    (vset! 0 1 cell)
    (vset! 1 cmd cell)
    (vset! 2 value cell)))

; CELL, a parameter's or a code's, is given VALUE.
(def cell-set! (fn (_ t cell value) (define! t cell (cell-cmd cell) value)))

; --- control sequences -------------------------------------------------------

; The cell of the control sequence NAME, made undefined when it is new.
; A string ends at a null character, so the name that is one null
; character is the string with no length, and its cell knows the
; character.
(def cs-cell
  (fn (_ t name)
    (def names (tx t t-names))
    (def got (names get name))
    (match ((null? got)
             ((fn (_ c) (names set! name c) c)
              (cell-make 0 c-undefined-cs 0 name
                         ((fn (_ n) (match ((int= n 1) (char->int (str-byte-ref name 0))) ((int= n 0) 0) (#t -1)))
                          (str-byte-len name)))))
           (#t got))))

; The cell of the active character C.
(def active-cell (fn (_ t c) (vref c (tx t t-actives))))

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
(def i-year 23) (def i-max-dead-cycles 40) (def i-hang-after 41) (def i-global-defs 43)
(def i-escape-char 45)
(def i-end-line-char 48) (def i-default-hyphen-char 46) (def i-default-skew-char 47)
(def i-hbadness 26) (def i-vbadness 27) (def i-new-line-char 49)
(def i-pretolerance 0) (def i-line-penalty 2) (def i-hyphen-penalty 3) (def i-ex-hyphen-penalty 4)
(def i-club-penalty 5) (def i-widow-penalty 6) (def i-broken-penalty 8) (def i-inter-line-penalty 13)
(def i-double-hyphen-demerits 14) (def i-final-hyphen-demerits 15) (def i-adj-demerits 16)
(def i-looseness 19) (def i-left-hyphen-min 51) (def i-right-hyphen-min 52)
(def i-uc-hyph 38) (def i-language 50) (def i-output-penalty 39)

; The value of integer parameter N.
(def int-par (fn (_ t n) (cell-value (vref n (tx t t-ints)))))

; The category code and the space factor code of character C.
(def cat-code (fn (_ t c) (cell-value (vref c (tx t t-cats)))))
(def sf-code (fn (_ t c) (cell-value (vref c (tx t t-sfs)))))

; The dimension parameters, in the order of tex.web 247, and the glue
; parameters, in that of tex.web 224 (the three for math are not here).
(def %dimen-names
  (list "parindent" "mathsurround" "lineskiplimit" "hsize" "vsize" "maxdepth" "splitmaxdepth"
        "boxmaxdepth" "hfuzz" "vfuzz" "delimitershortfall" "nulldelimiterspace" "scriptspace"
        "predisplaysize" "displaywidth" "displayindent" "overfullrule" "hangindent" "hoffset"
        "voffset" "emergencystretch"))
(def %glue-names
  (list "lineskip" "baselineskip" "parskip" "abovedisplayskip" "belowdisplayskip"
        "abovedisplayshortskip" "belowdisplayshortskip" "leftskip" "rightskip" "topskip"
        "splittopskip" "tabskip" "spaceskip" "xspaceskip" "parfillskip"))
(def d-hfuzz 8) (def d-overfull-rule 16) (def d-par-indent 0)
(def d-hsize 3) (def d-hang-indent 17) (def d-emergency-stretch 20)
(def g-par-skip 2) (def g-left-skip 7) (def g-right-skip 8) (def g-par-fill-skip 14)
(def d-line-skip-limit 2) (def d-box-max-depth 7) (def d-h-offset 18) (def d-v-offset 19)
(def g-line-skip 0) (def g-baseline-skip 1)
(def g-space-skip 12) (def g-xspace-skip 13)
(def d-vsize 4) (def d-max-depth 5) (def g-top-skip 9)
(def d-split-max-depth 6) (def g-split-top-skip 10) (def i-floating-penalty 42) (def i-holding-inserts 53)
(def g-tab-skip 11)
(def i-display-widow-penalty 7) (def i-bin-op-penalty 9) (def i-rel-penalty 10) (def i-pre-display-penalty 11)
(def i-post-display-penalty 12) (def i-delimiter-factor 18) (def i-fam 44)
(def d-math-surround 1) (def d-delimiter-shortfall 10) (def d-null-delimiter-space 11) (def d-script-space 12)
(def d-pre-display-size 13) (def d-display-width 14) (def d-display-indent 15)
(def g-above-display-skip 3) (def g-below-display-skip 4) (def g-above-display-short-skip 5)
(def g-below-display-short-skip 6) (def k-every-math 2) (def k-every-display 3)

; The value of dimension parameter N, and of glue parameter N.
(def dimen-par (fn (_ t n) (cell-value (vref n (tx t t-dimens)))))
(def glue-par (fn (_ t n) (cell-value (vref n (tx t t-glues)))))

; The registers of kind KIND: 0 \count, 1 \dimen, 2 \skip, 3 \muskip, 5
; \toks.  The kinds are TeX's levels of internal quantity (tex.web 410).
(def registers
  (fn (_ t kind)
    (tx t (match ((int= kind 0) t-counts) ((int= kind 1) t-dimen-regs) ((int= kind 2) t-skip-regs)
                 ((int= kind 3) t-mu-regs) (#t t-toks-regs)))))

; The table of the codes named TABLE: cat, sf, lc, uc, math or del.
(def code-table
  (fn (_ t table)
    (match ((eq? table (lit cat)) (tx t t-cats)) ((eq? table (lit sf)) (tx t t-sfs))
           ((eq? table (lit lc)) (vref 0 (tx t t-codes))) ((eq? table (lit uc)) (vref 1 (tx t t-codes)))
           ((eq? table (lit math)) (vref 2 (tx t t-codes))) (#t (vref 3 (tx t t-codes))))))

; Character C's code in the table named TABLE.
(def code-of (fn (_ t table c) (cell-value (vref c (code-table t table)))))

; The token list parameters, in the order of tex.web 230.
(def %toks-names
  (list "output" "everypar" "everymath" "everydisplay" "everyhbox" "everyvbox" "everyjob" "everycr"
        "errhelp"))
(def k-output 0) (def k-every-hbox 4) (def k-every-vbox 5) (def k-every-par 1) (def k-every-cr 7)

; The cell of token list parameter N; its value is a list of tokens.
(def toks-cell (fn (_ t n) (vref n (tx t t-toks))))

; --- glue --------------------------------------------------------------------
; Glue is a vector (WIDTH STRETCH SHRINK STRETCH-ORDER SHRINK-ORDER), the
; orders 0 for a finite amount and 1, 2, 3 for fil, fill and filll.  One
; is never changed once made.
(def spec-make (fn (_ width stretch shrink stretch-order shrink-order)
                 (Vector of width stretch shrink stretch-order shrink-order)))
(def spec-width (fn (_ g) (vref 0 g)))
(def spec-stretch (fn (_ g) (vref 1 g)))
(def spec-shrink (fn (_ g) (vref 2 g)))
(def spec-stretch-order (fn (_ g) (vref 3 g)))
(def spec-shrink-order (fn (_ g) (vref 4 g)))
(def spec-zero (spec-make 0 0 0 0 0))

; The magnification is settled: once a true dimension or a page has used
; it, it may not change (tex.web 288).
(def prepare-mag!
  (fn (_ t)
    (def mag (int-par t i-mag))
    (when (if (int< 0 (tx t t-mag-set)) (not (int= mag (tx t t-mag-set))) #f)
      (tex-error t (Str8 append "Incompatible magnification (" (Str8 str mag) ");\n the previous value will be retained ("
                                (Str8 str (tx t t-mag-set)) ")")))
    (when (if (int< mag 1) #t (int< 32768 mag)) (tex-error t "Illegal magnification has been changed to 1000"))
    (tx! t t-mag-set mag)))

; --- a run -------------------------------------------------------------------

; A run as IniTeX begins one (tex.web 222, 232, 240): every character an
; other character but the letters, the reverse solidus that escapes, the
; per cent that comments, the space, the end of a line, the null that is
; ignored and the delete that is invalid; the capitals' space factor 999;
; the parameters 0 but a few.  FIND-FONT answers the bytes of a font's TFM
; file from its name, a region, or nil.  DATE is the time the run began,
; an alist of year, month, day, hour and minute.  OPEN-INPUT opens the
; file at a path to be read: (SOURCE . CLOSE), a function that answers its
; lines as the mouth wants them and one that closes it, or nil when there
; is no such file.  TERMINAL is given what the run says on the terminal, a
; string at a time.
(def tex-make
  (fn (_ find-font date open-input terminal)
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
    (tx! t t-work 0)
    (def table
      (fn (_ names cmd value)
        (Vector from-list
          (List map (fn (_ name) ((fn (_ c) (primitive! t name cmd c) c) (cell-make 1 0 value () -1))) names))))
    (tx! t t-dimens (table %dimen-names c-assign-dimen 0))
    (tx! t t-glues (table %glue-names c-assign-glue spec-zero))
    (tx! t t-dimen-regs (Vector build 256 (fn (_ n) (cell-make 1 0 0 () -1))))
    (tx! t t-skip-regs (Vector build 256 (fn (_ n) (cell-make 1 0 spec-zero () -1))))
    ; A letter is its own lower case and the capital its upper; a
    ; character's math code is itself, a digit's and a letter's of the
    ; variable family; and only the full stop is a delimiter, the null one
    ; (tex.web 232, 240).
    (tx! t t-codes
      (Vector of
        (Vector build 256 (fn (_ c) (cell-make 1 0 (if (letter? c) (if (int< c 91) (int+ c 32) c) 0) () -1)))
        (Vector build 256 (fn (_ c) (cell-make 1 0 (if (letter? c) (if (int< c 91) c (int- c 32)) 0) () -1)))
        (Vector build 256
          (fn (_ c) (cell-make 1 0 (match ((letter? c) (int+ c 28928)) ((if (int< 47 c) (int< c 58) #f) (int+ c 28672)) (#t c))
                               () -1)))
        (Vector build 256 (fn (_ c) (cell-make 1 0 (if (int= c 46) 0 -1) () -1)))))
    (tx! t t-fams (Vector build 48 (fn (_ n) (cell-make 1 0 0 () -1))))
    (tx! t t-font-ids (Dict make))
    ((tx t t-font-ids) set! 0 (cell-make 1 c-set-font 0 "nullfont" -1))
    (tx! t t-font-ints (Dict make))
    ; \nullfont hyphenates with a hyphen, has no skew character and has
    ; seven parameters, all zero (tex.web 552).
    ((tx t t-font-ints) set! 0 (Vector of 45 -1 (Vector make 7 0)))
    (tx! t t-mu-glues (table (list "thinmuskip" "medmuskip" "thickmuskip") c-assign-mu-glue spec-zero))
    (tx! t t-mu-regs (Vector build 256 (fn (_ n) (cell-make 1 0 spec-zero () -1))))
    (tx! t t-terminal terminal)
    (tx! t t-hyph ())
    (tx! t t-aligns ())
    (tx! t t-endv (cell-make 1 c-endv 0 "endtemplate" -1))
    (tx! t t-marks (Vector make 5 ()))
    (tx! t t-last-badness 0)
    (tx! t t-par-shape (cell-make 1 0 () () -1))
    (tx! t t-radix 0)
    (tx! t t-mag-set 0)
    (tx! t t-toks (table %toks-names c-assign-toks ()))
    (tx! t t-toks-regs (Vector build 256 (fn (_ n) (cell-make 1 0 () () -1))))
    (tx! t t-open-input open-input)
    (tx! t t-force-eof #f)
    (tx! t t-naming #f)
    (tx! t t-boxes (Vector build 256 (fn (_ n) (cell-make 1 0 () () -1))))
    (tx! t t-counts (Vector build 256 (fn (_ n) (cell-make 1 0 0 () -1))))
    (tx! t t-frozen-relax (cell-make 1 c-relax 256 "relax" -1))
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
  c-max-command c-undefined-cs c-begin-group c-end-group c-end-cs-name c-register c-advance
  c-multiply c-divide c-prefix c-let c-shorthand-def c-def c-expand-after c-no-expand c-if-test
  c-fi-or-else c-cs-name c-convert c-the c-call c-out-param c-match c-end-match
  t-counts t-conds t-expand t-frozen-relax t-work tick! cs-token? tok=? tok<? i-global-defs
  c-hskip c-kern c-assign-dimen c-assign-glue t-dimens t-glues t-dimen-regs t-skip-regs t-radix
  t-mag-set d-hfuzz d-overfull-rule g-space-skip g-xspace-skip dimen-par glue-par registers
  spec-make spec-width spec-stretch spec-shrink spec-stretch-order spec-shrink-order spec-zero
  prepare-mag! c-input c-toks-register c-assign-toks t-toks t-toks-regs t-open-input t-force-eof
  t-naming k-output k-every-hbox toks-cell
  c-hmove c-vmove c-un-hbox c-un-vbox c-vskip c-vrule c-hrule c-set-aux c-set-box-dimen c-set-box
  t-boxes d-line-skip-limit d-box-max-depth d-h-offset d-v-offset g-line-skip g-baseline-skip
  k-every-vbox
  c-remove-item c-ignore-spaces c-penalty c-start-par c-ital-corr c-case-shift c-message c-extension
  c-math-given c-last-item c-assign-mu-glue c-assign-font-dimen c-assign-font-int c-def-family
  c-hyph-data t-codes t-fams t-font-ids t-font-ints t-mu-glues t-mu-regs t-terminal code-table code-of
  i-default-hyphen-char i-default-skew-char c-after-assignment c-after-group t-after-token
  t-after-group t-hyph t-last-badness i-hbadness i-vbadness i-new-line-char d-par-indent group-after!
  c-discretionary c-set-prev-graf c-set-shape t-par-shape i-pretolerance i-line-penalty
  i-hyphen-penalty i-ex-hyphen-penalty i-club-penalty i-widow-penalty i-broken-penalty
  i-inter-line-penalty i-double-hyphen-demerits i-final-hyphen-demerits i-adj-demerits i-looseness
  i-left-hyphen-min i-right-hyphen-min i-uc-hyph i-language d-hsize d-hang-indent d-emergency-stretch g-par-skip
  g-left-skip g-right-skip g-par-fill-skip k-every-par
  c-set-page-dimen c-set-page-int c-mark c-insert c-vadjust t-page i-output-penalty d-vsize
  d-max-depth g-top-skip c-top-bot-mark t-marks d-split-max-depth g-split-top-skip i-floating-penalty
  i-holding-inserts c-endv c-halign c-valign c-no-align c-omit t-aligns t-endv g-tab-skip k-every-cr
  c-delim-num c-math-char-num c-mskip c-mkern c-accent c-math-accent c-eq-no c-left-right c-math-comp
  c-limit-switch c-above c-math-style c-math-choice c-non-script c-vcenter c-radical
  i-display-widow-penalty i-bin-op-penalty i-rel-penalty i-pre-display-penalty i-post-display-penalty
  i-delimiter-factor i-fam d-math-surround d-delimiter-shortfall d-null-delimiter-space d-script-space
  d-pre-display-size d-display-width d-display-indent g-above-display-skip g-below-display-skip
  g-above-display-short-skip g-below-display-short-skip k-every-math k-every-display
  t-cats t-sfs t-ints t-names t-actives t-null-cs t-save t-level t-fonts t-font-count t-cur-font
  t-input t-cmd t-chr t-cs t-tok t-align t-nest t-dvi t-find-font t-font-glue t-par t-done
  tx tx! cell-make cell-level cell-cmd cell-value cell-name cell-code tex-error tex-missing
  group-begin! group-code group-end! define! define-global! cell-set! cs-cell active-cell primitive!
  i-tolerance i-mag i-time i-day i-month i-year i-max-dead-cycles i-hang-after i-escape-char
  i-end-line-char int-par cat-code sf-code tex-make)
