; tex/glyphs: the Unicode of a glyph's name.
;
; A Type 1 font names each of its characters: fi, Gamma, arrowright.
; (glyph-unicode NAME) answers the characters a reader should take the
; glyph for, as the hexadecimal digits of their UTF-16 code units, four a
; character: "00660069" for fi.  nil for a name that stands for no
; character, as a piece of a larger sign does.
;
; The names here are those the Computer Modern fonts of resources/type1
; use.  Where the Adobe Glyph List (version 2.0, 2002) has the name, the
; value is its, but for these:
;
;   - a ligature is its letters, and an old style figure the figure, since
;     a reader searches for those;
;   - Delta, Omega and mu are the Greek letters, which is what TeX's fonts
;     draw, and not the signs of the same shape;
;   - dotlessj and the pieces of tall brackets have had characters of their
;     own since (Unicode 4.1 and 3.2), so they leave the private use area.
;
; The rest are names TeX's fonts alone use, each given the Unicode
; character of the sign it draws.  A name that ends in a size, as
; parenleftBig or summationdisplay, is the name without it.  A single
; letter names itself.
(module tex/glyphs)

(import tex/vec vref vset!)
(import x/type/dict)
(import x/core/doors int+ int- int/ int% int< int= char->int str-byte-ref str-byte-sub str-byte-len)

; Name and value, by turns.
(def %pairs
  (list
    "acute" "00B4" "ae" "00E6" "AE" "00C6" "aleph" "2135"
    "alpha" "03B1" "ampersand" "0026" "angbracketleft" "27E8" "angbracketright" "27E9"
    "approxequal" "2248" "arrowboth" "2194" "arrowbothv" "2195" "arrowbt" "2193"
    "arrowdblboth" "21D4" "arrowdblbothv" "21D5" "arrowdblbt" "21D3" "arrowdbldown" "21D3"
    "arrowdblleft" "21D0" "arrowdblright" "21D2" "arrowdbltp" "21D1" "arrowdblup" "21D1"
    "arrowdown" "2193" "arrowleft" "2190" "arrowleftbothalf" "21BD" "arrowlefttophalf" "21BC"
    "arrownortheast" "2197" "arrownorthwest" "2196" "arrowright" "2192" "arrowrightbothalf" "21C1"
    "arrowrighttophalf" "21C0" "arrowsoutheast" "2198" "arrowsouthwest" "2199" "arrowtp" "2191"
    "arrowup" "2191" "arrowvertex" "23D0" "arrowvertexdbl" "2016" "asciicircum" "005E"
    "asciitilde" "007E" "asterisk" "002A" "asteriskmath" "2217" "at" "0040"
    "backslash" "005C" "bar" "007C" "bardbl" "2225" "beta" "03B2"
    "braceex" "23AA" "braceleft" "007B" "braceleftbt" "23A9" "braceleftmid" "23A8"
    "bracelefttp" "23A7" "braceright" "007D" "bracerightbt" "23AD" "bracerightmid" "23AC"
    "bracerighttp" "23AB" "bracketleft" "005B" "bracketleftbt" "23A3" "bracketleftex" "23A2"
    "bracketlefttp" "23A1" "bracketright" "005D" "bracketrightbt" "23A6" "bracketrightex" "23A5"
    "bracketrighttp" "23A4" "breve" "02D8" "bullet" "2022" "caron" "02C7"
    "cedilla" "00B8" "ceilingleft" "2308" "ceilingright" "2309" "chi" "03C7"
    "circlecopyrt" "25EF" "circledivide" "2298" "circledot" "2299" "circleminus" "2296"
    "circlemultiply" "2297" "circleplus" "2295" "circumflex" "02C6" "club" "2663"
    "colon" "003A" "comma" "002C" "contintegral" "222E" "coproduct" "2210"
    "dagger" "2020" "daggerdbl" "2021" "delta" "03B4" "Delta" "0394"
    "diamond" "2666" "diamondmath" "22C4" "dieresis" "00A8" "divide" "00F7"
    "dollar" "0024" "dotaccent" "02D9" "dotlessi" "0131" "dotlessj" "0237"
    "eight" "0038" "eightoldstyle" "0038" "element" "2208" "emdash" "2014"
    "emptyset" "2205" "endash" "2013" "epsilon" "03B5" "epsilon1" "03F5"
    "equal" "003D" "equivalence" "2261" "equivasymptotic" "224D" "eta" "03B7"
    "exclam" "0021" "exclamdown" "00A1" "existential" "2203" "ff" "00660066"
    "ffi" "006600660069" "ffl" "00660066006C" "fi" "00660069" "five" "0035"
    "fiveoldstyle" "0035" "fl" "0066006C" "flat" "266D" "floorleft" "230A"
    "floorright" "230B" "follows" "227B" "followsequal" "2AB0" "four" "0034"
    "fouroldstyle" "0034" "gamma" "03B3" "Gamma" "0393" "germandbls" "00DF"
    "grave" "0060" "greater" "003E" "greaterequal" "2265" "greatermuch" "226B"
    "hat" "02C6" "heart" "2665" "hungarumlaut" "02DD" "hyphen" "002D"
    "Ifractur" "2111" "infinity" "221E" "integral" "222B" "intersection" "2229"
    "intersectionsq" "2293" "iota" "03B9" "kappa" "03BA" "lambda" "03BB"
    "Lambda" "039B" "latticetop" "22A4" "less" "003C" "lessequal" "2264"
    "lessmuch" "226A" "logicaland" "2227" "logicalnot" "00AC" "logicalor" "2228"
    "lscript" "2113" "macron" "00AF" "minus" "2212" "minusplus" "2213"
    "mu" "03BC" "multiply" "00D7" "nabla" "2207" "natural" "266E"
    "nbspace" "00A0" "negationslash" "0338" "nine" "0039" "nineoldstyle" "0039"
    "nu" "03BD" "numbersign" "0023" "oe" "0153" "OE" "0152"
    "omega" "03C9" "Omega" "03A9" "one" "0031" "oneoldstyle" "0031"
    "openbullet" "25E6" "oslash" "00F8" "Oslash" "00D8" "owner" "220B"
    "paragraph" "00B6" "parenleft" "0028" "parenleftbt" "239D" "parenleftex" "239C"
    "parenlefttp" "239B" "parenright" "0029" "parenrightbt" "23A0" "parenrightex" "239F"
    "parenrighttp" "239E" "partialdiff" "2202" "percent" "0025" "period" "002E"
    "periodcentered" "00B7" "perpendicular" "22A5" "phi" "03C6" "Phi" "03A6"
    "phi1" "03D5" "pi" "03C0" "Pi" "03A0" "pi1" "03D6"
    "plus" "002B" "plusminus" "00B1" "precedes" "227A" "precedesequal" "2AAF"
    "prime" "2032" "product" "220F" "propersubset" "2282" "propersuperset" "2283"
    "proportional" "221D" "psi" "03C8" "Psi" "03A8" "question" "003F"
    "questiondown" "00BF" "quotedbl" "0022" "quotedblleft" "201C" "quotedblright" "201D"
    "quoteleft" "2018" "quoteright" "2019" "quotesingle" "0027" "radical" "221A"
    "radicalbt" "23B7" "reflexsubset" "2286" "reflexsuperset" "2287" "Rfractur" "211C"
    "rho" "03C1" "rho1" "03F1" "ring" "02DA" "section" "00A7"
    "semicolon" "003B" "seven" "0037" "sevenoldstyle" "0037" "sfthyphen" "00AD"
    "sharp" "266F" "sigma" "03C3" "Sigma" "03A3" "sigma1" "03C2"
    "similar" "223C" "similarequal" "2243" "six" "0036" "sixoldstyle" "0036"
    "slash" "002F" "slurabove" "2322" "slurbelow" "2323" "space" "0020"
    "spade" "2660" "star" "22C6" "sterling" "00A3" "subsetsqequal" "2291"
    "summation" "2211" "supersetsqequal" "2292" "tau" "03C4" "theta" "03B8"
    "Theta" "0398" "theta1" "03D1" "three" "0033" "threeoldstyle" "0033"
    "tie" "2040" "tilde" "02DC" "triangle" "25B3" "triangleinv" "25BD"
    "triangleleft" "25C1" "triangleright" "25B7" "turnstileleft" "22A2" "turnstileright" "22A3"
    "two" "0032" "twooldstyle" "0032" "underscore" "005F" "union" "222A"
    "unionmulti" "228E" "unionsq" "2294" "universal" "2200" "upsilon" "03C5"
    "Upsilon" "03A5" "vector" "20D7" "vextenddouble" "2016" "vextendsingle" "007C"
    "visiblespace" "2423" "weierstrass" "2118" "wreathproduct" "2240" "xi" "03BE"
    "Xi" "039E" "zero" "0030" "zerooldstyle" "0030" "zeta" "03B6"
    ))

