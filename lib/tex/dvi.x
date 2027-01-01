; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/dvi.x -- the DVI file, written as TeX writes it
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; A DVI file is a preamble, the pages, and a postamble (tex.web parts 31
; and 32).  A page is commands of one byte and their operands: set a
; character and move right by its width, move right or down, choose a font.
; The file TeX writes for a document is one particular file, and this
; writes that file byte for byte, which takes two things past the format:
;
; The moves.  Each of right and down has two registers, w and x, y and z.
; A move that sets a register costs its bytes once, and the same move
; later costs one byte.  TeX decides which earlier moves to turn into
; register settings by looking back through the moves of the boxes still
; open (tex.web 607-615), and what it decides is part of the file.
;
; The buffer.  TeX can change a move it has already written only while
; that byte is still in its output buffer, which it empties a half at a
; time, so the buffer's size is part of the file as well.  It is TeX
; Live's, 16384, the dvi_buf_size of its texmf.cnf.
;
; The bytes go to a sink, a function given a region (BUF START LENGTH) each
; time half the buffer is full, so a file is never held whole.
(module tex/dvi)

(import tex/vec vref vset!)
(import x/codec/bytes)
(import tex/tfm tfm-name tfm-check-sum tfm-design-size tfm-size)
(import x/core/doors int+ int- int* int/ int% int< int= char->int str-byte-ref str-byte-len str-make str->ptr ptr-set!)

(def %buf-size 16384)
(def %half-buf 8192)

; --- commands ----------------------------------------------------------------
(def %set1 128) (def %set-rule 132) (def %put-rule 137)
(def %bop 139) (def %eop 140) (def %push 141) (def %pop 142)
(def %right1 143) (def %down1 157)
(def %fnt-num-0 171) (def %fnt1 235) (def %fnt-def1 243)
(def %xxx1 239) (def %xxx4 242)
(def %pre 247) (def %post 248) (def %post-post 249)
(def %id 2)
; What a move becomes when a register takes it: right1 to w1 and down1 to
; y1 are 5 on, x1 and z1 are 10 on, and w0 and y0, x0 and z0 are 4 and 9.
(def %to-y 5) (def %to-z 10) (def %y0 4) (def %z0 9)

; --- slots -------------------------------------------------------------------
(def %sink 0)        ; where the bytes go
(def %buf 1)         ; the output buffer
(def %ptr 2)         ; where the next byte goes in it
(def %limit 3)       ; where the buffer is next emptied
(def %offset 4)      ; the file position of the buffer's first byte
(def %gone 5)        ; how many bytes have left the buffer
(def %h 6)           ; where the file's reader is, across and down
(def %v 7)
(def %font 8)        ; the number of the font it has, 0 for none
(def %down 9)        ; the moves down not yet out of reach, most recent first
(def %right 10)      ; and the moves right
(def %pages 11)      ; how many pages are written
(def %last-bop 12)   ; where the last page began, -1 before the first
(def %max-v 13)      ; the tallest page's height plus depth
(def %max-h 14)      ; the widest page's width
(def %max-push 15)   ; the deepest nesting of boxes
(def %fonts 16)      ; the fonts defined so far, (NUMBER . FONT), highest first
(def %slots 17)

(def %g (fn (_ d k) (vref k d)))
(def %s! (fn (_ d k x) (vset! k x d)))

; A writer whose bytes go to SINK.
(def dvi-make
  (fn (_ sink)
    (def d (Vector make %slots 0))
    (%s! d %sink sink)
    (%s! d %buf (str-make %buf-size))
    (%s! d %limit %buf-size)
    (%s! d %down ())
    (%s! d %right ())
    (%s! d %last-bop -1)
    (%s! d %fonts ())
    d))

; Half the buffer is full: it goes to the sink (tex.web 598).
(def %swap!
  (fn (_ d)
    (match ((int= (%g d %limit) %buf-size)
             (do ((%g d %sink) (list (%g d %buf) 0 %half-buf))
                 (%s! d %limit %half-buf)
                 (%s! d %offset (int+ (%g d %offset) %buf-size))
                 (%s! d %ptr 0)))
           (#t
             (do ((%g d %sink) (list (%g d %buf) %half-buf %half-buf))
                 (%s! d %limit %buf-size))))
    (%s! d %gone (int+ (%g d %gone) %half-buf))))

; One byte.
(def dvi-out!
  (fn (_ d b)
    (def at (%g d %ptr))
    (ptr-set! (str->ptr (%g d %buf)) at b 1)
    (%s! d %ptr (int+ at 1))
    (when (int= (int+ at 1) (%g d %limit)) (%swap! d))))

