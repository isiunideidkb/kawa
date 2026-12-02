;;; Java interoperability from Scheme (USER-MANUAL chapter 14).
;;;
;;; Run by `ant test-java`.  Everything here crosses the boundary between
;;; Scheme values and Java objects: static fields, constructors, instance
;;; and varargs methods, primitive and object arrays (including arrays of
;;; arrays), instanceof and casts, and the exception rules.  The emitted
;;; code for these forms also exercises the class writer, but this file
;;; is about the calls and conversions, not about class definitions; see
;;; tests/objects.scm and tests/reader.scm for those.

(load "tests/harness.scm")

;;; --- static fields and static methods ------------------------------
(check "java-static-field-int" 2147483647
       (static-field java.lang.Integer 'MAX_VALUE))
(check "java-static-field-boolean" #t
       (if (static-field java.lang.Boolean 'TRUE) #t #f))
(check "java-static-method" "ff"
       (java.lang.Integer:toHexString 255))
(check "java-static-method-parse" 42
       (java.lang.Integer:parseInt "42"))

;;; --- constructors, instance methods, varargs ------------------------
(check "java-constructor-method" 1
       (let ((list (java.util.ArrayList)))
         (invoke list 'add "x")
         (invoke list 'size)))
(check "java-constructor-with-capacity" 0
       (invoke (java.util.ArrayList 10) 'size))
(check "java-varargs-method" "a-b"
       (java.lang.String:format "%s-%s" "a" "b"))

;; A Java method on a string literal: the literal is a CharSequence,
;; and the call goes through the ordinary invoke path.
(check "java-invoke-on-string" 3 (invoke "abc" 'length))

;;; --- primitive arrays ----------------------------------------------
(define (primitive-arrays)
  (let ((ints (int[] length: 3))
        (longs (long[] length: 2))
        (doubles (double[] length: 2))
        (floats (float[] length: 2))
        (chars (char[] length: 2))
        (bytes (byte[] length: 2))
        (shorts (short[] length: 2))
        (bools (boolean[] length: 2)))
    (set! (ints 0) 7)
    (set! (longs 0) 1234567890123)
    (set! (doubles 0) 2.5)
    (set! (floats 0) 1.5)
    (set! (chars 0) #\Z)
    (set! (bytes 0) 100)
    (set! (shorts 0) 30000)
    (set! (bools 0) #t)
    (list (ints 0) (longs 0) (doubles 0) (floats 0) (chars 0)
          (bytes 0) (shorts 0) (bools 0))))

(define primitive-values (primitive-arrays))
(check "java-int-array" 7 (list-ref primitive-values 0))
(check "java-long-array" 1234567890123 (list-ref primitive-values 1))
(check "java-double-array" 2.5 (list-ref primitive-values 2))
(check "java-float-array" 1.5 (list-ref primitive-values 3))
(check "java-char-array" #\Z (list-ref primitive-values 4))
(check "java-byte-array" 100 (list-ref primitive-values 5))
(check "java-short-array" 30000 (list-ref primitive-values 6))
(check "java-boolean-array" #t (list-ref primitive-values 7))

(check "java-array-length" 3
       (java.lang.reflect.Array:getLength (int[] length: 3)))

;;; --- object arrays and arrays of arrays ----------------------------
(check "java-object-array" "b"
       (let ((a (java.lang.String[] length: 3)))
         (set! (a 0) "a")
         (set! (a 1) "b")
         (a 1)))

(check "java-multidim-array" "z"
       (let ((a (java.lang.String[][] length: 2)))
         (set! (a 0) (java.lang.String[] length: 2))
         (set! ((a 0) 1) "z")
         ((a 0) 1)))

(check "java-multidim-primitive-array" 9
       (let ((a (int[][] length: 2)))
         (set! (a 0) (int[] length: 2))
         (set! ((a 0) 0) 9)
         ((a 0) 0)))

;;; --- instanceof and casts ------------------------------------------
(check "java-instance-true" #t
       (instance? (java.util.ArrayList) java.util.List))
(check "java-instance-false" #f
       (instance? (java.util.ArrayList) java.util.Map))
(check "java-cast-object" "x" (as java.lang.Object "x"))

;;; --- exceptions -----------------------------------------------------
;; The first matching clause wins; NumberFormatException is a
;; RuntimeException, so the specific class has to come first.
(check "java-catch-specific" 'number-format
       (try-catch (java.lang.Integer:parseInt "x")
                  (e java.lang.NumberFormatException 'number-format)
                  (e java.lang.RuntimeException 'runtime)
                  (e java.lang.Throwable 'throwable)))

(check "java-catch-general" 'throwable
       (try-catch (throw (java.lang.Exception "boom"))
                  (e java.lang.NumberFormatException 'number-format)
                  (e java.lang.Throwable 'throwable)))

;; finally runs on the normal path and the return value is the body's.
(check "java-try-finally-value" 5
       (let ((ran #f))
         (let ((v (try-finally 5 (set! ran #t))))
           (if ran v 'finally-missing))))

(check "java-nested-try" 111
       (let ((s 0))
         (try-catch
          (begin
            (set! s 1)
            (try-catch (error "x")
                       (e java.lang.Throwable (set! s (+ s 10))))
            (set! s (+ s 100)))
          (e java.lang.Throwable 'outer))
         s))

;;; --- null, boxing and aliases --------------------------------------
(check "java-null-eq" #t (eq? #!null #!null))
(check "java-missing-map-key" #!null
       (invoke (java.util.HashMap) 'get "x"))
(check "java-boxed-value" 42
       (let ((boxed (java.lang.Integer:valueOf "42")))
         (invoke boxed 'intValue)))

(define-alias JInteger java.lang.Integer)
(check "java-define-alias" 42 (JInteger:parseInt "42"))

;;; --- USER-MANUAL 14.1: the explicit procedures --------------------
(check "java-make-constructor" 0
       (invoke (make java.util.ArrayList) 'size))
(check "java-invoke-static" 3.0
       (invoke-static java.lang.Math 'abs -3))
(check "java-static-method-overload" 7
       (java.lang.Integer:max 3 7))

;;; --- USER-MANUAL 14.1: fields by colon and by procedure -----------
(define-simple-class FieldHolder ()
  (v ::int init: 4)
  ((get) ::int v))

(define field-holder (FieldHolder))
(check "java-instance-field-colon" 4
       (let ((h (FieldHolder)))
         h:v))
(check "java-instance-field-set" 9
       (begin
         (set! field-holder:v 9)
         (field-holder:get)))
(check "java-instance-field-proc" 9
       (field field-holder 'v))

(define-simple-class StaticHolder ()
  (n ::int init-value: 2 allocation: 'static)
  ((get) ::int allocation: 'static n))

(check "java-static-field-colon" 2 StaticHolder:n)
(check "java-static-field-set" 5
       (begin
         (set! StaticHolder:n 5)
         (StaticHolder:get)))

;;; --- USER-MANUAL 14.3: #f is not #!null across the boundary -------
(define-simple-class NullCheck ()
  ((is-null (x ::java.lang.Object)) ::boolean allocation: 'static
   (eq? x #!null))
  ((is-false (x ::java.lang.Object)) ::boolean allocation: 'static
   (eq? x #f)))

(check "java-null-crosses" #t (NullCheck:is-null #!null))
(check "java-false-is-not-null" #f (NullCheck:is-null #f))
(check "java-false-crosses" #t (NullCheck:is-false #f))

;;; --- USER-MANUAL 14.3: throwing a Java exception ------------------
(check "java-primitive-throw" 'caught
       (try-catch (primitive-throw (java.lang.Exception "x"))
                  (e java.lang.Exception 'caught)))

;;; --- USER-MANUAL 4.6: deprecated-but-present colon forms ----------
(check "java-deprecated-new" "x" (java.lang.String:new "x"))
(check "java-deprecated-cast" "x" (java.lang.String:@ "x"))

;;; --- USER-MANUAL 14.4: the javax.script route ---------------------
(define script-engine
  (invoke (javax.script.ScriptEngineManager) 'getEngineByName "kawa"))

(check-true "java-script-engine-found" script-engine)
(check "java-script-engine-eval" 3
       (invoke script-engine 'eval "(+ 1 2)"))

;;; --- 14.1: set-field! is in the default environment ----------------
;; It used to be exported only by (kawa reflect), so the reference was
;; unbound unless imported.
(define-simple-class Settable ()
  (x ::int init: 0))

(check "java-set-field-default" 42
       (let ((o (Settable)))
         (set-field! o 'x 42)
         o:x))

;;; --- 14.1: an explicit array for a Java varargs constructor --------
;; ProcessBuilder has ProcessBuilder(String...) and (List<String>).
;; The JVM accepts a String[] for the variadic parameter directly.
(define pb-args (java.lang.String[] "echo" "hi"))
(check-true "java-varargs-explicit-array"
            (instance? (java.lang.ProcessBuilder pb-args)
                       java.lang.ProcessBuilder))

;;; --- 14.1/14.3: a null literal must not pick a primitive overload --
;; String.valueOf has int, boolean, char, Object, char[] and more.
(check "java-null-overload" "null"
       (java.lang.String:valueOf #!null))

(finish!)
