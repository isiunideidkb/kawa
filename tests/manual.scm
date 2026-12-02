#!/usr/bin/kawa
;;; Examples taken from features documented in USER-MANUAL.html and
;;; INTERNAL-MANUAL.html, in the order the user manual presents them.
;;;
;;; Run by `ant test-manual`.  Each check names the manual section it
;;; comes from, so a failure says which documented promise broke.
;;; The shebang line above is itself part of the test: per USER-MANUAL
;;; 3.4, a file starting with #!/ is read with that line as a comment.

(load "tests/harness.scm")

(import (scheme lazy))
(import (scheme time))
(import (scheme process-context))
(import (kawa lib thread))
(import (kawa lib files))

;;; Nested block comments are documented in 4.1; put one here so the
;;; file only reads if they work.
#| outer block comment
   #| inner block comment |#
   still inside the outer one |#

;;; --- 4.2 identifiers: vertical bars and backslash escapes ---------
(check "bar-quoted-identifier" "hello world"
       (symbol->string '|hello world|))
(check "backslash-identifier" #t
       (eq? 'H\ello 'Hello))
(check "hex-escape-in-string" "A" "\x41;")

;;; --- 4.3 numbers: radix, exactness, rationals, exponent markers ---
(check "radix-hex" 26 #x1A)
(check "radix-binary" 10 #b1010)
(check "exactness-prefix-exact" 3/2 #e1.5)
(check "exactness-prefix-inexact" 3.0 #i3)
(check "rational-literal" 1/2 2/4)
(check "exponent-marker" 1200.0 12e2)

;;; --- 4.4 datum labels and cycles ----------------------------------
(check "datum-label-cycle" #t
       (let ((c '#0=(a b . #0#)))
         (eq? (cddr c) c)))

;;; --- 4.5 hash-prefixed forms --------------------------------------
(check "vector-literal" #t (vector? #(1 2 3)))
(check "character-literal" 65 (char->integer #\A))
(check "null-constant" #t (eq? #!null #!null))

;;; --- 4.1 comments: datum comment ----------------------------------
(check "datum-comment" 1 (begin #;(+ 1 2) 1))

;;; --- 6 control: exit status is covered by the Ant targets --------
;;; (exit n) throws gnu.kawa.util.ExitCalled; the shell turns it into a
;;; process status (3.5).  It is exercised by `ant test-exit`, which
;;; runs a separate tiny program, because a successful (exit 0) here
;;; would stop this file before (finish!).

;;; --- 13 types and classes: documented define-simple-class form ----
;;; USER-MANUAL 13.x documents the class form used by kawa/lib/*.scm:
;;; (define-simple-class Name (Supers...) field... method...), where a
;;; constructor is (*init* args...), fields carry ::type annotations, and
;;; a method may be given allocation: 'static.
(define-simple-class ManualPoint ()
  (x ::int)
  (y ::int)
  ((*init* xa::int ya::int)
   (set! x xa)
   (set! y ya))
  ((norm2) ::int (+ (* x x) (* y y)))
  ;; (string ...) is Kawa's string-from-characters constructor
  ;; (kawa/lib/kawa/istrings.scm $make$string$ casts every argument to
  ;; gnu.text.Char), so it cannot take "(" as an argument.  string-append
  ;; is the general one; its result is a gnu.lists.IString, which is a
  ;; CharSequence but not a java.lang.String, hence the declared type.
  ((describe) ::java.lang.CharSequence
   (string-append "(" (number->string x) "," (number->string y) ")")))

(check "manual-class-constructor" 25
       (let ((p (ManualPoint 3 4)))
         (p:norm2)))
(check "manual-class-method-string" "(3,4)"
       (let ((p (ManualPoint 3 4)))
         (p:describe)))

;;; --- 14 Java interoperability: static call and arrays ------------
(check "manual-static-call" 42
       (java.lang.Integer:parseInt "42"))
(check "manual-java-array" 2
       (let ((a (java.lang.String[] length: 2)))
         (set! (a 0) "one")
         (set! (a 1) "two")
         (java.lang.reflect.Array:getLength a)))
(check "manual-java-exception" -1
       (try-catch (java.lang.Integer:parseInt "x")
                  (e java.lang.NumberFormatException -1)))

;; An opaque file: URI (no path component) must be reported as a bad path,
;; not rejected with a JDK-version-dependent IllegalArgumentException from
;; new File(URI).  A plain file: URI still works.
(check "manual-filepath-bad-uri" #t
       (try-catch (begin (gnu.kawa.io.FilePath:valueOf "file:foo") #f)
                  (e java.lang.RuntimeException #t)))
(check "manual-filepath-uri" "file:/tmp/x"
       (format #f "~a" (gnu.kawa.io.FilePath:valueOf "file:/tmp/x")))

;; The URI form goes through the same fileFromUri check: an absolute
;; non-file scheme is rejected, a file: URI is accepted.
(check "manual-filepath-uri-object" "/tmp/y"
       (format #f "~a"
               (gnu.kawa.io.FilePath:valueOf (java.net.URI "file:/tmp/y"))))
(check "manual-filepath-nonfile-uri" #t
       (try-catch
        (begin (gnu.kawa.io.FilePath:valueOf
                (java.net.URI "http://example.com/x"))
               #f)
        (e java.lang.RuntimeException #t)))
(check "manual-filepath-path" '("/tmp/a" #t)
       (let ((p (gnu.kawa.io.FilePath:valueOf "/tmp/a")))
         (list (invoke p 'getPath) (invoke p 'isAbsolute))))

;;; --- 4.7 abbreviations: quote, quasiquote, unquote, splicing ------
(check "manual-quasiquote" '(1 2 3) `(1 ,(+ 1 1) ,@(list 3)))

;;; --- 4.10 conditional compilation ----------------------------------
(check "manual-cond-expand" 'kawa
       (cond-expand (kawa 'kawa) (else 'other)))
(check "manual-cond-expand-else" 'other
       (cond-expand (no-such-feature 'yes) (else 'other)))

;;; --- 5.1 booleans and conditionals ---------------------------------
(check "manual-and" 2 (and 1 2))
(check "manual-or" 3 (or #f 3))
(check "manual-not" #t (not #f))
(check "manual-boolean?" #f (boolean? 0))

;;; --- 5.3 lazy evaluation -------------------------------------------
(check "manual-delay-force" 3 (force (delay (+ 1 2))))
(check "manual-make-promise" 7 (force (make-promise 7)))
(check "manual-promise?" #t (promise? (delay 1)))

;;; --- 5.4 exceptions: guard and raise -------------------------------
(check "manual-guard" '(caught "boom")
       (guard (e (#t (list 'caught (error-object-message e))))
         (error "boom")))
(check "manual-with-exception-handler" 1
       (with-exception-handler
        (lambda (e) 1)
        (lambda () (raise-continuable 'x))))

;;; --- 5.5 threads ----------------------------------------------------
;; future starts a thread; getValue joins it and returns its value.
(check "manual-future" 5
       (invoke (future (+ 2 3)) 'getValue))

;;; --- 7.3 keywords ---------------------------------------------------
(define (manual-kw a #!key b c)
  (list a b c))

(check "manual-keyword-present" '(1 2 #f) (manual-kw 1 b: 2))
(check "manual-keyword-missing" '(1 #f 3) (manual-kw 1 c: 3))
(check "manual-keyword-predicate" #t (keyword? 'b:))
(check "manual-keyword-name" "b" (keyword->string 'b:))

;;; --- 10.4 multidimensional arrays ----------------------------------
(define manual-matrix #2a((1 2) (3 4)))
(check "manual-array-ref" 3 (array-ref manual-matrix 1 0))
(check "manual-array-rank" 2 (array-rank manual-matrix))
(check "manual-array-shape" '(0 2 0 2)
       (let ((shape (array-shape manual-matrix)))
         (list (array-ref shape 0 0) (array-ref shape 0 1)
               (array-ref shape 1 0) (array-ref shape 1 1))))

;;; --- 11.1 eval and environments -------------------------------------
(check "manual-eval" 3 (eval '(+ 1 2) (interaction-environment)))
(check "manual-eval-definition" 16
       (begin
         (eval '(define manual-eval-x 4) (interaction-environment))
         (eval '(* manual-eval-x manual-eval-x)
               (interaction-environment))))

;;; --- 5.5 threads: future joins and returns its value ----------------
(check "manual-future-value" 5
       (invoke (future (+ 2 3)) 'getValue))

;;; --- 5.6 system inquiry ---------------------------------------------
(check "manual-current-second" #t (number? (current-second)))
(check "manual-current-jiffy" #t (> (current-jiffy) 0))
(check "manual-jiffies-per-second" 1000000000 (jiffies-per-second))
(check "manual-getenv" #t
       (string? (get-environment-variable "HOME")))
(check "manual-command-line" #t (list? (command-line)))

;;; --- 12.2 paths ------------------------------------------------------
(check "manual-path-predicates" '(#t #t #t)
       (list (path? (path "/tmp")) (filepath? (path "/tmp"))
             (absolute-path? (path "/tmp"))))
(check "manual-path-file" "/tmp/q" (path-file (path "/tmp/q")))
(check "manual-path-uri-scheme" "https"
       (path-scheme (path "https://x/y")))
(check "manual-path-uri-host" "x" (path-host (path "https://x/y")))
(check "manual-path-exists" #t (file-exists? (path "/tmp")))
(check "manual-path-directory" #t (file-directory? (path "/tmp")))

;;; --- 12.4 format directives -----------------------------------------
(check "manual-format-e" "1.2345E+3" (format #f "~e" 1234.5))
(check "manual-format-f" "2.50" (format #f "~,2f" 2.5))
(check "manual-format-t" "          X" (format #f "~10tX"))
(check "manual-format-indirect" "5" (format #f "~?" "~a" '(5)))
(check "manual-format-conditional" "x" (format #f "~a~^!" "x"))

;;; --- 13.2 a field with init: ----------------------------------------
(define-simple-class ManualInit ()
  (x ::int init: 3)
  ((get) ::int x))

(check "manual-init-field" 3
       (let ((o (ManualInit)))
         (o:get)))

;;; --- 13.4 an anonymous class implementing an interface -------------
(define manual-ran #f)
(define manual-runnable
  (object (java.lang.Runnable)
          ((run) (set! manual-ran #t))))

(check "manual-anonymous-runnable" #t
       (begin
         (invoke manual-runnable 'run)
         manual-ran))

;;; --- 12.2 more path components --------------------------------------
(check "manual-path-parent" "/tmp/q"
       (path-parent (path "/tmp/q/x.txt")))
(check "manual-path-extension" "txt"
       (path-extension (path "/tmp/q/x.txt")))
(check "manual-path-authority" "u@x:80"
       (path-authority (path "https://u@x:80/y")))
(check "manual-path-query" "a=1"
       (path-query (path "https://x/y?a=1")))
(check "manual-path-fragment" "frag"
       (path-fragment (path "https://x/y#frag")))
(check "manual-uri-predicate" #t
       (URI? (path "https://x/y")))
(check "manual-file-readable" #t
       (file-readable? (path "/tmp")))
(check "manual-file-writable" #t
       (file-writable? (path "/tmp")))

;;; --- 12.1/12.3 whole-file I/O through paths ------------------------
(invoke (java.io.File "tmp") 'mkdirs)
(define manual-io (path "tmp/manual-io.txt"))
(define manual-renamed (path "tmp/manual-io-renamed.txt"))
(if (file-exists? manual-io) (delete-file manual-io))
(if (file-exists? manual-renamed) (delete-file manual-renamed))

(with-output-to-file manual-io
  (lambda () (display "hello") (newline)))
(check "manual-file-round-trip" "hello"
       (with-input-from-file manual-io
         (lambda () (read-line))))
(check "manual-path-bytes" #u8(104 101 108 108 111 10)
       (path-bytes manual-io))

(rename-file manual-io manual-renamed)
(check "manual-rename-file" #t (file-exists? manual-renamed))
(delete-file manual-renamed)
(check "manual-delete-file" #f (file-exists? manual-renamed))

;;; --- 5.6 the whole environment is available ------------------------
(check "manual-environment-variables" #t
       (pair? (get-environment-variables)))

;;; --- 11.2 locations have a predicate ------------------------------
(define manual-loc-var 1)
(check "manual-location-predicate" '(#f #t #f)
       (list (location? manual-loc-var)
             (location? (location manual-loc-var))
             (location? (lambda (x) x))))

(finish!)
