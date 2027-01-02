; tex/colour: the colour a \special asks for.
;
; The words are those dvips reads:
;
;   color push COLOUR   what follows is COLOUR, until the pop
;   color pop           the colour before the push again
;   color COLOUR        COLOUR from here on, with no pop to come
;
; and COLOUR is gray N, rgb N N N, cmyk N N N N, hsb N N N, each N from 0
; to 1, or one of the 68 names dvips has, which are mixtures of its four
; inks.  The names are told apart by case, as dvips tells them.
;
; (special-colour WORDS) is nil when WORDS say nothing of colour, and else
; (VERB . OPERATOR): VERB is push, pop or set, and OPERATOR the text that
; fills in that colour in a PDF file, nil for a pop and for a colour that
; is none of these.
(module tex/colour)

(import tex/vec vref vset!)
(import x/type/dict)
(import x/core/doors int+ int- int* int/ int% int< int= char->int str-byte-ref str-byte-sub str-byte-len)

; Name and inks, by turns: cyan, magenta, yellow and black.
(def %pairs
  (list
    "GreenYellow" "0.15 0 0.69 0" "Yellow" "0 0 1 0" "Goldenrod" "0 0.10 0.84 0"
    "Dandelion" "0 0.29 0.84 0" "Apricot" "0 0.32 0.52 0" "Peach" "0 0.50 0.70 0"
    "Melon" "0 0.46 0.50 0" "YellowOrange" "0 0.42 1 0" "Orange" "0 0.61 0.87 0"
    "BurntOrange" "0 0.51 1 0" "Bittersweet" "0 0.75 1 0.24" "RedOrange" "0 0.77 0.87 0"
    "Mahogany" "0 0.85 0.87 0.35" "Maroon" "0 0.87 0.68 0.32" "BrickRed" "0 0.89 0.94 0.28"
    "Red" "0 1 1 0" "OrangeRed" "0 1 0.50 0" "RubineRed" "0 1 0.13 0"
    "WildStrawberry" "0 0.96 0.39 0" "Salmon" "0 0.53 0.38 0" "CarnationPink" "0 0.63 0 0"
    "Magenta" "0 1 0 0" "VioletRed" "0 0.81 0 0" "Rhodamine" "0 0.82 0 0"
    "Mulberry" "0.34 0.90 0 0.02" "RedViolet" "0.07 0.90 0 0.34" "Fuchsia" "0.47 0.91 0 0.08"
    "Lavender" "0 0.48 0 0" "Thistle" "0.12 0.59 0 0" "Orchid" "0.32 0.64 0 0"
    "DarkOrchid" "0.40 0.80 0.20 0" "Purple" "0.45 0.86 0 0" "Plum" "0.50 1 0 0"
    "Violet" "0.79 0.88 0 0" "RoyalPurple" "0.75 0.90 0 0" "BlueViolet" "0.86 0.91 0 0.04"
    "Periwinkle" "0.57 0.55 0 0" "CadetBlue" "0.62 0.57 0.23 0" "CornflowerBlue" "0.65 0.13 0 0"
    "MidnightBlue" "0.98 0.13 0 0.43" "NavyBlue" "0.94 0.54 0 0" "RoyalBlue" "1 0.50 0 0"
    "Blue" "1 1 0 0" "Cerulean" "0.94 0.11 0 0" "Cyan" "1 0 0 0"
    "ProcessBlue" "0.96 0 0 0" "SkyBlue" "0.62 0 0.12 0" "Turquoise" "0.85 0 0.20 0"
    "TealBlue" "0.86 0 0.34 0.02" "Aquamarine" "0.82 0 0.30 0" "BlueGreen" "0.85 0 0.33 0"
    "Emerald" "1 0 0.50 0" "JungleGreen" "0.99 0 0.52 0" "SeaGreen" "0.69 0 0.50 0"
    "Green" "1 0 1 0" "ForestGreen" "0.91 0 0.88 0.12" "PineGreen" "0.92 0 0.59 0.25"
    "LimeGreen" "0.50 0 1 0" "YellowGreen" "0.44 0 0.74 0" "SpringGreen" "0.26 0 0.76 0"
    "OliveGreen" "0.64 0 0.95 0.40" "RawSienna" "0 0.72 1 0.45" "Sepia" "0 0.83 1 0.70"
    "Brown" "0 0.81 1 0.60" "Tan" "0.14 0.42 0.56 0" "Gray" "0 0 0 0.50"
    "Black" "0 0 0 1" "White" "0 0 0 0"
    ))

; The table, made of %pairs when it is first asked.
(def %held (Vector of ()))
(def %table
  (fn (_)
    (when (null? (vref 0 %held))
      ((fn (_ d)
         ((fn (each l) (unless (null? l) (do (d set! (first l) (first (rest l))) (each (rest (rest l)))))) %pairs)
         (vset! 0 d %held))
       (Dict make 256)))
    (vref 0 %held)))

