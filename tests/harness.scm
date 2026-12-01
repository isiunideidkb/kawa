;;; ---------------------------------------------------------------------
;;; Tiny check harness shared by the Scheme test programs in tests/.
;;;
;;; A test file starts with (load "tests/harness.scm"), runs checks, and
;;; ends with (finish!).  A failing check does not abort the file: the
;;; failure is counted and printed, and (finish!) raises a Scheme error
;;; when anything failed.  In batch mode an uncaught error makes
;;; kawa.repl exit with a non-zero status (USER-MANUAL.html, 3.5 Exit
;;; status), which is how the Ant targets detect a failure.
;;; ---------------------------------------------------------------------

(define tc-checks 0)
(define tc-failures 0)

(define (tc-report-failure name detail)
  (set! tc-failures (+ tc-failures 1))
  (display "FAIL ")
  (display name)
  (display " -> ")
  (write detail)
  (newline))

;; Numbers are compared by value and exactness, not by the Java class used
;; to represent them: a Java double returned from a method is a
;; java.lang.Double, while a literal 22.5 in a test file is a
;; gnu.math.DFloNum, and equal? on inexact numbers compares with .equals
;; (see gnu/kawa/functions/IsEqual.java, numberEquals), so it would call
;; those two "different" even though they are the same number.
(define (tc-same? expected actual)
  (if (and (number? expected) (number? actual))
      (and (eq? (exact? expected) (exact? actual))
           (= expected actual))
      (equal? expected actual)))

;; Compare with tc-same?; report both sides on a mismatch.
(define (check name expected actual)
  (set! tc-checks (+ tc-checks 1))
  (if (tc-same? expected actual)
      (begin (display "ok   ") (display name) (newline))
      (tc-report-failure name (list 'expected expected 'got actual))))

;; Check that a value is true.  Anything that is not #f counts.
(define (check-true name actual)
  (check name #t (if actual #t #f)))

;; Check that thunk raises something.  java.lang.Throwable catches both
;; Scheme errors and the exceptions Kawa itself throws.
(define (check-error name thunk)
  (set! tc-checks (+ tc-checks 1))
  (let ((raised (try-catch (begin (thunk) #f)
                           (ex java.lang.Throwable #t))))
    (if raised
        (begin (display "ok   ")
               (display name)
               (display " (raised an error as expected)")
               (newline))
        (tc-report-failure name '(expected an error)))))

;; Print the summary and fail the run when anything went wrong.
;; The error is what makes kawa.repl exit non-zero in batch mode.
(define (finish!)
  (display "---- ")
  (display tc-checks)
  (display " checks, ")
  (display tc-failures)
  (display " failures")
  (newline)
  (if (> tc-failures 0)
      (error "test failures" tc-failures)
      (begin
        (display "ALL CHECKS PASSED")
        (newline))))
