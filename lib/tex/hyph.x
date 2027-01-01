; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/hyph.x -- the words of a paragraph hyphenated
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
; When a paragraph cannot be broken well as it stands, TeX looks for the
; places its words may break and puts a discretionary at each (tex.web
; parts 40 to 43).  Where a word may break is Liang's method, which the
; library hyphen/liang has; what is here is TeX's side of it: which nodes
; of a paragraph are a word, and the word made again with its
; discretionaries.
;
; A word is looked for after each glue of the paragraph.  Characters that
; are not letters, those with no \lccode, are passed over, and the word
; begins with the first letter; it is the letters that follow in that
; letter's font, with the ligatures and kerns the font put between them,
; and what follows it must be glue, a penalty or a kern that was asked
; for.  A word whose first letter is a capital is hyphenated when \uchyph
; is positive.
;
; The word is made again from its characters, because where it breaks the
; font's ligatures and kerns are not what they were: "difficult" has an
; "ffi" that a break after "dif" takes apart.  A discretionary is what to
; set before the break, what after it, and what when there is no break.
; Of the ligature steps only the plain one, two characters become one, is
; here, and no font's boundary character.
;
; The patterns and exceptions are kept for each \language, in tables of
; the library's.
(module tex/hyph)

(import x/type/dict)
(import tex/vec vref vset!)
(import tex/state
  t-font-ints code-of t-hyph i-uc-hyph i-language t-fonts tx tx! tex-missing int-par)
(import tex/tfm tfm-char? tfm-lig-kern)
(import tex/box n-char n-special n-ligature n-kern n-glue n-penalty node-kind char-node ligature-node
        kern-node disc-node)
(import hyphen/liang hyphen-make hyphen-pattern! hyphen-exception! hyphen-word)
(import x/core/doors int+ int- int< int=)

; The most letters a word or a pattern has (tex.web 892).
(def %most 63)
; What stands for no character (tex.web 549).
(def %none 256)

