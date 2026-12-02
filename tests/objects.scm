;;; Classes, fields, methods, and bytecode shapes that stress the class
;;; emitter: constructors, static methods, primitive and object fields,
;;; interfaces, Java arrays, loops with jumps, exception tables, and
;;; typed return values.
;;;
;;; Run by `ant test-objects`.  Everything here is produced by
;;; define-simple-class, i.e. by ModuleExp/ClassType/CodeAttr, and leaves
;;; the JVM through AsmClassWriter: fields, methods, StackMapTable
;;; replay, exception table, and constant pool.  The first sanity check
;;; of the emitted bytes is that the JVM can load and call the class at
;;; all; `ant test-compile` repeats that check from a written .class file.
;;;
;;; The class syntax follows kawa/lib/ExceptionClasses.scm: fields are
;;; (name ::Type), methods are ((name arg::Type ...) ::ReturnType body),
;;; a constructor is (*init* arg::Type ...), and a static method adds
;;; allocation: 'static.

(load "tests/harness.scm")

;; define-enum is in kawa/lib/enums.scm; the library name is (kawa lib
;; enums), the same spelling the USER-MANUAL uses for kawa/lib modules.
(import (kawa lib enums))

;;; --- a plain class with a constructor and instance methods ---------
(define-simple-class Counter ()
  (count ::int)
  ((*init* start::int)
   (set! count start))
  ((get) ::int
   count)
  ((bump!) ::int
   (set! count (+ count 1))
   count)
  ((add n::int) ::int
   (set! count (+ count n))
   count))

(check "constructor-arg" 7
       (let ((c (Counter 7)))
         (c:get)))
(check "mutator-method" 8
       (let ((c (Counter 7)))
         (c:bump!)
         (c:get)))
(check "method-argument" 12
       (let ((c (Counter 2)))
         (c:add 10)
         (c:get)))

;;; --- static methods ------------------------------------------------
(define-simple-class Mathy ()
  ((twice x::int) ::int allocation: 'static
   (* 2 x))
  ((sum-to n::int) ::int allocation: 'static
   (let loop ((i 1) (s 0))
     (if (> i n)
         s
         (loop (+ i 1) (+ s i))))))

(check "static-method" 42 (Mathy:twice 21))
(check "static-method-loop" 55 (Mathy:sum-to 10))

;;; --- fields of several types, exception table in a method ----------
(define-simple-class Accum ()
  (total ::long)
  (scale ::double)
  (label ::java.lang.String)
  ((*init*)
   (set! total 0)
   (set! scale 1.5)
   (set! label "acc"))
  ((add n::long) ::long
   (set! total (+ total n))
   total)
  ((scaled) ::double (* total scale))
  ((tag) ::java.lang.String label)
  ((count-up limit::int) ::int
   (let loop ((i 0) (sum 0))
     (if (>= i limit)
         sum
         (loop (+ i 1)
               (+ sum (if (even? i) i 0))))))
  ((parse s::java.lang.String) ::int
   (try-catch (java.lang.Integer:parseInt s)
              (e java.lang.NumberFormatException -1))))

(check "long-field" 15
       (let ((a (Accum)))
         (a:add 10)
         (a:add 5)))
(check "double-field" 22.5
       (let ((a (Accum)))
         (a:add 15)
         (a:scaled)))
(check "object-field" "acc"
       (let ((a (Accum)))
         (a:tag)))
(check "method-loop-and-branch" 20
       (let ((a (Accum)))
         (a:count-up 10)))
(check "method-try-catch-ok" 42
       (let ((a (Accum)))
         (a:parse "42")))
(check "method-try-catch-caught" -1
       (let ((a (Accum)))
         (a:parse "not-a-number")))

