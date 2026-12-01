;;; Lexical and datum syntax, macros, symbols/keywords, procedure
;;; argument lists, and library import forms.
;;;
;;; Run by `ant test-syntax`.  Every check names the USER-MANUAL section
;;; it comes from; the source of truth is the manual, not upstream Kawa.
;;; Things the manual describes but this tree does not implement (the
;;; bracket operator, the rank-literal spelling #2#, path->string) are
;;; deliberately not asserted here.

(load "tests/harness.scm")

(import (kawa lib files))

;;; --- 4.1 comments and reader directives ----------------------------
;; A shebang is skipped only at the start of a port; a trailing
;; backslash continues the skipped header (4.1, 3.4).
(check "shebang-at-start" 42
       (read (open-input-string "#!/usr/bin/kawa\n42")))
(check "shebang-continuation" 43
       (read (open-input-string "#!/usr/bin/kawa \\\n--flag\n43")))
(check "nested-block-comment" 2
       (begin #| outer #| inner |# still outer |# 2))
(check "datum-comment" 1
       (begin #;(+ 1 2) 1))
(check "fold-case-directive" 'abc
       (read (open-input-string "#!fold-case\nABC")))

;;; --- 4.2 identifiers -----------------------------------------------
(check "bar-quoted-identifier" "hello world"
       (symbol->string '|hello world|))
(check "backslash-identifier" #t
       (eq? 'H\ello 'Hello))
;; \x<hex>; is an inline escape in identifiers as well as strings (4.2).
(check "hex-escape-identifier" "helloWorld"
       (symbol->string 'hello\x57;orld))

;;; --- 4.3 numbers ----------------------------------------------------
(check "radix-hex" 26 #x1A)
(check "radix-binary" 10 #b1010)
(check "exactness-prefix-exact" 3/2 #e1.5)
(check "exactness-prefix-inexact" 3.0 #i3)
(check "rational-literal" 1/2 2/4)
(check "exponent-marker" 1200.0 12e2)
(check "float-exponent" 1200.0 12f2)
(check "double-exponent" 1200.0 12d2)
(check "bigdecimal-exponent" 1200.0 12l2)
(check "prefixes-both-orders-a" 16 #e#x10)
(check "prefixes-both-orders-b" 16 #x#e10)
(check "complex-literal-real" 3 (real-part 3+4i))
(check "complex-literal-imag" 4 (imag-part 3+4i))
(check "exactness-value-not-class" #t (exact? 1))
(check "exactness-inexact" #f (exact? 1.0))
(check "quotient-truncates" -2 (quotient -7 3))
(check "remainder-sign-of-dividend" -1 (remainder -7 3))
(check "modulo-sign-of-divisor" 2 (modulo -7 3))
(check "exact-rational-sum" 5/6 (+ 1/2 1/3))
(check "mixed-promotes-inexact" 1.0 (+ 1/2 0.5))
(check "inexact-to-exact" 1/2 (inexact->exact 0.5))

;;; --- 4.5 hash-prefixed forms ---------------------------------------
(check "uniform-u8-ref" 255
       (u8vector-ref #u8(1 2 255) 2))
(check "uniform-u8-length" 3
       (u8vector-length #u8(1 2 255)))
(check "uniform-s8-ref" -2
       (s8vector-ref #s8(1 -2 127) 1))
(check "uniform-f32-ref" 1.5
       (f32vector-ref #f32(1.5 2.5) 0))
(check "uniform-f64-ref" 2.5
       (f64vector-ref #f64(1.5 2.5) 1))
(check "keyword-literal" #t (keyword? '#:foo))
(check "keyword-name-literal" "foo" (keyword->string '#:foo))
(check "keyword-self-eq" #t (eq? 'foo: 'foo:))
;; #/regex/ is read as a java.util.regex.Pattern (4.5, 9.7).
(check "regex-literal" #t
       (let ((pattern #/ab+/))
         (invoke (invoke pattern 'matcher "xabbx") 'find)))
;; Rank-2 array literal.  The manual's prose spells this #2#, but the
;; reader reads #2# as a datum label back-reference; the working spelling
;; is #2a, which the existing tests already use.
(check "array-literal" 3
       (array-ref #2a((1 2) (3 4)) 1 0))

;;; --- 4.6 colon notation --------------------------------------------
(check "colon-static-field" 2147483647
       java.lang.Integer:MAX_VALUE)
(check "colon-array-length" 3
       (let ((a (int[] length: 3)))
         a:length))
(check "colon-cast" "x" (java.lang.String:@ "x"))
(check "colon-namespace-method" 7
       (let ()
         (define-namespace NS "class:java.lang.Integer")
         (NS:parseInt "7")))

;;; --- 4.5 named constructors ----------------------------------------
(check "named-constructor-filepath" "/tmp/z"
       (format #f "~a" (filepath "/tmp/z")))
(check "named-constructor-path" #t (path? (path "/tmp/q")))
(check "named-constructor-uri-host" "x"
       (path-host (URI "https://x/y")))
(check "named-constructor-uri-scheme" "https"
       (path-scheme (URI "https://x/y")))
(check "named-constructor-namespace" "#,(namespace \"foo\")"
       (format #f "~a" (namespace "foo")))
;; (symbol local-name uri prefix) creates a compound symbol (4.5).
(check "named-constructor-symbol" "p:a"
       (format #f "~a" (symbol "a" "http://x" "p")))
;; (duration string) parses an ISO-8601 duration (4.5).
(check "named-constructor-duration" "PT5S"
       (format #f "~a" (duration "PT5S")))

;;; --- 4.8 definitions inside a body ---------------------------------
;; The definitions are visible throughout the body, not only after their
;; textual position (the manual's own example).
(check "body-definitions" 45
       (let ((x 5))
         (define foo (lambda (y) (bar x y)))
         (define bar (lambda (a b) (+ (* a b) a)))
         (foo (+ x 3))))

;;; --- 4.9 macros -----------------------------------------------------
(check "let-syntax" 5
       (let-syntax ((add1 (syntax-rules () ((_ x) (+ x 1)))))
         (add1 4)))
(check "letrec-syntax" 6
       (letrec-syntax ((twice (syntax-rules () ((_ x) (* 2 x)))))
         (twice 3)))
(check "define-macro" 6
       (begin
         (define-macro (manual-inc x) `(+ ,x 1))
         (manual-inc 5)))
(define-syntax (manual-when form)
  (syntax-case form ()
    ((_ test body ...) #'(if test (begin body ...)))))
(check "syntax-case" 3 (manual-when #t 1 2 3))

;;; --- 4.10 conditional compilation ----------------------------------
(check "cond-expand-kawa" 'kawa
       (cond-expand (kawa 'kawa) (else 'other)))
;; On JDK 21, java-21 is present and the older java-N features are
;; treated as floors (4.10).
(check "cond-expand-java-21" 'yes
       (cond-expand (java-21 'yes) (else 'no)))
(check "cond-expand-java-6-floor" 'yes
       (cond-expand (java-6 'yes) (else 'no)))
(check "cond-expand-else" 'other
       (cond-expand (no-such-feature 'yes) (else 'other)))
(check "features-contain-kawa" #t
       (if (memq 'kawa (features)) #t #f))
(check "features-contain-r7rs" #t
       (if (memq 'r7rs (features)) #t #f))
(provide 'manual-feature)
(check "provide-feature" 'yes
       (cond-expand (manual-feature 'yes) (else 'no)))

;;; --- 7 symbols, namespaces, keywords -------------------------------
(check "symbol-interned" #t (eq? 'a 'a))
(check "string-to-symbol" 'xy (string->symbol "xy"))
(check "symbol-to-string" "xy" (symbol->string 'xy))
(check "keyword-predicate" #t (keyword? 'foo:))
(check "keyword-name" "foo" (keyword->string 'foo:))
(check "compound-symbol-namespace" 7
       (let ()
         (define-namespace NS2 "class:java.lang.Integer")
         (NS2:parseInt "7")))

;;; --- 8 procedures and argument lists -------------------------------
(define (manual-formals a #!optional (b 10) #!rest rest #!key k)
  (list a b rest k))
(check "optional-default" '(1 10 () #f)
       (manual-formals 1))
(check "optional-supplied" '(1 2 () #f)
       (manual-formals 1 2))
(define (manual-key a #!key b c)
  (list a b c))
(check "keyword-binding" '(1 2 #f)
       (manual-key 1 b: 2))
(check "keyword-binding-other" '(1 #f 3)
       (manual-key 1 c: 3))
(check "apply-leading-arguments" 10
       (apply + 1 2 '(3 4)))
;; A dynamically applied procedure with the wrong count reports a match
;; error, which is a Java exception here.
(check-error "arity-error"
             (lambda ()
               ((dynamic (lambda (a b) a)) 1)))
(check "setter-procedure" #t
       (procedure? (setter car)))
(check "setter-works" '(9 2)
       (let ((p (list 1 2)))
         ((setter car) p 9)
         p))
(check "procedure-property" 'gee
       (let ((proc (lambda (x) x)))
         (set-procedure-property! proc 'name 'gee)
         (procedure-property proc 'name)))

;;; --- 15.2 R7RS libraries -------------------------------------------
(define-library (manual tools)
  (export twice)
  (import (scheme base))
  (begin
    (define (twice x) (+ x x))))
(import (manual tools))
(check "define-library-export" 8 (twice 4))

;;; --- 15.3 import sets ----------------------------------------------
(import (only (srfi 1) filter))
(check "import-only" '(1 3) (filter odd? '(1 2 3)))
(import (rename (srfi 1) (filter keep)))
(check "import-rename" '(1 3) (keep odd? '(1 2 3)))
(import (class java.util Map (HashMap HMap)))
(check "import-class" #t (instance? (HMap) java.util.Map))

;;; --- 7.4 special named constants -----------------------------------
(check "eof-object-identity" #t (eq? #!eof #!eof))
(check "null-identity" #t (eq? #!null #!null))

;;; --- 5.2 definition variants ---------------------------------------
(define-early-constant manual-early 21)
(check "define-early-constant" 21 manual-early)
(check "define-variable-accepted" #t
       (begin
         (define-variable manual-var ::int)
         #t))
(check "define-autoload-accepted" #t
       (begin
         (define-autoload manual-autoload "manual-autoload")
         #t))

;;; --- 8.1 rest parameters include keyword pairs ---------------------
;; The manual gives this exact example: rest is (2 b: 3), and b is 3.
(define (manual-rest-key a #!rest rest #!key b)
  (list a rest b))
(check "rest-includes-keywords" '(1 (2 b: 3) 3)
       (manual-rest-key 1 2 b: 3))

;;; --- 15.3 the remaining import sets --------------------------------
(import (prefix (srfi 1) p))
(check "import-prefix" '(1 3) (pfilter odd? '(1 2 3)))
(import (except (srfi 1) filter))
(check "import-except" '(0 1 2) (iota 3))

(finish!)