; What is kept: (TABLES READY?), a table of the library's for each
; language that has patterns or exceptions, and whether a paragraph has
; yet been hyphenated.
(def %kept
  (fn (_ t)
    (when (null? (tx t t-hyph)) (tx! t t-hyph (Vector of (Dict make) #f)))
    (tx t t-hyph)))
(def %table
  (fn (_ t language)
    ((fn (_ tables)
       ((fn (_ had) (if (null? had) ((fn (_ made) (tables set! language made) made) (hyphen-make)) had))
        (tables get language)))
     (vref 0 (%kept t)))))

; Once a paragraph has been hyphenated TeX takes no more patterns
; (tex.web 1252).
(def hyph-ready? (fn (_ t) (vref 1 (%kept t))))

; The language patterns and exceptions are for, and a paragraph is
; hyphenated in: \language, or 0 when that is not from 1 to 255 (tex.web
; 934).
(def hyph-language
  (fn (_ t) ((fn (_ l) (if (if (int< 0 l) (int< l 256) #f) l 0)) (int-par t i-language))))

; A pattern of LANGUAGE: CODES its letters, 0 for the edge of a word, and
; DIGITS one more of them than of letters.  A digit outside the edge of a
; word is nothing (tex.web 963).  #f when the language had the pattern.
(def hyph-pattern!
  (fn (_ t language codes digits)
    (def first-edge? (int= 0 (first codes)))
    (def last-edge? ((fn (self l) (if (null? (rest l)) (int= 0 (first l)) (self (rest l)))) codes))
    (hyphen-pattern! (%table t language) codes
      ((fn (self l first?)
         (match ((null? (rest l)) (list (if last-edge? 0 (first l))))
                (#t (pair (if (if first? first-edge? #f) 0 (first l)) (self (rest l) #f)))))
       digits #t))))

; An exception of LANGUAGE: the word CODES breaks at PLACES, each the
; number of letters before it, and nowhere else.
(def hyph-exception! (fn (_ t language codes places) (hyphen-exception! (%table t language) codes places)))

(def %lc (fn (_ t c) (code-of t (lit lc) c)))
(def %length (fn (_ l) ((fn (self l k) (if (null? l) k (self (rest l) (int+ k 1)))) l 0)))

; The word that begins after node AT of V, of N nodes: nil when there is
; none to hyphenate, or (FROM TO FONT HYPHEN BEFORE LETTERS AFTER).  Nodes
; FROM to TO are to be made again: the word, and with it the node before
; when that is a character or ligature of the word's font, which is then
; BEFORE.  LETTERS are the word's characters, AFTER the character that
; follows it in its font, or %none (tex.web 894-899).
(def %word
  (fn (_ t v n at left right)
    (def kind (fn (_ s) (node-kind (vref s v))))
    (def implicit-kern? (fn (_ s) (if (int= (kind s) n-kern) (int= 0 (vref 2 (vref s v))) #f)))
    (def uc-hyph (int-par t i-uc-hyph))
    ; The first letter: its place, or nil.
    (def head
      ((fn (self s)
         (if (int< s n)
             ((fn (_ c)
                (match ((null? c) ())
                       ((int= c %none) (self (int+ s 1)))
                       ((int= 0 (%lc t c)) (self (int+ s 1)))
                       ((if (int= (%lc t c) c) #t (int< 0 uc-hyph)) s)
                       (#t ())))
              (match ((int= (kind s) n-char) (vref 2 (vref s v)))
                     ((int= (kind s) n-ligature) (first (vref 3 (vref s v))))
                     ((implicit-kern? s) %none)
                     ((int= (kind s) n-special) %none)
                     (#t ())))
             ()))
       (int+ at 1)))
    (if (null? head) ()
        ((fn (_ font)
           (def hyphen (vref 0 ((tx t t-font-ints) get font)))
           (def letters? (fn (self l) (if (null? l) #t (if (int= 0 (%lc t (first l))) #f (self (rest l))))))
           ; The letters gathered, most recent first: (END LETTERS COUNT
           ; AFTER), END the place after the word's last node.
           (def gathered
             ((fn (self s end letters count after)
                (def done (fn (_ after) (list end letters count after)))
                (match
                  ((not (int< s n)) (done after))
                  ((int= (kind s) n-char)
                    ((fn (_ c)
                       (match ((not (int= (vref 1 (vref s v)) font)) (done after))
                              ((int= 0 (%lc t c)) (done c))
                              ((int= count %most) (done c))
                              (#t (self (int+ s 1) (int+ s 1) (pair c letters) (int+ count 1) %none))))
                     (vref 2 (vref s v))))
                  ((int= (kind s) n-ligature)
                    ((fn (_ chars)
                       (match ((not (int= (vref 1 (vref s v)) font)) (done after))
                              ((not (letters? chars)) (done (first chars)))
                              ((int< %most (int+ count (%length chars))) (done (first chars)))
                              (#t (self (int+ s 1) (int+ s 1) (List append (List reverse chars) letters)
                                        (int+ count (%length chars)) %none))))
                     (vref 3 (vref s v))))
                  ((implicit-kern? s) (self (int+ s 1) (int+ s 1) letters count %none))
                  (#t (done after))))
              head head () 0 %none))
           (def end (first gathered))
           (def count (first (rest (rest gathered))))
           ; What follows the word lets it be hyphenated.
           (def follows?
             (fn (self s)
               (match ((not (int< s n)) #t)
                      ((int= (kind s) n-char) (self (int+ s 1)))
                      ((int= (kind s) n-ligature) (self (int+ s 1)))
                      ((int= (kind s) n-kern) (if (implicit-kern? s) (self (int+ s 1)) #t))
                      ((int= (kind s) n-glue) #t)
                      ((int= (kind s) n-penalty) #t)
                      ((if (int< 2 (kind s)) (if (int< (kind s) 6) #t (int= (kind s) n-special)) #f) #t)
                      (#t #f))))
           (match ((if (int< hyphen 0) #t (int< 255 hyphen)) ())
                  ((int< count (int+ left right)) ())
                  ((not (follows? end)) ())
                  (#t
                    ((fn (_ before)
                       (Vector of (if (null? before) head (int- head 1)) (int- end 1) font hyphen before
                             (List reverse (first (rest gathered))) (first (rest (rest (rest gathered))))))
                     ; The node before the word, when it is of the word's font.
                     ((fn (_ node)
                        (if (if (if (int= (node-kind node) n-char) #t (int= (node-kind node) n-ligature))
                                (int= (vref 1 node) font) #f)
                            node ()))
                      (vref (int- head 1) v))))))
         (vref 1 (vref head v))))))

; The nodes of a word made again with a discretionary at each of PLACES
; (tex.web 903-918).  LETTERS are its characters in FONT, BEFORE the
; character or ligature node ahead of it that is made again with it, or
; nil; AFTER is the character that follows the word, or %none.
(def %reconstitute
  (fn (_ t font hyphen before letters after places)
    (def metrics ((tx t t-fonts) get font))
    (def count (%length letters))
    ; The characters, from 1; 0 is the character of BEFORE.
    (def hu (Vector make (int+ count 2) %none))
    ((fn (self l k) (unless (null? l) (do (vset! k (first l) hu) (self (rest l) (int+ k 1))))) letters 1)
    (unless (null? before) (vset! 0 (vref 2 before) hu))
    ; Whether the word may break after each character.
    (def hyf (Vector make (int+ count 2) #f))
    ((fn (self l) (unless (null? l) (do (vset! (first l) #t hyf) (self (rest l))))) places)
    (def program
      (fn (_ l r)
        (if (if (int< r %none) (tfm-char? metrics r) #f) (tfm-lig-kern metrics l r) ())))

    ; One character or ligature that begins with character J, and the kern
    ; after it, from the characters up to N, the character AFTER following
    ; them: (LAST NODES PASSED), LAST the last character taken in and
    ; PASSED the first place a break may be that the font's program
    ; reached across, or 0.  HCHAR is the hyphen while such a place is
    ; still looked for, else %none (tex.web 905-911).
    (def some
      (fn (_ j n after hchar)
        (def wrap
          (fn (_ j l chars lig? passed kern)
            (list j
                  (pair (if lig? (ligature-node font l (List reverse chars)) (char-node font l))
                        (if (int= kern 0) () (list (kern-node kern))))
                  passed)))
        (def step
          (fn (self j l chars lig? hchar passed hyphen-first?)
            (def r (if (int< j n) (vref (int+ j 1) hu) after))
            (def rh (if (if hyphen-first? (vref j hyf) #f) hchar %none))
            (match
              ((int< rh %none)
                (if (null? (program l rh)) (self j l chars lig? hchar passed #f)
                    (self j l chars lig? %none j #f)))
              (#t
                ((fn (_ found)
                   (if (null? found) (wrap j l chars lig? passed 0)
                       ((fn (_ crossed?)
                          ((fn (_ hchar passed)
                             (match
                               ((eq? (first found) (lit kern)) (wrap j l chars lig? passed (rest found)))
                               ((if (int= (first (rest found)) 0) (int< j n) #f)
                                 (self (int+ j 1) (rest (rest found)) (pair r chars) #t hchar passed #t))
                               (#t (tex-missing t "every kind of ligature step"))))
                           (if crossed? %none hchar) (if crossed? j passed)))
                        (if (int< hchar %none) (vref j hyf) #f))))
                 (program l r))))))
        (match
          ((int= (vref j hu) %none) (list j () 0))
          ((if (int= j 0) (int= (node-kind before) n-ligature) #f)
            (step j (vref 0 hu) (List reverse (vref 3 before)) #t hchar 0 #t))
          (#t (step j (vref j hu) (list (vref j hu)) #f hchar 0 #t)))))

    (def has-hyphen? (tfm-char? metrics hyphen))
    ; The characters from L to I and the hyphen, what is set before a
    ; break after character I (tex.web 915).
    (def pre-break
      (fn (_ l i)
        ((fn (_ last kept)
           (when has-hyphen? (vset! last hyphen hu))
           ((fn (_ nodes) (when has-hyphen? (vset! last kept hu)) nodes)
            ((fn (self l nodes)
               (if (int< last l) nodes
                   ((fn (_ got) (self (int+ (first got) 1) (List append nodes (first (rest got)))))
                    (some l last %none %none))))
             l ())))
         (if has-hyphen? (int+ i 1) i) (vref (int+ i 1) hu))))
    ; A discretionary for a break after character I: the characters from L
    ; make what is before the break, and MAJOR, which runs to character J
    ; less one, is what is set unbroken.  What is after the break is made
    ; from character I on until it and what is unbroken end at the same
    ; character (tex.web 914, 916-917).  (J . NODE).
    (def discretionary
      (fn (_ l i j major)
        (vset! i #f hyf)
        (def pre (pre-break l i))
        ((fn (self l j post major)
           (match
             ((int< l j)
               ((fn (_ got) (self (int+ (first got) 1) j (List append post (first (rest got))) major))
                (some l count after %none)))
             ((int< j l)
               ((fn (_ got) (self l (int+ (first got) 1) post (List append major (first (rest got)))))
                (some j count after %none)))
             (#t (pair j (disc-node pre post major)))))
         (int+ i 1) j () major)))

    ; The word, most recent node first (tex.web 913).
    ((fn (self j out)
       (if (int< count j) (List reverse out)
           ((fn (_ got)
              ((fn (_ next nodes passed)
                 ; The discretionaries that follow one another.
                 (def more
                   (fn (more l i j major out)
                     ((fn (_ made)
                        (if (vref (int- (first made) 1) hyf)
                            (more (first made) (int- (first made) 1) (first made) () (pair (rest made) out))
                            (self (first made) (pair (rest made) out))))
                      (discretionary l i j major))))
                 (match
                   ((int< 0 passed) (more j passed next nodes out))
                   ((vref (int- next 1) hyf) (more next (int- next 1) next () (List append (List reverse nodes) out)))
                   (#t (self next (List append (List reverse nodes) out)))))
               (int+ (first got) 1) (first (rest got)) (first (rest (rest got)))))
            (some j count after hyphen))))
     (if (null? before) 1 0) ())))

; The paragraph NODES, first node first, with the words that may break
; hyphenated: each word's nodes give way to the word made again.  The
; language and the fewest letters before and after a break are the
; paragraph's (tex.web 891).
(def hyphenate
  (fn (_ t nodes language left right)
    (vset! 1 #t (%kept t))
    ((fn (_ table)
       (if (null? table) nodes
           ((fn (_ n)
              (def v (Vector make n ()))
              ((fn (self l k) (unless (null? l) (do (vset! k (first l) v) (self (rest l) (int+ k 1))))) nodes 0)
              ; No word is looked for at glue inside a formula.
              (def formula (Vector of #f))
              ((fn (self i out)
                 (match
                   ((not (int< i n)) (List reverse out))
                   ((not (int= (node-kind (vref i v)) n-glue))
                     (do (when (int= (node-kind (vref i v)) 9) (vset! 0 (int= 0 (vref 2 (vref i v))) formula))
                         (self (int+ i 1) (pair (vref i v) out))))
                   ((vref 0 formula) (self (int+ i 1) (pair (vref i v) out)))
                   (#t
                     ((fn (_ word)
                        ((fn (_ places)
                           (if (null? places) (self (int+ i 1) (pair (vref i v) out))
                               ; The nodes up to the word, and the word.
                               ((fn (_ from to)
                                  (self (int+ to 1)
                                        (List append
                                          (List reverse
                                            (%reconstitute t (vref 2 word) (vref 3 word)
                                              (vref 4 word) (vref 5 word)
                                              (vref 6 word) places))
                                          ((fn (fill k out) (if (int< k from) (fill (int+ k 1) (pair (vref k v) out)) out))
                                           i out))))
                                (vref 0 word) (vref 1 word))))
                         (if (null? word) ()
                             (hyphen-word table (List map (fn (_ c) (%lc t c)) (vref 5 word)) left right))))
                      (%word t v n i left right)))))
               0 ()))
            (%length nodes))))
     ((vref 0 (%kept t)) get language))))

(provide tex/hyph hyph-ready? hyph-language hyph-pattern! hyph-exception! hyphenate)
