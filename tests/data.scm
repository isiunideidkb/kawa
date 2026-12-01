;;; Numbers, characters, strings, lists, vectors, uniform vectors,
;;; multidimensional arrays, streams, and hash tables.
;;;
;;; Run by `ant test-data`.  The checks follow USER-MANUAL chapters 9 and
;;; 10.  Where the manual names a procedure this tree does not provide
;;; (vector-unfold, path->string, UniformVector:array, ...), the test is
;;; omitted rather than written around the absence.

(load "tests/harness.scm")

(import (srfi 1))
(import (srfi 60))
(import (rnrs arithmetic bitwise))
(import (rnrs hashtables))
(import (gnu kawa slib Streams))

;;; --- 9.1-9.2 numbers and the tower --------------------------------
(check "exact-integer?" #t (exact-integer? 3))
(check "exact-rational" 1/2 (/ 2 4))
(check "exact-plus-inexact" 1.0 (+ 1/2 0.5))
(check "exact-real->inexact" 0.5 (exact->inexact 1/2))
(check "inexact->exact" 1/2 (inexact->exact 0.5))
(check "truncate" -2.0 (truncate -2.7))
(check "round-to-even" 2.0 (round 2.5))
(check "floor" 2.0 (floor 2.7))
(check "ceiling" 3.0 (ceiling 2.1))
(check "gcd" 6 (gcd 12 18))
(check "lcm" 12 (lcm 4 6))
(check "expt-negative" 1/2 (expt 2 -1))
(check "number->string-radix" "ff" (number->string 255 16))
(check "string->number-radix" 10 (string->number "1010" 2))
(check "nan" #t (nan? (/ 0.0 0.0)))
(check "infinite" #t (infinite? (/ 1.0 0.0)))
(check "finite" #t (finite? 1.0))

;;; --- 9.3 bitwise operations ---------------------------------------
(check "bitwise-and" 8 (bitwise-and 12 10))
(check "bitwise-ior" 14 (bitwise-ior 12 10))
(check "bitwise-xor" 6 (bitwise-xor 12 10))
(check "bitwise-not" -1 (bitwise-not 0))
(check "arithmetic-shift-left" 1024 (arithmetic-shift 1 10))
(check "arithmetic-shift-right" 128 (arithmetic-shift 1024 -3))
(check "bit-count" 3 (bit-count 7))
(check "integer-length" 8 (integer-length 255))
(check "bit-set?" #t (bit-set? 2 7))
(check "copy-bit" 6 (copy-bit 0 7 #f))
(check "bit-field" 1 (bit-field 7 1 2))

;;; --- 9.4 characters ------------------------------------------------
(check "char->integer" 65 (char->integer #\A))
(check "supplementary-char" 128512 (char->integer #\x1F600))
(check "integer->char" #\a (integer->char 97))
(check "char-upcase" #\A (char-upcase #\a))
(check "char-downcase" #\a (char-downcase #\A))
(check "char-foldcase" #\a (char-foldcase #\A))
(check "char-titlecase" #\A (char-titlecase #\a))
(check "char-general-category" 'Ll (char-general-category #\a))
(check "char-alphabetic?" #t (char-alphabetic? #\a))
(check "char-numeric?" #t (char-numeric? #\5))
(check "char-whitespace?" #t (char-whitespace? #\space))
(check "char-upper-case?" #t (char-upper-case? #\A))
(check "char-lower-case?" #t (char-lower-case? #\a))

;;; --- 9.5-9.6 strings ----------------------------------------------
(check "string-length-supplementary" 2
       (string-length "a\x1F600;"))
(check "string-ref" #\b (string-ref "abc" 1))
(check "string-set!" "aZc"
       (let ((s (string-copy "abc")))
         (string-set! s 1 #\Z)
         s))
(check "string-fill!" "xxx"
       (let ((s (string-copy "abc")))
         (string-fill! s #\x)
         s))
(check "string-copy!" "XYcdef"
       (let ((s (string-copy "abcdef")))
         (string-copy! s 0 "XY")
         s))
(check "string-ci=?" #t (string-ci=? "ABC" "abc"))
(check "string-upcase" "ABC" (string-upcase "aBc"))
(check "string-downcase" "abc" (string-downcase "ABC"))
(check "string-titlecase" "Hello World" (string-titlecase "hello world"))
(check "string->vector" '(#\a #\b)
       (vector->list (string->vector "ab")))
(check "vector->string" "ab" (vector->string (string->vector "ab")))
(check "string-hex-escape" 2 (string-length "a\x1F600;"))

;;; --- 10.1 lists ----------------------------------------------------
;; list? detects a cycle and terminates, so a circular list is not a
;; proper list (10.1).
(check "list?-circular" #f
       (let ((x (list 1 2 3)))
         (set-cdr! (cddr x) x)
         (list? x)))
(check "circular-list" #t
       (let ((c (circular-list 1 2)))
         (eq? (cddr c) c)))
(check "append-improper" '(1 . 2) (append '(1) 2))
(check "list-copy" '(1 2 3) (list-copy '(1 2 3)))
(check "take" '(1 2) (take '(1 2 3 4) 2))
(check "drop" '(3 4) (drop '(1 2 3 4) 2))
(check "take-while" '(1 3) (take-while odd? '(1 3 4 5)))
(check "drop-while" '(4 5) (drop-while odd? '(1 3 4 5)))
(check "delete-duplicates" '(1 2 3) (delete-duplicates '(1 2 1 3 2)))
(check "partition" '((1 3) (2 4))
       (call-with-values
        (lambda () (partition odd? '(1 2 3 4)))
        list))

;;; --- 10.2 vectors --------------------------------------------------
(check "vector-copy" #(2 3) (vector-copy #(1 2 3) 1))
(check "vector-copy!" #(8 9 3 4)
       (let ((v (vector 1 2 3 4)))
         (vector-copy! v 0 #(8 9))
         v))
(check "vector-append" #(1 2) (vector-append #(1) #(2)))
(check "vector-fill!" #(7 7 7)
       (let ((v (make-vector 3 0)))
         (vector-fill! v 7)
         v))
(check "vector-map" #(2 4) (vector-map (lambda (x) (* 2 x)) #(1 2)))

;;; --- 10.3 uniform vectors and bytevectors -------------------------
(check "bytevector" #u8(1 2 3) (bytevector 1 2 3))
(check "bytevector-length" 3 (bytevector-length (bytevector 1 2 3)))
(check "bytevector-ref" 2 (bytevector-u8-ref (bytevector 1 2 3) 1))
(check "bytevector-set!" 9
       (let ((b (bytevector 1 2 3)))
         (bytevector-u8-set! b 1 9)
         (bytevector-u8-ref b 1)))
(check "bytevector-copy" #u8(2 3) (bytevector-copy (bytevector 1 2 3) 1))
(check "bytevector-append" #u8(1 2)
       (bytevector-append (bytevector 1) (bytevector 2)))
(check "make-bytevector" 7
       (bytevector-u8-ref (make-bytevector 3 7) 1))
(check "uniform-u16-ref" 65535
       (u16vector-ref #u16(0 65535) 1))
(check "uniform-s16-ref" -32768
       (s16vector-ref #s16(0 -32768) 1))
(check "uniform-s32-ref" -2147483648
       (s32vector-ref #s32(0 -2147483648) 1))
(check "uniform-s64-ref" -9223372036854775808
       (s64vector-ref #s64(0 -9223372036854775808) 1))

;;; --- 10.4 multidimensional arrays ---------------------------------
(define manual-array (make-array (shape 0 2 0 3) 0))
(array-set! manual-array 1 2 'x)
(check "array-ref" 'x (array-ref manual-array 1 2))
(check "array-rank" 2 (array-rank manual-array))
(check "array-size" 6 (array-size manual-array))
(check "array-shape" '(0 2 0 3)
       (let ((s (array-shape manual-array)))
         (list (array-ref s 0 0) (array-ref s 0 1)
               (array-ref s 1 0) (array-ref s 1 1))))
(check "array-literal-rank-2" 3
       (array-ref #2a((1 2) (3 4)) 1 0))

;;; --- 10.5 streams --------------------------------------------------
(check "stream->list" '(1 2)
       (stream->list (stream-cons 1 (stream-cons 2 stream-null))))
(check "stream-map" '(2 4)
       (stream->list
        (stream-map (lambda (x) (* 2 x))
                    (stream-cons 1 (stream-cons 2 stream-null)))))
(check "stream-filter" '(1 3)
       (stream->list
        (stream-filter odd?
                       (stream-cons 1 (stream-cons 2
                                                   (stream-cons 3 stream-null))))))
(check "stream-take" '(1 2)
       (stream->list
        (stream-take 2
                     (stream-cons 1 (stream-cons 2
                                                 (stream-cons 3 stream-null))))))

;;; --- 10.6 hash tables: the (rnrs hashtables) layer ----------------
(check "hashtable-eq" '(1 #t 1)
       (let ((h (make-eq-hashtable)))
         (hashtable-set! h 'a 1)
         (list (hashtable-ref h 'a #f)
               (hashtable-contains? h 'a)
               (hashtable-size h))))
(check "hashtable-eqv" 'x
       (let ((h (make-eqv-hashtable)))
         (hashtable-set! h 2 'x)
         (hashtable-ref h 2 #f)))
(check "hashtable-custom" 'v
       (let ((h (make-hashtable (lambda (k) (modulo k 10)) =)))
         (hashtable-set! h 12 'v)
         (hashtable-ref h 12 #f)))
(check "hashtable-keys" '(1 a)
       (let ((h (make-eq-hashtable)))
         (hashtable-set! h 'a 1)
         (let ((keys (hashtable-keys h)))
           (list (vector-length keys) (vector-ref keys 0)))))
(check "hashtable-clear!" 0
       (let ((h (make-eq-hashtable)))
         (hashtable-set! h 'a 1)
         (hashtable-clear! h)
         (hashtable-size h)))
(check "hashtable-copy" '(1 #t)
       (let ((h (make-eq-hashtable)))
         (hashtable-set! h 'a 1)
         (let ((c (hashtable-copy h)))
           (list (hashtable-size c) (hashtable-contains? c 'a)))))

;;; --- 9.4 character equality ----------------------------------------
(check "char=?" #t (char=? #\a #\a))
(check "char=?-false" #f (char=? #\a #\b))

;;; --- 9.5 the two string constructors -------------------------------
(check "string-from-chars" "ab" (string #\a #\b))
;; (string s) takes characters, not strings; passing a string is a type
;; error, which is why compiled modules use string-append (9.5).
(check-error "string-from-string-is-error"
             (lambda () (string "x")))

;;; --- 9.1 B-25: exact complex is made inexact -----------------------
;; Regression test: exact->inexact must convert a Complex to an inexact
;; value, not return the exact object unchanged.
(check "B-25-complex-not-exact" #f
       (exact? (exact->inexact 1+2i)))
(check "B-25-complex-inexact" #t
       (inexact? (exact->inexact 1+2i)))

;;; --- 10.2 remaining vector/bytevector procedures -------------------
(check "bytevector-copy!" #u8(9 2 3)
       (let ((b (bytevector 1 2 3)))
         (bytevector-copy! b 0 (bytevector 9))
         b))

;;; --- 10.4 remaining array procedures ------------------------------
(check "array->vector" #(9 9)
       (array->vector (make-array (shape 0 2) 9)))
(check "array-fill!" 5
       (let ((a (make-array (shape 0 3) 0)))
         (array-fill! a 5)
         (array-ref a 2)))
;; array-copy! takes destination first, then source.
(check "array-copy!" 1
       (let ((dst (make-array (shape 0 2) 0))
             (src (make-array (shape 0 2) 1)))
         (array-copy! dst src)
         (array-ref dst 0)))
;; share-array's mapper receives the new indices and returns the old ones.
(check "share-array" 'x
       (let* ((a (make-array (shape 0 2 0 3) 0))
              (shared (share-array a (shape 0 2 0 3)
                                   (lambda (i j) (values i j)))))
         (array-set! a 1 2 'x)
         (array-ref shared 1 2)))

;;; --- 6.1 fold-left from (rnrs lists) -------------------------------
(import (only (rnrs lists) fold-left))
(check "rnrs-fold-left" 6 (fold-left + 0 '(1 2 3)))

(finish!)