; The words of S, which are parted by spaces.
(def %words
  (fn (_ s)
    (def n (str-byte-len s))
    (def space? (fn (_ i) (int= 32 (char->int (str-byte-ref s i)))))
    ; FROM is where the word being read began, or nil between words.
    ((fn (self i from out)
       (def out-with (fn (_) (if (null? from) out (pair (str-byte-sub s from (int- i from)) out))))
       (match ((not (int< i n)) (List reverse (out-with)))
              ((space? i) (self (int+ i 1) () (out-with)))
              (#t (self (int+ i 1) (if (null? from) i from) out))))
     0 () ())))

; The number S in millionths, or nil when it is not one from 0 to 1.
(def %one 1000000)
(def %millionths
  (fn (_ s)
    (def n (str-byte-len s))
    ; PLACE is nil before the point, and after it what the next digit
    ; is worth.
    ((fn (self i value place digits?)
       (if (not (int< i n))
           (if (if digits? (not (int< %one value)) #f) value ())
           ((fn (_ c)
              (match
                ((int= c 46) (if (null? place) (self (int+ i 1) value (int/ %one 10) digits?) ()))
                ((if (int< c 48) #t (int< 57 c)) ())
                ((not (null? place)) (self (int+ i 1) (int+ value (int* (int- c 48) place)) (int/ place 10) #t))
                ((int< %one value) ())
                (#t (self (int+ i 1) (int+ (int* value 10) (int* (int- c 48) %one)) () #t))))
            (char->int (str-byte-ref s i)))))
     0 0 () #f)))

; N millionths as a number of at most six places.
(def %decimal
  (fn (_ n)
    (if (int= n 0) "0"
        (if (int= n %one) "1"
            ; Digits are left off the end while they are noughts; PLACES is
            ; how many there are to write.
            ((fn (self n places)
               (if (int= 0 (int% n 10)) (self (int/ n 10) (int- places 1))
                   ((fn (fill s) (if (int< (str-byte-len s) places) (fill (Str8 append "0" s)) (Str8 append "0." s)))
                    (Str8 str n))))
             n 6)))))

; Hue, saturation and brightness as red, green and blue, which is all a PDF
; file has of them.
(def %hsb
  (fn (_ h s b)
    (def sixth (int/ (int* h 6) %one))
    (def over (int% (int* h 6) %one))
    ; B less the part S of it.
    (def less (fn (_ s) (int/ (int* b (int- %one s)) %one)))
    (def low (less s))
    (def falling (less (int/ (int* s over) %one)))
    (def rising (less (int/ (int* s (int- %one over)) %one)))
    (match ((int= sixth 1) (list falling b low))
           ((int= sixth 2) (list low b rising))
           ((int= sixth 3) (list low falling b))
           ((int= sixth 4) (list rising low b))
           ((int= sixth 5) (list b low falling))
           (#t (list b rising low)))))

; The operator that fills in the colour the words L name, or nil.
(def %operator
  (fn (_ l)
    (def write (fn (_ numbers op) (Str8 append (Str8 join " " (List map %decimal numbers)) op)))
    ; The COUNT numbers after the first word, or nil.
    (def numbers
      (fn (_ count)
        ((fn (self l k out)
           (if (null? l) (if (int= k count) (List reverse out) ())
               ((fn (_ n) (if (null? n) () (self (rest l) (int+ k 1) (pair n out)))) (%millionths (first l)))))
         (rest l) 0 ())))
    (def model
      (fn (_ count op)
        ((fn (_ got) (if (null? got) () (write got op))) (numbers count))))
    (match
      ((null? l) ())
      ((str=? (first l) "gray") (model 1 " g"))
      ((str=? (first l) "rgb") (model 3 " rg"))
      ((str=? (first l) "cmyk") (model 4 " k"))
      ((str=? (first l) "hsb")
        ((fn (_ got) (if (null? got) () (write (%hsb (first got) (first (rest got)) (first (rest (rest got)))) " rg")))
         (numbers 3)))
      ((not (null? (rest l))) ())
      (#t ((fn (_ inks) (if (null? inks) () (Str8 append inks " k"))) ((%table) get (first l)))))))

(def special-colour
  (fn (_ words)
    ((fn (_ l)
       (match
         ((null? l) ())
         ((not (str=? (first l) "color")) ())
         ((null? (rest l)) ())
         ((str=? (first (rest l)) "push") (pair (lit push) (%operator (rest (rest l)))))
         ((str=? (first (rest l)) "pop") (pair (lit pop) ()))
         (#t (pair (lit set) (%operator (rest l))))))
     (%words words))))

(provide tex/colour special-colour)
