;;; Library procedures: the R7RS-small surface that kawa/lib provides
;;; (numbers, characters, strings, lists, vectors, bytevectors) plus a
;;; few Kawa extensions.  These go through the same compiler and the
;;; same runtime as core.scm, but touch far more of the library layer,
;;; including generic procedures with type dispatch and array/vector
;;; primitives.
;;;
;;; Run by `ant test-libs`.

(load "tests/harness.scm")

;; Additional libraries.  (srfi 69) also exports string-hash, which
;; collides with (srfi 13), so only the hash-table procedures are taken
;; from it.
(import (srfi 1))
(import (srfi 13))
(import (kawa regex))
(import (only (srfi 69)
              make-hash-table
              hash-table-set!
              hash-table-ref
              hash-table-ref/default
              hash-table-exists?
              hash-table-size
              hash-table-delete!
              hash-table-keys
              hash-table-values
              hash-table-walk
              hash-table->alist
              alist->hash-table))

;;; --- numbers -------------------------------------------------------
(check "square" 25 (square 5))
(check "exact-integer?" #t (exact-integer? 3))
(check "exact" 2 (exact 2.0))
(check "inexact" 1.0 (inexact 1))
(check "nan?" #t (nan? (/ 0.0 0.0)))
(check "finite?" #t (finite? 1.0))
(check "floor" 2.0 (floor 2.7))
(check "ceiling" 3.0 (ceiling 2.1))
(check "truncate" -2.0 (truncate -2.7))
(check "round-half-even" 2.0 (round 2.5))
(check "exact-division" 5/2 (exact (/ 10 4)))
(check "string->number-inexact" 1000.0 (string->number "1e3"))
(check "number->string-inexact" "3.5" (number->string 3.5))

;;; --- characters ----------------------------------------------------
(check "char-alphabetic?" #t (char-alphabetic? #\a))
(check "char-numeric?" #t (char-numeric? #\5))
(check "char-whitespace?" #t (char-whitespace? #\space))
(check "char-downcase" #\a (char-downcase #\A))

;;; --- strings -------------------------------------------------------
(check "string-copy-range" "ell" (string-copy "hello" 1 4))
(check "string->vector" '(#\a #\b)
       (vector->list (string->vector "ab")))
(check "string-map" "ABC" (string-map char-upcase "abc"))
(check "string-for-each" 3
       (let ((n 0))
         (string-for-each (lambda (c) (set! n (+ n 1))) "abc")
         n))
(check "string<?" #t (string<? "a" "b"))

;;; --- lists ---------------------------------------------------------
(check "list-copy" '(1 2 3) (list-copy '(1 2 3)))
(check "list-tail" '(3) (list-tail '(1 2 3) 2))
(check "member" '(3) (member 3 '(1 2 3)))
(check "assoc" '(2 . b) (assoc 2 '((1 . a) (2 . b))))
(check "append-empty" '(1) (append '() '(1) '()))
(check "list->vector" '(1 2) (vector->list (list->vector '(1 2))))

;;; --- vectors --------------------------------------------------------
(check "vector-append" '(1 2) (vector->list (vector-append #(1) #(2))))
(check "vector-map" '(2 4)
       (vector->list (vector-map (lambda (x) (* 2 x)) #(1 2))))
(check "vector-for-each" 6
       (let ((s 0))
         (vector-for-each (lambda (x) (set! s (+ s x))) #(1 2 3))
         s))

;;; --- bytevectors ----------------------------------------------------
(check "bytevector" 2 (bytevector-u8-ref (bytevector 1 2 3) 1))
(check "bytevector-length" 3 (bytevector-length (bytevector 1 2 3)))
(check "bytevector-set!" 9
       (let ((b (bytevector 1 2 3)))
         (bytevector-u8-set! b 1 9)
         (bytevector-u8-ref b 1)))

;;; --- multiple values ------------------------------------------------
(check "let-values" 3
       (let-values (((a b) (values 1 2))) (+ a b)))
(check "let*-values" 6
       (let*-values (((a) (values 1))
                     ((b) (values 5)))
         (+ a b)))

;;; --- SRFI 1: list library ------------------------------------------
(check "srfi1-iota" '(0 1 2 3 4) (iota 5))
(check "srfi1-filter" '(1 3 5) (filter odd? '(1 2 3 4 5)))
(check "srfi1-fold" 6 (fold + 0 '(1 2 3)))
(check "srfi1-fold-right" '(2 4 6)
       (fold-right (lambda (x acc) (cons (* 2 x) acc)) '() '(1 2 3)))
(check "srfi1-last" 3 (last '(1 2 3)))
(check "srfi1-delete" '(1 3) (delete 2 '(1 2 3 2)))
(check "srfi1-find" 2 (find even? '(1 2 3)))
(check "srfi1-any" #t (any odd? '(2 4 5)))
(check "srfi1-every" #t (every positive? '(1 2 3)))
(check "srfi1-remove" '(2) (remove odd? '(1 2 3)))
(check "srfi1-first" 1 (first '(1 2)))
(check "srfi1-second" 2 (second '(1 2)))

;;; --- SRFI 13: string library ---------------------------------------
(check "srfi13-contains" 1 (string-contains "hello" "ell"))
(check "srfi13-trim-both" "x" (string-trim-both "  x  "))
(check "srfi13-trim-right" "  x" (string-trim-right "  x  "))
(check "srfi13-index" 1 (string-index "abc" #\b))
(check "srfi13-prefix" #t (string-prefix? "he" "hello"))
(check "srfi13-suffix" #t (string-suffix? "lo" "hello"))
(check "srfi13-join" "a-b" (string-join '("a" "b") "-"))
(check "srfi13-count" 2 (string-count "aXbXc" #\X))
(check "srfi13-null" #t (string-null? ""))
(check "srfi13-reverse" "cba" (string-reverse "abc"))

;;; --- SRFI 69: hash tables ------------------------------------------
(check "srfi69-size-empty" 0 (hash-table-size (make-hash-table)))
(check "srfi69-set-ref" 1
       (let ((h (make-hash-table)))
         (hash-table-set! h 'a 1)
         (hash-table-ref h 'a)))
(check "srfi69-ref-default" 'missing
       (hash-table-ref/default (make-hash-table) 'x 'missing))
(check "srfi69-exists" #t
       (let ((h (make-hash-table)))
         (hash-table-set! h 'a 1)
         (hash-table-exists? h 'a)))
(check "srfi69-exists-after-delete" #f
       (let ((h (make-hash-table)))
         (hash-table-set! h 'a 1)
         (hash-table-delete! h 'a)
         (hash-table-exists? h 'a)))
(check "srfi69-keys" 2
       (let ((h (make-hash-table)))
         (hash-table-set! h 'a 1)
         (hash-table-set! h 'b 2)
         (length (hash-table-keys h))))

;;; --- regular expressions (USER-MANUAL 9.7) -------------------------
(check "regex-match-yes" #t (regex-match? "[0-9]+" "ab123"))
(check "regex-match-no" #f (regex-match? "^[0-9]+$" "ab123"))
(check "regex-match-group" "123" (car (regex-match "[0-9]+" "ab123")))
(check "regex-match-positions" '((2 . 5))
       (regex-match-positions "[0-9]+" "ab123cd"))
(check "regex-replace" "ab*cd45"
       (regex-replace "[0-9]+" "ab123cd45" "*"))
(check "regex-split" '("a" "b" "c") (regex-split "," "a,b,c"))
(check "regex-quote" "\\Qa.b\\E" (regex-quote "a.b"))

;;; --- ports: text and binary ----------------------------------------
(check "port-read-line" '("a" "b" #!eof)
       (let ((p (open-input-string "a\nb\n")))
         (list (read-line p) (read-line p) (read-line p))))
(check "port-peek" '(#\x #\x #t)
       (let ((p (open-input-string "xy")))
         (list (peek-char p) (read-char p) (char-ready? p))))
(check "port-read-string" "hello"
       (read-string 5 (open-input-string "hello world")))
(check "port-write-char-and-string" "Abc"
       (let ((p (open-output-string)))
         (write-char #\A p)
         (write-string "bc" p)
         (get-output-string p)))
(check "port-read-datum" '(1 2)
       (let ((p (open-input-string "1 2")))
         (list (read p) (read p))))
(check "port-bytevector-in" '(65 66 #t)
       (let ((p (open-input-bytevector (bytevector 65 66))))
         (list (read-u8 p) (read-u8 p) (eof-object? (read-u8 p)))))
(check "port-bytevector-out" (bytevector 65 66 67)
       (let ((p (open-output-bytevector)))
         (write-u8 65 p)
         (write-bytevector (bytevector 66 67) p)
         (get-output-bytevector p)))

;;; --- format directives ---------------------------------------------
(check "format-radix" "10 ff 10 101" (format #f "~d ~x ~o ~b" 10 255 8 5))
(check "format-a-vs-s" "x \"x\"" (format #f "~a ~s" "x" "x"))
(check "format-width" "        42" (format #f "~10d" 42))
(check "format-float" "3.14" (format #f "~,2f" 3.14159))
(check "format-iteration" "a1a2" (format #f "~{a~a~}" '(1 2)))

;;; --- 9.5 string-trim is left-only in this SRFI-13 implementation ----
;; The manual calls this out explicitly: use string-trim-both for both
;; ends.  The trailing spaces are part of the expected value.
(check "string-trim-left-only" "x  " (string-trim "  x  "))

;;; --- 10.6 the rest of the SRFI-69 surface --------------------------
(check "srfi69-values" 2
       (let ((h (make-hash-table)))
         (hash-table-set! h 'a 1)
         (hash-table-set! h 'b 2)
         (length (hash-table-values h))))
(check "srfi69-walk" 3
       (let ((h (make-hash-table)))
         (hash-table-set! h 'a 1)
         (hash-table-set! h 'b 2)
         (let ((sum 0))
           (hash-table-walk h (lambda (k v) (set! sum (+ sum v))))
           sum)))
(check "srfi69-alist-round-trip" '(1 2)
       (let ((h (alist->hash-table '((a . 1) (b . 2)))))
         (list (hash-table-ref h 'a)
               (length (hash-table->alist h)))))

;;; --- 12.1 remaining port procedures --------------------------------
(check "port-read-bytevector" #u8(1 2)
       (read-bytevector 2 (open-input-bytevector (bytevector 1 2 3))))
(check "port-call-with-port" "abc"
       (call-with-port (open-input-string "abc")
                       (lambda (p) (read-line p))))
(check "port-flush-output" "x"
       (let ((p (open-output-string)))
         (flush-output-port p)
         (display "x" p)
         (get-output-string p)))

(finish!)
