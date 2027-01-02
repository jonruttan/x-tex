; tex/link: the link a \special makes.
;
; The words are those of HyperTeX, which dvips and dvipdfmx read: html:
; and a tag of HTML.
;
;   html:<a href="URL">    what follows, until the </a>, is a link to URL
;   html:<a href="#NAME">  a link to the place NAME in the same file
;   html:<a name="NAME">   the place NAME is here
;   html:</a>              the end of the last of these that is open
;
; (special-link WORDS) is nil when WORDS are none of these, (close) for the
; end tag, and else (open HREF NAME), each a string or nil.  The tag is read
; by x-lang's own reader of HTML, so its names are in any case, a value is
; in either quote or none, and &amp; is an ampersand.  That reader is loaded
; by the first link, and a file without one does without it.
;
; (link-uri URL) is URL as the text of a PDF string.
(module tex/link)

(import x/core/doors int+ int- int/ int% int< int= char->int str-byte-ref str-byte-sub str-byte-len)

(def %a-tag
  (fn (_ text)
    (import x/codec/html Html)
    (import x/codec/dom Dom)
    ((fn (_ found)
       (if (null? found) ()
           (list (lit open) (Dom attr "href" (first found)) (Dom attr "name" (first found)))))
     (Dom by-tag "a" (Html tree text)))))

(def special-link
  (fn (_ words)
    (def n (str-byte-len words))
    (match
      ((int< n 5) ())
      ((not (str=? "html:" (str-byte-sub words 0 5))) ())
      (#t
        ((fn (_ tag)
           (match ((str=? (Str8 downcase tag) "</a>") (list (lit close)))
                  (#t (%a-tag tag))))
         (str-byte-sub words 5 (int- n 5)))))))

(def %digit (fn (_ n) (str-byte-sub "0123456789ABCDEF" n 1)))

; A URL is ASCII with no space in it, so any other byte is written as its
; %XX; and a PDF string has its brackets and its \ after a \.
(def link-uri
  (fn (_ url)
    (def n (str-byte-len url))
    (Str8 join ""
      ((fn (self i)
         (if (not (int< i n)) ()
             ((fn (_ c)
                (pair
                  (match ((if (int< c 33) #t (int< 126 c)) (Str8 append "%" (%digit (int/ c 16)) (%digit (int% c 16))))
                         ((if (int= c 40) #t (if (int= c 41) #t (int= c 92))) (Str8 append "\\" (str-byte-sub url i 1)))
                         (#t (str-byte-sub url i 1)))
                  (self (int+ i 1))))
              (char->int (str-byte-ref url i)))))
       0))))

(provide tex/link special-link link-uri)
