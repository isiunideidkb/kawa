;;; Core Scheme semantics: numbers, characters, strings, lists, vectors,
;;; control features, records, parameters, ports.
;;;
;;; Run by `ant test-core`.  Exercises the compiler and the runtime that
;;; the ASM rewrite touches: every expression below goes through
;;; CodeAttr (stack, locals, jumps, frames) before AsmClassWriter turns
;;; it into a class file; nothing here is loaded from a .class file, so a
;;; failure points at the emitter or at the runtime, not at the loader.

(load "tests/harness.scm")

;;; --- numbers -------------------------------------------------------
(check "add" 42 (+ 1 41))
(check "bignum" 1267650600228229401496703205376 (expt 2 100))
(check "rational" 1/2 (/ 1 2))
(check "rational-reduce" 1/2 2/4)
(check "exact->inexact" 0.5 (exact->inexact 1/2))
(check "quotient" 3 (quotient 17 5))
(check "remainder" 2 (remainder 17 5))
(check "modulo-negative" 2 (modulo -7 3))
(check "gcd" 6 (gcd 12 18))
(check "lcm" 12 (lcm 4 6))
(check "number->string-radix" "ff" (number->string 255 16))
(check "string->number-radix" 10 (string->number "1010" 2))
(check "abs" 5 (abs -5))
(check "expt-negative" 1/2 (expt 2 -1))
(check "max-mixed" 2.0 (max 1 2.0))
(check "zero?" #t (zero? 0))
(check "even?" #t (even? 4))

;;; --- characters and strings ---------------------------------------
(check "char->integer" 65 (char->integer #\A))
(check "integer->char" #\a (integer->char 97))
(check "char-upcase" #\A (char-upcase #\a))
(check "string-append" "foobar" (string-append "foo" "bar"))
(check "substring" "el" (substring "hello" 1 3))
(check "string-ref" #\b (string-ref "abc" 1))
(check "string-upcase" "ABC" (string-upcase "aBc"))
(check "string->list" '(#\a #\b) (string->list "ab"))
(check "list->string" "ab" (list->string '(#\a #\b)))
(check "string-length-empty" 0 (string-length ""))

;;; --- lists --------------------------------------------------------
(check "append" '(1 2 3) (append '(1 2) '(3)))
(check "reverse" '(3 2 1) (reverse '(1 2 3)))
(check "list-ref" 'b (list-ref '(a b c) 1))
(check "memv" '(2 3) (memv 2 '(1 2 3)))
(check "assv" '(2 . b) (assv 2 '((1 . a) (2 . b))))
(check "map-two-lists" '(11 22) (map + '(1 2) '(10 20)))
(check "length" 3 (length '(1 2 3)))
(check "list?" #t (list? '(1 2)))

;;; --- vectors ------------------------------------------------------
(check "vector-ref" 2 (vector-ref #(1 2 3) 1))
(check "vector->list" '(1 2) (vector->list #(1 2)))
(check "vector-fill!" #(7 7 7)
       (let ((v (make-vector 3 0)))
         (vector-fill! v 7)
         v))

;;; --- control ------------------------------------------------------
(check "named-let" 10
       (let loop ((i 0) (s 0))
         (if (= i 5) s (loop (+ i 1) (+ s i)))))
(check "do-loop" 10
       (do ((i 0 (+ i 1))
            (s 0 (+ s i)))
           ((= i 5) s)))
(check "case" 'two
       (case 2
         ((1) 'one)
         ((2 3) 'two)
         (else 'other)))
(check "cond-arrow" 'b
       (cond ((assv 2 '((1 . a) (2 . b))) => cdr)
             (else 'none)))
(check "values" 3
       (call-with-values (lambda () (values 1 2)) +))
(check "dynamic-wind" '(before body after)
       (let ((log '()))
         (dynamic-wind
             (lambda () (set! log (cons 'before log)))
             (lambda () (set! log (cons 'body log)))
             (lambda () (set! log (cons 'after log))))
         (reverse log)))
(check "when" 'yes (when #t 'yes))
(check "unless" 'yes (unless #f 'yes))

;; Tail calls must not grow the stack; 100000 iterations would overflow
;; a non-tail implementation.
(check "tail-loop" 100000
       (let loop ((i 0))
         (if (< i 100000) (loop (+ i 1)) i)))

;;; --- parameters ---------------------------------------------------
(define tc-param (make-parameter 10))
(check "parameterize" 20 (parameterize ((tc-param 20)) (tc-param)))
(check "parameter-restore" 10 (tc-param))

;;; --- case-lambda and syntax-rules ---------------------------------
(define tc-case-lambda
  (case-lambda
    ((x) (list x))
    ((x y) (list x y))))
(check "case-lambda-1" '(5) (tc-case-lambda 5))
(check "case-lambda-2" '(5 6) (tc-case-lambda 5 6))

(define-syntax tc-swap!
  (syntax-rules ()
    ((_ a b) (let ((tmp a)) (set! a b) (set! b tmp)))))

(check "syntax-rules" '(2 1)
       (let ((x 1) (y 2))
         (tc-swap! x y)
         (list x y)))

;;; --- records ------------------------------------------------------
(define-record-type <tc-pare>
  (tc-kons x y)
  tc-pare?
  (x tc-kar)
  (y tc-kdr))

(check "record?" #t (tc-pare? (tc-kons 1 2)))
(check "record-field" 1 (tc-kar (tc-kons 1 2)))

;;; --- ports and formatting -----------------------------------------
(check "string-port" "(1 2)"
       (let ((out (open-output-string)))
         (write '(1 2) out)
         (get-output-string out)))
(check "format" "1/2" (format #f "~a/~a" 1 2))

;; A mark on a string port has to survive a read that crosses the gap of
;; an FString (created by delete).  reset() used to restore a buffer
;; offset belonging to the fragment current at mark time; after fill()
;; moved to another fragment, that offset pointed into the gap or at
;; unrelated characters.  See gnu/kawa/io/CharArrayInPort.java.
(check "string-port-mark-across-gap" '(#\b #\e #\f #\b #\e #\f)
       (let ((s (string-copy "abcdef")))
         (s:delete 2 4)                   ; "abef", with a gap after #\b
         (let ((p (open-input-string s)))
           (read-char p)                  ; #\a
           (p:mark 10)
           (let ((a (read-char p))
                 (b (read-char p))
                 (c (read-char p)))
             (p:reset)
             (list a b c
                   (read-char p) (read-char p) (read-char p))))))

;;; --- USER-MANUAL 5.1: only #f is false ----------------------------
(check "zero-is-true" 'true (if 0 'true 'false))
(check "empty-list-is-true" 'true (if '() 'true 'false))
(check "and-value" 2 (and 1 2))
(check "or-value" 3 (or #f 3))

;;; --- USER-MANUAL 5.2: definition and binding forms ----------------
(define-constant tc-constant 10)
(check "define-constant" 10 tc-constant)

(define tc-fluid 1)
(check "fluid-let-inside" 2
       (fluid-let ((tc-fluid 2)) tc-fluid))
(check "fluid-let-restores" 1 tc-fluid)

(check "letrec" #t
       (letrec ((ev (lambda (n) (if (= n 0) #t (od (- n 1)))))
                (od (lambda (n) (if (= n 0) #f (ev (- n 1))))))
         (ev 10)))
(check "letrec*" 2
       (letrec* ((a 1) (b (+ a 1))) b))
(check "define-values" '(1 2)
       (begin
         (define-values (dv-a dv-b) (values 1 2))
         (list dv-a dv-b)))
(check "receive" '(3 4)
       (receive (r-a r-b) (values 3 4)
         (list r-a r-b)))

;;; --- USER-MANUAL 5.3: promises ------------------------------------
(check "delay-force" 5 (force (delay-force (delay 5))))
;; A blank promise returns #!null and does not memoise a value.
(check "blank-promise" #t
       (eq? (force (make-promise #!null)) #!null))

;;; --- USER-MANUAL 6.2: multiple values -----------------------------
(check "zero-values" '()
       (call-with-values (lambda () (values)) list))
(check "zero-values-is-void" #t
       (eq? (call-with-values (lambda () (values))
                              (lambda () #!void))
            #!void))

;;; --- USER-MANUAL 6.3: continuations and dynamic-wind --------------
(check "call/cc-escape" 41
       (call-with-current-continuation
        (lambda (k) (+ 1 (k 41)))))
;; Leaving the body through the continuation still runs the after thunk.
(check "dynamic-wind-on-escape" '(escaped (before after))
       (let ((log '()))
         (list
          (call-with-current-continuation
           (lambda (k)
             (dynamic-wind
                 (lambda () (set! log (cons 'before log)))
                 (lambda () (k 'escaped))
                 (lambda () (set! log (cons 'after log))))))
          (reverse log))))

;;; --- USER-MANUAL 11.1: eval and environments ----------------------
(check "eval-scheme-report-environment" 3
       (eval '(+ 1 2) (scheme-report-environment 5)))
;; null-environment has the syntax of R5RS but no procedure bindings, so
;; a special form evaluates and a variable does not.
(check "null-environment-syntax" 1
       (eval '(if #t 1 2) (null-environment 5)))
(check "environment-import-set" 12
       (eval '(* 3 4) (environment '(scheme base))))
(check "environment-bound?" #t
       (environment-bound? (interaction-environment) 'car))

;;; --- USER-MANUAL 11.2: locations ----------------------------------
;; A location is a procedure: call it to read, set! through it to write.
(define tc-loc-x 1)
(define tc-loc (location tc-loc-x))
(check "location-read" 1 (tc-loc))
(check "location-write" 5
       (begin
         (set! (tc-loc) 5)
         tc-loc-x))

;;; --- USER-MANUAL 11.3: parameter converter ------------------------
(define tc-converted
  (make-parameter 10 (lambda (x) (* x 10))))
(check "parameter-converter-initial" 100 (tc-converted))
(check "parameter-converter-parameterize" 20
       (parameterize ((tc-converted 2)) (tc-converted)))
(check "parameter-converter-restored" 100 (tc-converted))

(finish!)