;;; --- interface and implementing class -----------------------------
(define-simple-class Marker () interface: #t)

(define-simple-class Marked (Marker)
  ((tag) ::java.lang.String "marked"))

(check "interface-implementing-class" "marked"
       (let ((m (Marked)))
         (m:tag)))

;;; --- typed parameters and a typed if ------------------------------
(define-simple-class Chooser ()
  ((pick flag::boolean a::java.lang.String b::java.lang.String)
   ::java.lang.String
   (if flag a b)))

(check "typed-boolean-if" "x"
       (let ((c (Chooser)))
         (c:pick #t "x" "y")))
(check "typed-boolean-if-else" "y"
       (let ((c (Chooser)))
         (c:pick #f "x" "y")))

;;; --- several locals and a try-catch inside a loop -----------------
(define-simple-class Frames ()
  ((compute n::int) ::int
   (let ((total 0)
         (doubles 0)
         (message ::java.lang.String "m"))
     (do ((i 0 (+ i 1)))
         ((= i n))
       (try-catch
        (begin
          (set! total (+ total i))
          (if (even? i)
              (set! doubles (+ doubles (* i 2)))
              #!void)
          (if (> i 100)
              (error "too far" i)))
        (e java.lang.Throwable
           (set! message "caught"))))
     (+ total (string-length message)))))

(check "many-locals-and-try" 46
       (let ((f (Frames)))
         (f:compute 10)))

;;; --- Java arrays and aliases --------------------------------------
;; define-alias takes a name or a class, not an arbitrary expression
;; (an expression gives "invalid argument to location").  The form used
;; here is the one kawa/lib/arrays.scm uses for <array>.
(define-alias JInteger java.lang.Integer)
(check "define-alias" 42 (JInteger:parseInt "42"))

;; The array is a typed local, so (arr i) is a real array reference,
;; not a generic call.
(define (sum-squares-array (n ::int))
  (let ((arr (int[] length: n)))
    (do ((i 0 (+ i 1)))
        ((= i n))
      (set! (arr i) (* i i)))
    (let loop ((i 0) (s 0))
      (if (= i n)
          s
          (loop (+ i 1) (+ s (arr i)))))))

(check "int-array" 30 (sum-squares-array 5))

(define (second-string)
  (let ((a (java.lang.String[] length: 3)))
    (set! (a 0) "a")
    (set! (a 1) "b")
    (set! (a 2) "c")
    (a 1)))

(check "object-array" "b" (second-string))

;;; --- errors raised inside methods are real exceptions -------------
(define-simple-class Failer ()
  ((boom) (error "boom" 42)))

(check-error "method-error"
             (lambda ()
               (let ((f (Failer)))
                 (f:boom))))

;;; --- inheritance, overriding, and invoke-special -------------------
(define-simple-class Animal ()
  ((speak) ::java.lang.String
   "animal")
  ((describe n::int) ::java.lang.String
   (string-append "animal:" (number->string n))))

(define-simple-class Dog (Animal)
  ((speak) ::java.lang.String
   "dog")
  ;; invoke-special calls the inherited implementation, not the
  ;; override that is being compiled.
  ((describe n::int) ::java.lang.String
   (string-append "dog+"
                  (invoke-special Animal (this) 'describe n))))

(check "subclass-override" "dog"
       (let ((d (Dog)))
         (d:speak)))
(check "subclass-super-call" "dog+animal:3"
       (let ((d (Dog)))
         (d:describe 3)))
;; A variable of the super type must still dispatch to the override.
(check "virtual-dispatch" "dog"
       (let ((a ::Animal (Dog)))
         (a:speak)))

;;; --- an interface with an abstract method --------------------------
(define-simple-class Named () interface: #t
  ((name) ::java.lang.String #!abstract))

(define-simple-class Person (Named)
  ((name) ::java.lang.String
   "person"))

(check "interface-dispatch" "person"
       (let ((n ::Named (Person)))
         (n:name)))

;;; --- static fields and static methods -----------------------------
(define-simple-class StaticBox ()
  (counter ::int init-value: 5 allocation: 'static)
  ((get) ::int allocation: 'static
   counter)
  ((bump!) ::int allocation: 'static
   (set! counter (+ counter 1))
   counter))

(check "static-field-initial-value" 5 (StaticBox:get))
(check "static-field-mutation" 6
       (let ((ignored (StaticBox:bump!)))
         (StaticBox:get)))

;;; --- overload resolution ------------------------------------------
(define-simple-class OverloadBox ()
  ((pick x::int) ::java.lang.String
   "int")
  ((pick x::java.lang.String) ::java.lang.String
   "string"))

(check "overload-int" "int"
       (let ((o (OverloadBox)))
         (o:pick 3)))
(check "overload-string" "string"
       (let ((o (OverloadBox)))
         (o:pick "x")))

;;; --- rest arguments in a method -----------------------------------
(define-simple-class VarargsBox ()
  ((count first #!rest rest) ::int
   (+ 1 (length rest))))

(check "method-rest-args" 3
       (let ((v (VarargsBox)))
         (v:count 1 2 3)))

;;; --- try-finally inside a method ----------------------------------
(define-simple-class FinallyBox ()
  (runs ::int init-value: 0)
  ((work) ::int
   (try-finally 7 (set! runs (+ runs 1))))
  ((run-count) ::int
   runs))

(check "method-try-finally-value" 7
       (let ((f (FinallyBox)))
         (f:work)))
(check "method-try-finally-ran" 1
       (let ((f (FinallyBox)))
         (f:work)
         (f:run-count)))

;;; --- an array of arrays inside a method ---------------------------
(define-simple-class Grid ()
  ((cell) ::int
   (let ((a (int[][] length: 1)))
     (set! (a 0) (int[] length: 1))
     (set! ((a 0) 0) 11)
     ((a 0) 0))))

(check "method-multidim-array" 11
       (let ((g (Grid)))
         (g:cell)))

;;; --- anonymous class (object literal, USER-MANUAL 13.4) -----------
(check "anonymous-object" "anon"
       (let ((o (object (java.lang.Object)
                        ((toString) "anon"))))
         (invoke o 'toString)))

;;; --- enumeration type (USER-MANUAL 13.5) --------------------------
(define-enum Shade (Light Medium Dark))

(check "enum-values" '("Light" "Medium" "Dark")
       (map (lambda (e) (invoke e 'name))
            (vector->list (Shade:values))))
(check "enum-value-of" "Medium"
       (invoke (Shade:valueOf "Medium") 'name))
(check "enum-ordinal" 2
       (invoke Shade:Dark 'ordinal))
(check "enum-instance" #t
       (instance? Shade:Light Shade))

;;; --- USER-MANUAL 13.2: the three field initialisers ---------------
(define-simple-class FieldKinds ()
  (a ::int init: 3)
  (b ::int init-value: 5)
  (c ::java.lang.String init-form: (string-append "x" (number->string 1)))
  ((get-a) ::int a)
  ((get-b) ::int b)
  ((get-c) ::java.lang.String c))

(check "field-init" 3
       (let ((f (FieldKinds)))
         (f:get-a)))
(check "field-init-value" 5
       (let ((f (FieldKinds)))
         (f:get-b)))
(check "field-init-form" "x1"
       (let ((f (FieldKinds)))
         (f:get-c)))

;;; --- USER-MANUAL 13.2: class-name and access ----------------------
(define-simple-class CustomNamed ()
  class-name: "tests.CustomNamed"
  ((get) ::int 1))

(check "class-name" "tests.CustomNamed"
       (invoke (invoke (CustomNamed) 'getClass) 'getName))

(define-simple-class AccessBox ()
  (hidden ::int init-value: 7 access: 'private)
  (shown ::int init-value: 9 access: 'public)
  ((get-hidden) ::int hidden))

(check "private-field-read" 7
       (let ((a (AccessBox)))
         (a:get-hidden)))
(check "private-field-modifier" #t
       (let* ((a (AccessBox))
              (field (invoke (invoke a 'getClass)
                             'getDeclaredField "hidden")))
         (java.lang.reflect.Modifier:isPrivate (invoke field 'getModifiers))))
(check "public-field-modifier" #t
       (let* ((a (AccessBox))
              (field (invoke (invoke a 'getClass)
                             'getDeclaredField "shown")))
         (java.lang.reflect.Modifier:isPublic (invoke field 'getModifiers))))

;;; --- USER-MANUAL 13.2: the older define-class still works ---------
(define-class OldPoint ()
  (x ::int init: 1)
  ((get) ::int x))

(check "define-class-make" 1
       (let ((p (make OldPoint)))
         (p:get)))

;;; --- USER-MANUAL 13.4: anonymous class with fields and (this) -----
(check "anonymous-fields" '(7 14)
       (let ((o (object (java.lang.Object)
                        (n 7)
                        ((get) ::int n)
                        ((twice) ::int (* 2 n)))))
         (list (o:get) (o:twice))))

(check "anonymous-this" #t
       (let ((o (object (java.lang.Object)
                        ((self) (this)))))
         (eq? (invoke o 'self) o)))

;;; --- optional and rest arguments in class methods -------------------
;; A class method with #!optional declares one forwarding stub per
;; supported arity plus the real body.  The class path used to compile
;; only the body, leaving the stubs without a Code attribute, so defining
;; the class raised ClassFormatError ("Absent Code attribute").  These
;; checks cover instance, static, non-trivial-default, rest, optional
;; constructor, define-class and object-literal shapes of that fix.

(define-simple-class Opts ()
  (base ::int init: 10)
  ((f (a ::int) #!optional (b ::int 2)) ::int (+ a b base))
  ((g (a ::int) #!optional (b ::int (car (list 5))) (c ::int 7)) ::int
   (+ a b c))
  ((s (a ::int) #!optional (b ::int 100)) ::int allocation: 'static (+ a b))
  ((r (a ::int) #!rest rest) ::int (+ a (length rest)))
  ((m (a ::int) #!optional (b ::int 3) #!rest rest) ::int
   (+ a b (length rest))))

(define opts (Opts))
(check "optional-instance-default" 13 (opts:f 1))
(check "optional-instance-supplied" 14 (opts:f 1 3))
(check "optional-nontrivial-default" '(13 10 6)
       (list (opts:g 1) (opts:g 1 2) (opts:g 1 2 3)))
(check "optional-static" '(101 4)
       (list (Opts:s 1) (Opts:s 1 3)))
(check "rest-only" '(5 7)
       (list (opts:r 5) (opts:r 5 9 9)))
(check "optional-and-rest" '(4 3 5)
       (list (opts:m 1) (opts:m 1 2) (opts:m 1 2 9 9)))
(check-error "optional-too-few" (lambda () (opts:f)))

(define-simple-class OptCtor ()
  (seen ::int)
  ((*init* (a ::int) #!optional (b ::int 2)) (set! seen (+ a b)))
  ((get) ::int seen))

(check "optional-constructor-default" 3
       (let ((c (OptCtor 1))) (c:get)))
(check "optional-constructor-supplied" 4
       (let ((c (OptCtor 1 3))) (c:get)))

(define-class OldOpt ()
  (z ::int init: 10)
  ((f (a ::int) #!optional (b ::int 2)) ::int (+ a b z)))

(check "optional-define-class" '(13 14)
       (let ((o (make OldOpt)))
         (list (o:f 1) (o:f 1 3))))

(check "optional-object-literal" '(3 4)
       (let ((o (object (java.lang.Object)
                        ((f (a ::int) #!optional (b ::int 2)) ::int (+ a b)))))
         (list (o:f 1) (o:f 1 3))))

;;; --- explicit supplied-parameter name in a class method ------------
;; (name default supplied) marks the boolean.  PushApply used to count
;; the implicit $this$ declaration as parameter zero, so the first
;; optional parameter was mistaken for a supplied one; the body slot
;; then held the wrong Method and the class failed to load.  These use
;; a constant and a non-constant default.

(define-simple-class Supplied ()
  ((f (a ::int) #!optional (b ::int 2 b?)) ::int
   (+ a b (if b? 100 0)))
  ((g (a ::int) #!optional (b ::int (car (list 5)) b?)) ::int
   (+ a b (if b? 100 0))))

(define supplied (Supplied))
(check "optional-supplied-flag" '(3 104)
       (list (supplied:f 1) (supplied:f 1 3)))
(check "optional-supplied-nontrivial" '(6 104)
       (list (supplied:g 1) (supplied:g 1 3)))

(finish!)