; Four bytes, a number of either sign (tex.web 600).
(def dvi-four!
  (fn (_ d x)
    (def low
      (match ((int< x 0)
               ((fn (_ y) (dvi-out! d (int+ (int/ y 16777216) 128)) (int% y 16777216))
                (int+ (int+ x 1073741824) 1073741824)))
             (#t (do (dvi-out! d (int/ x 16777216)) (int% x 16777216)))))
    (dvi-out! d (int/ low 65536))
    (dvi-out! d (int/ (int% low 65536) 256))
    (dvi-out! d (int% low 256))))

; The file position of the next byte.
(def dvi-here (fn (_ d) (int+ (%g d %offset) (%g d %ptr))))

; --- moves -------------------------------------------------------------------
; A move is a vector (WIDTH LOCATION INFO): how far, where its command is
; in the file, and what may still be done with it (tex.web 608).
(def %y-here 1)      ; it sets y (or w)
(def %z-here 2)      ; it sets z (or x)
(def %yz-ok 3)       ; it could be changed to set either
(def %y-ok 4)        ; it could be changed to set y only
(def %z-ok 5)        ; z only
(def %d-fixed 6)     ; it cannot be changed
; What has been passed on the way back: a setting of y, of z.
(def %y-seen 6) (def %z-seen 12)

; The move W written out in full under command O, in as few bytes as hold
; it (tex.web 610).
(def %plain-move!
  (fn (_ d w o)
    (def a (if (int< w 0) (int- 0 w) w))
    (match ((not (int< a 8388608)) (do (dvi-out! d (int+ o 3)) (dvi-four! d w)))
           ((not (int< a 32768))
             ((fn (_ u)
                (dvi-out! d (int+ o 2))
                (dvi-out! d (int/ u 65536))
                (dvi-out! d (int/ (int% u 65536) 256))
                (dvi-out! d (int% u 256)))
              (if (int< w 0) (int+ w 16777216) w)))
           ((not (int< a 128))
             ((fn (_ u)
                (dvi-out! d (int+ o 1))
                (dvi-out! d (int/ u 256))
                (dvi-out! d (int% u 256)))
              (if (int< w 0) (int+ w 65536) w)))
           (#t (do (dvi-out! d o) (dvi-out! d (if (int< w 0) (int+ w 256) w)))))))

; The command of the move P, still in the buffer, raised by BY so that it
; sets a register.
(def %change!
  (fn (_ d p by)
    (def k ((fn (_ k) (if (int< k 0) (int+ k %buf-size) k)) (int- (vref 1 p) (%g d %offset))))
    (ptr-set! (str->ptr (%g d %buf)) k (int+ by (char->int (str-byte-ref (%g d %buf) k))) 1)))

; The earlier move of width W to use again, looking back through MOVES
; with STATE what has been passed: (MOVE . BETWEEN), BETWEEN how many moves
; lie between it and the new one, or nil when there is none (tex.web
; 611-614).  A move of the same width that sets a register is the one,
; unless the other register was set since and so nests wrongly; one that
; could still set a register is changed to set it.  The search ends at a
; move that has left the buffer.
(def %find
  (fn (self d w moves state between)
    (match
      ((null? moves) ())
      (#t
        ((fn (_ p)
           (def info (vref 2 p))
           (def gone? (int< (vref 1 p) (%g d %gone)))
           (def on (fn (_ state) (if gone? () (self d w (rest moves) state (int+ between 1)))))
           (def take (fn (_ by here) (if gone? () (do (%change! d p by) (vset! 2 here p) (pair p between)))))
           (def case (int+ state info))
           (match
             ((int= (vref 0 p) w)
               (match ((if (int= case 3) #t (if (int= case 4) #t (if (int= case 15) #t (int= case 16)))) (take %to-y %y-here))
                      ((if (int= case 5) #t (if (int= case 9) #t (int= case 11))) (take %to-z %z-here))
                      ((if (int= case 1) #t (if (int= case 2) #t (if (int= case 8) #t (int= case 13)))) (pair p between))
                      (#t (on state))))
             ((int= case %y-here) (on %y-seen))
             ((int= case %z-here) (on %z-seen))
             ((if (int= case 8) #t (int= case 13)) ())
             (#t (on state))))
         (first moves))))))

; A move of W right (O is right1) or down (down1), written the cheapest
; way the earlier moves allow (tex.web 607, 609).
(def %move!
  (fn (_ d w o)
    (def slot (if (int= o %down1) %down %right))
    (def q (Vector of w (dvi-here d) %yz-ok))
    (def below (%g d slot))
    (%s! d slot (pair q below))
    (def hit (%find d w below 0 0))
    (match
      ((null? hit) (%plain-move! d w o))
      (#t
        ((fn (_ y?)
           (vset! 2 (vref 2 (first hit)) q)
           (dvi-out! d (int+ o (if y? %y0 %z0)))
           ; The moves between can no longer set the register just used.
           ((fn (self l n)
              (when (int< 0 n)
                ((fn (_ m)
                   (def info (vref 2 m))
                   (match (y? (match ((int= info %yz-ok) (vset! 2 %z-ok m))
                                     ((int= info %y-ok) (vset! 2 %d-fixed m))
                                     (#t ())))
                          (#t (match ((int= info %yz-ok) (vset! 2 %y-ok m))
                                     ((int= info %z-ok) (vset! 2 %d-fixed m))
                                     (#t ()))))
                   (self (rest l) (int- n 1)))
                 (first l))))
            below (rest hit)))
         (int= (vref 2 (first hit)) %y-here))))))

; The reader moved across to H, and down to V.
(def dvi-synch-h!
  (fn (_ d h)
    (unless (int= h (%g d %h)) (do (%move! d (int- h (%g d %h)) %right1) (%s! d %h h)))))
(def dvi-synch-v!
  (fn (_ d v)
    (unless (int= v (%g d %v)) (do (%move! d (int- v (%g d %v)) %down1) (%s! d %v v)))))

; The moves written at or after the file position AT are forgotten: the
; box they were in has ended (tex.web 615).
(def dvi-prune!
  (fn (_ d at)
    (def cut (fn (self l) (match ((null? l) l) ((int< (vref 1 (first l)) at) l) (#t (self (rest l))))))
    (%s! d %down (cut (%g d %down)))
    (%s! d %right (cut (%g d %right)))))

; A box inside a box begins: the reader's place is saved.  S is how deep.
(def dvi-push!
  (fn (_ d s)
    (dvi-out! d %push)
    (when (int< (%g d %max-push) s) (%s! d %max-push s))))
; It ends, having begun at the file position AT: a push with nothing after
; it is taken back (tex.web 601).
(def dvi-pop!
  (fn (_ d at)
    (match ((if (int= at (dvi-here d)) (int< 0 (%g d %ptr)) #f) (%s! d %ptr (int- (%g d %ptr) 1)))
           (#t (dvi-out! d %pop)))))

; Where the reader is, (H . V), and the reader put back there after a pop.
(def dvi-place (fn (_ d) (pair (%g d %h) (%g d %v))))
(def dvi-place! (fn (_ d place) (%s! d %h (first place)) (%s! d %v (rest place))))

; --- fonts and characters ----------------------------------------------------

; The definition of FONT as number N (tex.web 602).
(def %font-def!
  (fn (_ d n font)
    (dvi-out! d %fnt-def1)
    (dvi-out! d (int- n 1))
    (def sum (tfm-check-sum font))
    ((fn (self i) (when (int< i 4) (do (dvi-out! d (Bytes ref sum i)) (self (int+ i 1))))) 0)
    (dvi-four! d (tfm-size font))
    (dvi-four! d (tfm-design-size font))
    (def name (tfm-name font))
    (dvi-out! d 0)
    (dvi-out! d (str-byte-len name))
    ((fn (self i)
       (when (int< i (str-byte-len name))
         (do (dvi-out! d (char->int (str-byte-ref name i))) (self (int+ i 1))))) 0)))

; FONT, TeX's font number N from 1, is the one the reader has: defined in
; the file the first time, and chosen when it is not the current one
; (tex.web 621).
(def dvi-font!
  (fn (_ d n font)
    (unless (int= n (%g d %font))
      (do (unless (List any? (fn (_ e) (int= (first e) n)) (%g d %fonts))
            (do (%font-def! d n font)
                (%s! d %fonts
                  ((fn (self l) (match ((null? l) (list (pair n font)))
                                       ((int< (first (first l)) n) (pair (pair n font) l))
                                       (#t (pair (first l) (self (rest l))))))
                   (%g d %fonts)))))
          (match ((int< n 65) (dvi-out! d (int+ %fnt-num-0 (int- n 1))))
                 (#t (do (dvi-out! d %fnt1) (dvi-out! d (int- n 1)))))
          (%s! d %font n)))))

; Character C of the current font, WIDTH wide, set where the reader is.
(def dvi-char!
  (fn (_ d c width)
    (when (int< 127 c) (dvi-out! d %set1))
    (dvi-out! d c)
    (%s! d %h (int+ (%g d %h) width))))

; A rule HEIGHT high and WIDTH wide with its lower left corner where the
; reader is.  With SET? the reader moves right past it (tex.web 624, 633).
(def dvi-rule!
  (fn (_ d set? height width)
    (dvi-out! d (if set? %set-rule %put-rule))
    (dvi-four! d height)
    (dvi-four! d width)
    (when set? (%s! d %h (int+ (%g d %h) width)))))

; The text S for a program that reads the file, where the file's reader is:
; its length in a byte, or in four when it is 256 or more (tex.web 1368).
(def dvi-special!
  (fn (_ d s)
    (def n (str-byte-len s))
    (if (int< n 256) (do (dvi-out! d %xxx1) (dvi-out! d n)) (do (dvi-out! d %xxx4) (dvi-four! d n)))
    ((fn (self i) (when (int< i n) (do (dvi-out! d (char->int (str-byte-ref s i))) (self (int+ i 1))))) 0)))

; --- pages -------------------------------------------------------------------

; A page begins.  COUNTS are the ten numbers it is known by, MAG the
; magnification, and STAMP the comment the preamble carries, which is
; written with it before the first page (tex.web 617, 640).
(def dvi-page!
  (fn (_ d counts mag stamp)
    (when (int= (%g d %pages) 0)
      (do (dvi-out! d %pre)
          (dvi-out! d %id)
          (dvi-four! d 25400000)
          (dvi-four! d 473628672)
          (dvi-four! d mag)
          (dvi-out! d (str-byte-len stamp))
          ((fn (self i)
             (when (int< i (str-byte-len stamp))
               (do (dvi-out! d (char->int (str-byte-ref stamp i))) (self (int+ i 1))))) 0)))
    (def at (dvi-here d))
    (dvi-out! d %bop)
    (List for-each (fn (_ n) (dvi-four! d n)) counts)
    (dvi-four! d (%g d %last-bop))
    (%s! d %last-bop at)
    (%s! d %h 0)
    (%s! d %v 0)
    (%s! d %font 0)))

; It ends.
(def dvi-end-page!
  (fn (_ d)
    (dvi-out! d %eop)
    (%s! d %pages (int+ (%g d %pages) 1))))

; A page of height plus depth V and width H is to be written: the
; postamble says how large the largest was.
(def dvi-size!
  (fn (_ d v h)
    (when (int< (%g d %max-v) v) (%s! d %max-v v))
    (when (int< (%g d %max-h) h) (%s! d %max-h h))))

(def dvi-pages (fn (_ d) (%g d %pages)))

; The postamble, and what is left in the buffer (tex.web 642).  A file
; with no page is no file: nothing is written, and the answer is #f.
(def dvi-finish!
  (fn (_ d mag)
    (match
      ((int= (%g d %pages) 0) #f)
      (#t
        (do (dvi-out! d %post)
            (dvi-four! d (%g d %last-bop))
            (%s! d %last-bop (int- (dvi-here d) 5))
            (dvi-four! d 25400000)
            (dvi-four! d 473628672)
            (dvi-four! d mag)
            (dvi-four! d (%g d %max-v))
            (dvi-four! d (%g d %max-h))
            (dvi-out! d (int/ (%g d %max-push) 256))
            (dvi-out! d (int% (%g d %max-push) 256))
            (dvi-out! d (int% (int/ (%g d %pages) 256) 256))
            (dvi-out! d (int% (%g d %pages) 256))
            (List for-each (fn (_ e) (%font-def! d (first e) (rest e))) (%g d %fonts))
            (dvi-out! d %post-post)
            (dvi-four! d (%g d %last-bop))
            (dvi-out! d %id)
            ; Four to seven bytes of 223, to a multiple of four.
            ((fn (self k) (when (int< 0 k) (do (dvi-out! d 223) (self (int- k 1)))))
             (int+ 4 (int% (int- %buf-size (%g d %ptr)) 4)))
            (when (int= (%g d %limit) %half-buf) ((%g d %sink) (list (%g d %buf) %half-buf %half-buf)))
            (when (int< 0 (%g d %ptr)) ((%g d %sink) (list (%g d %buf) 0 (%g d %ptr))))
            #t)))))

(provide tex/dvi dvi-make dvi-out! dvi-four! dvi-here dvi-synch-h! dvi-synch-v! dvi-prune!
         dvi-push! dvi-pop! dvi-place dvi-place! dvi-font! dvi-char! dvi-rule! dvi-special! dvi-page! dvi-end-page! dvi-size! dvi-pages
         dvi-finish!)
