; # x-tex -- Knuth's TeX on x-lang
;
; ## lib/tex/cli.x -- the command line
;
; @author [Jon Ruttan](jonruttan@gmail.com)
; @copyright 2026 Jon Ruttan
; @license MIT No Attribution (MIT-0)
;
;   x -l tex -- FILE          FILE.tex set, and its pages written to FILE.dvi
;   x -l tex -- --pdf FILE    and to FILE.pdf in its place
;   x -l tex -- --pdf --paper a4 FILE    and on A4 paper, not US Letter
;
; The run is IniTeX's: it starts with TeX's primitives and no format, as
; `tex -ini` does.  The DVI file is written here, under the input's name,
; when a page is shipped.  A font's metrics are looked for beside the
; input, then here, then among those the bundle carries.  A PDF file is
; made from the DVI file (tex/pdf), with the outlines of the fonts the
; bundle carries.

(module tex/cli)

(import x/sys/posix)
(import x/sys/file)
(import x/sys/opts)
(import x/sys/date)
(import x/sys/bundle)
(import x/codec/bytes)
(import tex/mouth line-source string-source input-file! line-number input-close!)
(import tex/build tex-new tex-run!)
(import tex/pdf pdf-of-dvi pdf-paper pdf-papers)
(import tex/vec vref vset!)
(import x/core/doors int+ int= int< char->int str-byte-ref str-byte-len str-byte-sub)

(def tex-version "0.1.0")