; The endings that say a size, the longer before the shorter they end in.
(def %sizes (list "bigg" "Bigg" "big" "Big" "display" "text" "widest" "wider" "wide"))

; The table, made of %pairs when it is first asked.
(def %held (Vector of ()))
(def %table
  (fn (_)
    (when (null? (vref 0 %held))
      ((fn (_ d)
         ((fn (each l) (unless (null? l) (do (d set! (first l) (first (rest l))) (each (rest (rest l)))))) %pairs)
         (vset! 0 d %held))
       (Dict make 512)))
    (vref 0 %held)))

(def %digit (fn (_ n) (str-byte-sub "0123456789ABCDEF" n 1)))

; NAME without the size it ends in, or nil when it ends in none.
(def %unsized
  (fn (_ name)
    ((fn (_ n)
       ((fn (self l)
          (if (null? l) ()
              ((fn (_ k)
                 (if (if (int< k n) (str=? (first l) (str-byte-sub name (int- n k) k)) #f)
                     (str-byte-sub name 0 (int- n k))
                     (self (rest l))))
               (str-byte-len (first l)))))
        %sizes))
     (str-byte-len name))))

(def %letter?
  (fn (_ c) (if (if (int< 64 c) (int< c 91) #f) #t (if (int< 96 c) (int< c 123) #f))))

(def %known
  (fn (_ name)
    (if (if (int= 1 (str-byte-len name)) (%letter? (char->int (str-byte-ref name 0))) #f)
        ((fn (_ c) (Str8 append "00" (%digit (int/ c 16)) (%digit (int% c 16)))) (char->int (str-byte-ref name 0)))
        ((%table) get name))))

(def glyph-unicode
  (fn (_ name)
    ((fn (_ got)
       (if (null? got)
           ((fn (_ base) (if (null? base) () (%known base))) (%unsized name))
           got))
     (%known name))))

(provide tex/glyphs glyph-unicode)
