;;; Compiled and then run as a class by `ant test-compile`.
;;;
;;; This file is copied to ${test.tmp}/Hello.scm, compiled with
;;;   kawa.repl -d <tmp> -T Hello -C <tmp>/Hello.scm
;;; into <tmp>/Hello.class, and then executed with
;;;   kawa.repl Hello
;;; where "Hello" is resolved through Class.forName against <tmp>.
;;;
;;; The point is that nothing here is interpreted: the JVM has to read
;;; and verify the class file that AsmClassWriter produced, including
;;; fields, static and instance methods, StackMapTable frames, the
;;; exception table, and the constant pool.  A malformed class file
;;; fails at class load time, before any check prints.
;;;
;;; The file is self-contained (it does not load the test harness)
;;; because it is compiled as a module; it prints one line per check and
;;; raises an error on the first failure, which makes kawa.repl exit
;;; with a non-zero status.

(define tc-passed 0)

(define (check name expected actual)
  (if (equal? expected actual)
      (begin
        (set! tc-passed (+ tc-passed 1))
        (display "ok   ")
        (display name)
        (newline))
      (error "compiled check failed" name expected actual)))

;;; A class defined inside the compiled module: the module class gets a
;;; field for the constructor's arguments, and Point becomes a separate
;;; class file written by the same writer.
(define-simple-class Point ()
  (x ::int)
  (y ::int)
  ((*init* xa::int ya::int)
   (set! x xa)
   (set! y ya))
  ((norm2) ::int
   (+ (* x x) (* y y)))
  ;; string-append, not (string ...): the latter builds a string out of
  ;; characters and casts each argument to gnu.text.Char.  The result is
  ;; a gnu.lists.IString, a CharSequence but not a java.lang.String.
  ((label) ::java.lang.CharSequence
   (string-append "(" (number->string x) "," (number->string y) ")")))

(check "compiled-constructor" 25
       (let ((p (Point 3 4)))
         (p:norm2)))
(check "compiled-method-returns-string" "(3,4)"
       (let ((p (Point 3 4)))
         (p:label)))

;;; A loop with a jump back edge, compiled to a static method of the
;;; module class.
(check "compiled-loop" 55
       (let loop ((i 1) (s 0))
         (if (> i 10)
             s
             (loop (+ i 1) (+ s i)))))

;;; Java arrays inside a compiled method.  a[i] = i*2, so a[0..3] are
;;; 0, 2, 4, 6 and their sum is 12.
(check "compiled-array" 12
       (let ((a (int[] length: 4)))
         (do ((i 0 (+ i 1)))
             ((= i 4))
           (set! (a i) (* i 2)))
         (+ (a 0) (a 1) (a 2) (a 3))))

;;; Exception table inside a compiled method.
(check "compiled-exception" -1
       (try-catch (java.lang.Integer:parseInt "zz")
                  (e java.lang.NumberFormatException -1)))

(display "compiled module: ")
(display tc-passed)
(display " checks passed")
(newline)