(def tex-options
  (Opts declare "x -l tex --" "[OPTIONS] FILE"
    "Set FILE with TeX and write its pages to a DVI file of the same name here.\nFILE is given .tex when it has no ending.  The run starts with TeX's primitives and no format, as tex -ini does.\nWith --pdf the pages are written to a PDF file in place of the DVI file, on US Letter paper or the one --paper names."
    (list (Opts flag "-p" "--pdf" "Write a PDF file, not a DVI file")
          (Opts arg "-P" "--paper" "SIZE" (Str8 append "The PDF file's paper: " (Str8 join ", " pdf-papers)))
          (Opts flag "-V" "--version" "Print the version and exit")
          (Opts flag "-h" "--help" "Print this help and exit"))
    (pair (lit help) #f)))

(def %say (fn (_ fd text) (Sys fd-write fd text)))

(def %file? (fn (_ path) (eq? (guard (e ()) (File type path)) (lit file))))

; PATH's folder with its last solidus, "" for a bare name; its name less
; the folder; and that less its ending.
(def %folder
  (fn (_ path)
    ((fn (_ parts) (if (null? (rest parts)) "" (Str8 append (Str8 join "/" (List init parts)) "/")))
     (Str8 split "/" path))))
(def %leaf (fn (_ path) (List last (Str8 split "/" path))))
(def %stem
  (fn (_ leaf)
    ((fn (_ parts) (if (null? (rest parts)) leaf (Str8 join "." (List init parts)))) (Str8 split "." leaf))))

; The function that answers a font's file from its name: the file NAME
; with ENDING in the first of FOLDERS that has it, or nil.
(def %finder
  (fn (_ folders ending)
    (fn (_ name)
      ((fn (self l)
         (match ((null? l) ())
                ((%file? (Str8 append (first l) name ending)) (Bytes of-file (Str8 append (first l) name ending)))
                (#t (self (rest l)))))
       folders))))

; The function that answers a font's TFM bytes from its name, looked
; for in FOLDERS.
(def tex-font-finder (fn (_ folders) (%finder folders ".tfm")))

; And the one that answers its Type 1 file: beside FOLDERS' metric
; files, or among the outlines the bundle carries.
(def tex-outline-finder
  (fn (_ folders)
    (%finder ((fn (_ root) (List append folders (if (null? root) () (list (Str8 append root "/resources/type1/")))))
              (guard (e ()) (Bundle root "tex")))
             ".pfb")))

; The folders a font is looked for in after FOLDERS: here, then the
; bundle's own.
(def %with-fonts
  (fn (_ folders)
    ((fn (_ root) (List append folders (list "") (if (null? root) () (list (Str8 append root "/resources/tfm/")))))
     (guard (e ()) (Bundle root "tex")))))

; The folders a font is looked for in, for the input at PATH.
(def %font-folders (fn (_ path) (%with-fonts (list (%folder path)))))

; The function that opens a file to \input by its path: the file there
; in the first of FOLDERS that has it, as (SOURCE . CLOSE), or nil.  A
; path from the root is looked for only where it says.
(def tex-input-opener
  (fn (_ folders)
    (fn (_ path)
      ((fn (self l)
         (match
           ((null? l) ())
           ((%file? (Str8 append (first l) path))
             ((fn (_ fd) (if (< fd 0) (self (rest l)) (pair (line-source fd) (fn (_) (File close fd)))))
              (File open (Str8 append (first l) path) (lit rdonly))))
           (#t (self (rest l)))))
       (if (if (int< 0 (str-byte-len path)) (int= 47 (char->int (str-byte-ref path 0))) #f) (list "") folders)))))

; The folders a file to \input is looked for in after FOLDERS: the
; bundle's own, where plain.tex is.
(def %with-inputs
  (fn (_ folders)
    ((fn (_ root) (List append folders (if (null? root) () (list (Str8 append root "/resources/tex/")))))
     (guard (e ()) (Bundle root "tex")))))

; The folders a file to \input is looked for in, for the input at PATH:
; beside it, then here, then the bundle's.
(def %input-folders
  (fn (_ path)
    ((fn (_ folder) (%with-inputs (if (str=? folder "") (list "") (list folder "")))) (%folder path))))

; What a run says on the terminal, as TeX lays it out, given to SAY a
; piece at a time: the function a run is made with.  A message goes on
; the line being written, after a space, when the line has room for it;
; the words of \write have lines of their own; and a line holds 79
; characters (tex.web 57-58, 1280, 1370).  Kind `end` only ends the line
; being written.
(def tex-terminal
  (fn (_ say)
    (def at (Vector of 0))
    (fn (_ kind s)
      (def w (Bytes writer))
      (def line! (fn (_) (Bytes put-u8 w 10) (vset! 0 0 at)))
      (match ((eq? kind (lit message))
               (match ((int< 77 (int+ (vref 0 at) (str-byte-len s))) (line!))
                      ((int< 0 (vref 0 at)) (do (Bytes put-u8 w 32) (vset! 0 (int+ 1 (vref 0 at)) at)))))
             ((int< 0 (vref 0 at)) (line!)))
      ((fn (self i)
         (when (int< i (str-byte-len s))
           (do ((fn (_ c)
                  (match ((int= c 10) (line!))
                         (#t (do (Bytes put-u8 w c)
                                 (vset! 0 (int+ 1 (vref 0 at)) at)
                                 (when (int= (vref 0 at) 79) (line!))))))
                (char->int (str-byte-ref s i)))
               (self (int+ i 1)))))
       0)
      (when (eq? kind (lit write)) (line!))
      (unless (int= (Bytes size w) 0)
        (say ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written w)))))))

; The run T obeys its input to \end: #t when a page was shipped.  The
; files it was reading are closed, and an error is raised with the line
; it was met on, and DATA.  x frees nothing until it is asked to, and a
; short run ends before it has asked (tick!), so what the run left is freed
; here, where it finished or stopped.
(def %obey
  (fn (_ t data)
    (def ended (guard (e (pair (lit failed) e)) (pair (lit ran) (tex-run! t))))
    (def line (line-number t))
    (input-close! t)
    (Heap collect)
    (match ((eq? (first ended) (lit ran)) (rest ended))
           ((Err err? (rest ended))
             (Err raise (lit tex)
               (Str8 append "! " ((rest ended) msg) "." (if (int= line 0) "" (Str8 append "\nl." (Str8 str line))))
               data))
           (#t (error (rest ended))))))

; The file at PATH set by a run that starts on DATE and finds fonts in
; FOLDERS, its DVI bytes given to SINK a region at a time and what it
; says to TERMINAL: #t when a page was shipped.
(def tex-file
  (fn (_ path folders date sink terminal)
    (def fd (File open path (lit rdonly)))
    (when (< fd 0) (Err raise (lit io) "I can't find file" path))
    (def t (tex-new (tex-font-finder folders) date sink (tex-input-opener (%input-folders path)) terminal))
    (input-file! t (line-source fd) (fn (_) (File close fd)))
    (def ended (guard (e (pair (lit failed) e)) (pair (lit ran) (%obey t path))))
    (match ((eq? (first ended) (lit ran)) (rest ended))
           ((Err err? (rest ended)) (Err raise (lit tex) ((rest ended) msg) path))
           (#t (error (rest ended))))))

; The DVI file TeX writes for the file at PATH on DATE, whole: a region,
; or nil when no page was shipped.
(def tex-dvi
  (fn (_ path date)
    (def w (Bytes writer))
    (match ((tex-file path (%font-folders path) date (fn (_ r) (Bytes put w r)) (fn (_ kind s) ())) (Bytes written w))
           (#t ()))))

; The PDF file made from the DVI file TeX writes for the file at PATH on
; DATE, its pages the size PAPER (pdf-paper): a region, or nil when no page
; was shipped.
(def tex-pdf
  (fn (_ path date paper)
    ((fn (_ dvi)
       (if (null? dvi) ()
           (pdf-of-dvi dvi (tex-font-finder (%font-folders path)) (tex-outline-finder (%font-folders path))
                       (Str8 append "x-tex " tex-version) paper)))
     (tex-dvi path date))))

; And for the string TEXT, its lines read as a file's are.  A file it
; inputs is looked for here, then in the bundle.
(def tex-text
  (fn (_ text date)
    (def w (Bytes writer))
    (def t (tex-new (tex-font-finder (%with-fonts ())) date (fn (_ r) (Bytes put w r))
                    (tex-input-opener (%with-inputs (list ""))) (fn (_ kind s) ())))
    (input-file! t (string-source text) (fn (_) ()))
    (match ((%obey t ()) (Bytes written w))
           (#t ()))))

; What the run of the string TEXT says on the terminal, a string.
(def tex-said
  (fn (_ text date)
    (def w (Bytes writer))
    (def t (tex-new (tex-font-finder (%with-fonts ())) date (fn (_ r) ())
                    (tex-input-opener (%with-inputs (list "")))
                    (tex-terminal (fn (_ s) (Bytes put w (list s 0 (str-byte-len s)))))))
    (input-file! t (string-source text) (fn (_) ()))
    (%obey t ())
    (if (int= (Bytes size w) 0) ""
        ((fn (_ r) (str-byte-sub (first r) (first (rest r)) (first (rest (rest r))))) (Bytes written w)))))

; ARGS, the command line after the launcher's options: the exit status.
(def tex-main
  (fn (_ args)
    (def opts (Opts parse tex-options args))
    (def files (Opts operands opts))
    (def paper (pdf-paper (Opts value opts "-P" "letter")))
    (match
      ((not (null? (Opts unknown opts)))
        (do (%say 2 (Str8 append "x-tex: no such option: " (Opts unknown opts) "\n" (Opts usage tex-options))) 2))
      ((Opts on? opts "-h") (do (%say 1 (Opts usage tex-options)) 0))
      ((Opts on? opts "-V") (do (%say 1 (Str8 append "x-tex " tex-version "\n")) 0))
      ((match ((null? files) #t) (#t (not (null? (rest files))))) (do (%say 2 (Opts usage tex-options)) 2))
      ; A paper is a PDF file's alone: a DVI file does not say one.
      ((null? paper)
        (do (%say 2 (Str8 append "x-tex: no such paper: " (Opts value opts "-P") " (" (Str8 join ", " pdf-papers) ")\n")) 2))
      ((if (Opts on? opts "-P") (not (Opts on? opts "-p")) #f)
        (do (%say 2 "x-tex: --paper goes with --pdf\n") 2))
      (#t
        ((fn (_ path)
           (def pdf? (Opts on? opts "-p"))
           (def out (Str8 append (%stem (%leaf path)) (if pdf? ".pdf" ".dvi")))
           ; The DVI file is kept here when a PDF file is made from it.
           (def kept (Bytes writer))
           ; (FD . BYTES): the DVI file once it is open, and how much is in it.
           (def file (pair -1 0))
           (def write
             (fn (_ r)
               (when (< (first file) 0)
                 (do (%set-first! file (File open out (list (lit wronly) (lit creat) (lit trunc)) 420))
                     (when (< (first file) 0) (Err raise (lit io) "I can't write on file" out))))
               ((fn (_ own)
                  (when (< (File write (first file) (first own) (Bytes length own)) (Bytes length own))
                    (Err raise (lit io) "I can't write on file" out)))
                (Bytes copy r))
               (%set-rest! file (+ (rest file) (Bytes length r)))))
           (def sink (if pdf? (fn (_ r) (Bytes put kept r)) write))
           (def terminal (tex-terminal (fn (_ s) (%say 1 s))))
           (guard (e (do (terminal (lit end) "")
                         (%say 2 (Str8 append (if (Err err? e) (e msg) "x-tex: the run failed") "\n"))
                         1))
             ((fn (_ pages?)
                (when (if pdf? pages? #f)
                  (write (pdf-of-dvi (Bytes written kept) (tex-font-finder (%font-folders path))
                                     (tex-outline-finder (%font-folders path)) (Str8 append "x-tex " tex-version) paper)))
                (unless (< (first file) 0) (File close (first file)))
                (terminal (lit end) "")
                (%say 1 (if pages? (Str8 append "Output written on " out " (" (Str8 str (rest file)) " bytes).\n")
                            "No pages of output.\n"))
                0)
              (tex-file path (%font-folders path) (Date local (Sys now)) sink terminal))))
         (if (if (%file? (first files)) #f (%file? (Str8 append (first files) ".tex")))
             (Str8 append (first files) ".tex")
             (first files)))))))

(provide tex/cli tex-version tex-options tex-main tex-file tex-dvi tex-pdf tex-text tex-said tex-font-finder
         tex-outline-finder tex-input-opener tex-terminal)
