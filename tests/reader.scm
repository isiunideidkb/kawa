;;; The class-file reader: gnu.bytecode.ClassFileInput.
;;;
;;; Run by `ant test-reader`.  The writer is covered end to end by
;;; tests/compile (a file written, then loaded by the JVM); the reader had
;;; no in-tree caller and no test at all.  This file drives the four public
;;; entry points from Scheme and checks the namespace policy documented in
;;; USER-MANUAL 22.3-22.4 and INTERNAL-MANUAL 21:
;;;
;;;   readClassType(InputStream)          policy on
;;;   readClassType(InputStream, boolean) policy on or off
;;;   readClassType(byte[], boolean)      in-memory form
;;;   readClassTypeRaw(byte[])            parse only
;;;
;;; The class files used here are (a) real classes from the running tree,
;;; read through the system class loader, and (b) tiny classes built with
;;; ASM in memory, so the collision rule can be exercised without writing
;;; files.  Nothing here loads the classes it reads; only the classic
;;; DataInputStream parser runs.

(load "tests/harness.scm")

;;; ---------------------------------------------------------------------
;;; Helpers.
;;; ---------------------------------------------------------------------

;; Read a class file that the running JVM can find as a resource.  The
;; test fork has the build classes and the five ASM jars on its class
;; path (kawa.run.classpath), so both kinds of name resolve.
(define (class-resource-bytes name)
  (let ((in (java.lang.ClassLoader:getSystemResourceAsStream name)))
    (if in
        (let ((out (java.io.ByteArrayOutputStream)))
          (let loop ((b (invoke in 'read)))
            (if (>= b 0)
                (begin
                  (invoke out 'write b)
                  (loop (invoke in 'read)))
                #!void))
          (invoke out 'toByteArray))
        (error "class resource not found" name))))

;; The byte[] overload of readClassType has to be selected explicitly:
;; with an untyped argument, Kawa may pick the (InputStream, boolean)
;; overload and the class cast fails at run time.  A typed local tells
;; the compiler which one is meant.
(define (class-resource-stream name)
  (java.io.ByteArrayInputStream (class-resource-bytes name)))

(define (read-bytes bytes relocate)
  (let ((b ::byte[] bytes))
    (gnu.bytecode.ClassFileInput:readClassType b relocate)))

;; Build one class file with ASM.  SPEC is a list of (KIND NAME ...)
;; entries: ('method name descriptor) adds an instance method whose body
;; is `return null` or `return` depending on the descriptor, ('field name
;; descriptor) adds a public field.  The version is 52 (Java 8), the same
;; major version this tree writes (USER-MANUAL 22.2).
(define (asm-class-bytes internal-name access spec)
  (let ((writer (org.objectweb.asm.ClassWriter 0)))
    (invoke writer 'visit
            (static-field org.objectweb.asm.Opcodes 'V1_8)
            access
            internal-name
            #!null
            "java/lang/Object"
            #!null)
    (for-each
     (lambda (entry)
       (case (car entry)
         ((field)
          (invoke writer 'visitField
                  (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                  (cadr entry)
                  (caddr entry)
                  #!null
                  #!null))
         ((method)
          (let ((mv (invoke writer 'visitMethod
                            (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                            (cadr entry)
                            (caddr entry)
                            #!null
                            #!null)))
            (invoke mv 'visitCode)
            (if (string=? (caddr entry) "()V")
                (invoke mv 'visitInsn
                        (static-field org.objectweb.asm.Opcodes 'RETURN))
                (begin
                  (invoke mv 'visitInsn
                          (static-field org.objectweb.asm.Opcodes 'ACONST_NULL))
                  (invoke mv 'visitInsn
                          (static-field org.objectweb.asm.Opcodes 'ARETURN))))
            (invoke mv 'visitMaxs 1 1)
            (invoke mv 'visitEnd)))
         (else
          (error "unknown ASM class entry" entry))))
     spec)
    (invoke writer 'visitEnd)
    (invoke writer 'toByteArray)))

(define (plain-class-bytes internal-name)
  (asm-class-bytes internal-name
                   (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                   '((method "run" "()V"))))

;; ---------------------------------------------------------------------
;; 1. readClassTypeRaw: the file is parsed exactly as it is.
;; ---------------------------------------------------------------------

(define raw
  (gnu.bytecode.ClassFileInput:readClassTypeRaw
   (class-resource-bytes "gnu/bytecode/ClassType.class")))

(check "reader-raw-name" "gnu.bytecode.ClassType" (invoke raw 'getName))
(check "reader-raw-super" "gnu.bytecode.ObjectType"
       (invoke (invoke raw 'getSuperclass) 'getName))
(check-true "reader-raw-has-fields" (> (invoke raw 'getFieldCount) 0))
(check-true "reader-raw-has-methods" (> (invoke raw 'getMethodCount) 0))
(check "reader-raw-major-version" 52 (invoke raw 'getClassfileMajorVersion))
(check-true "reader-raw-is-public"
            (= 1 (bitwise-and (invoke raw 'getModifiers) 1)))
(check "reader-raw-not-interface" #f (invoke raw 'isInterface))
(check-true "reader-raw-declared-method"
            (invoke raw 'getDeclaredMethod "getSimpleName" 0))
(check "reader-raw-method-name" "getSimpleName"
       (invoke (invoke raw 'getDeclaredMethod "getSimpleName" 0) 'getName))

;; ---------------------------------------------------------------------
;; 2. Policy off (second argument #false): same name, same super type.
;; ---------------------------------------------------------------------

(define policy-off
  (gnu.bytecode.ClassFileInput:readClassType
   (class-resource-stream "gnu/bytecode/ClassType.class")
   #f))

(check "reader-off-name" "gnu.bytecode.ClassType" (invoke policy-off 'getName))
(check "reader-off-super" "gnu.bytecode.ObjectType"
       (invoke (invoke policy-off 'getSuperclass) 'getName))
(check "reader-off-method-count"
       (invoke raw 'getMethodCount)
       (invoke policy-off 'getMethodCount))

;; ---------------------------------------------------------------------
;; 3. Policy on (the one-argument entry point): every non-platform class
;;    is filed under gnu.kawa.runtime.<original> (USER-MANUAL 22.4).
;; ---------------------------------------------------------------------

(define policy-on
  (gnu.bytecode.ClassFileInput:readClassType
   (class-resource-stream "gnu/bytecode/ClassType.class")))

(check "reader-on-name"
       "gnu.kawa.runtime.gnu.bytecode.ClassType"
       (invoke policy-on 'getName))
(check "reader-on-super"
       "gnu.kawa.runtime.gnu.bytecode.ObjectType"
       (invoke (invoke policy-on 'getSuperclass) 'getName))
(check "reader-on-method-count"
       (invoke raw 'getMethodCount)
       (invoke policy-on 'getMethodCount))
(check-true "reader-on-declared-method"
            (invoke policy-on 'getDeclaredMethod "getSimpleName" 0))

;; A second read of the same bytes must not invent a second name; the
;; policy is stable when there is no collision.
(check "reader-on-name-stable"
       (invoke policy-on 'getName)
       (invoke (gnu.bytecode.ClassFileInput:readClassType
                (class-resource-stream "gnu/bytecode/ClassType.class"))
               'getName))

;; ---------------------------------------------------------------------
;; 4. Platform names are never relocated (INTERNAL-MANUAL 21.5).
;; ---------------------------------------------------------------------

(define platform-string
  (gnu.bytecode.ClassFileInput:readClassType
   (class-resource-stream "java/lang/String.class")))

(check "reader-platform-string-name" "java.lang.String"
       (invoke platform-string 'getName))
(check "reader-platform-string-super" "java.lang.Object"
       (invoke (invoke platform-string 'getSuperclass) 'getName))

;; ASM's own package is on the platform list as well.
(check "reader-platform-asm-name" "org.objectweb.asm.Opcodes"
       (invoke (gnu.bytecode.ClassFileInput:readClassType
                (class-resource-stream "org/objectweb/asm/Opcodes.class"))
               'getName))

;; ---------------------------------------------------------------------
;; 5. In-memory class files built with ASM: raw, policy off, policy on.
;; ---------------------------------------------------------------------

(define generated (plain-class-bytes "probe/ReaderThing"))

(check "reader-generated-raw-name" "probe.ReaderThing"
       (invoke (gnu.bytecode.ClassFileInput:readClassTypeRaw generated)
               'getName))
(check "reader-generated-off-name" "probe.ReaderThing"
       (invoke (read-bytes generated #f)
               'getName))
(check "reader-generated-on-name" "gnu.kawa.runtime.probe.ReaderThing"
       (invoke (read-bytes generated #t)
               'getName))

;; A field survives the round trip with its name, type and count.
(define field-class
  (gnu.bytecode.ClassFileInput:readClassTypeRaw
   (asm-class-bytes "probe/ReaderField"
                    (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                    '((field "value" "I")))))

(check "reader-field-count" 1 (invoke field-class 'getFieldCount))
(check "reader-field-name" "value"
       (invoke (invoke field-class 'getDeclaredField "value") 'getName))
(check "reader-field-type" "int"
       (invoke (invoke (invoke field-class 'getDeclaredField "value")
                       'getType)
               'getName))

;; The interface bit is part of the model, not only of the raw bytes.
(define interface-class
  (gnu.bytecode.ClassFileInput:readClassTypeRaw
   (asm-class-bytes "probe/ReaderInterface"
                    (+ (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                       (static-field org.objectweb.asm.Opcodes 'ACC_INTERFACE)
                       (static-field org.objectweb.asm.Opcodes 'ACC_ABSTRACT))
                    '())))

(check "reader-interface-flag" #t (invoke interface-class 'isInterface))
(check "reader-interface-access-bit" #x200
       (bitwise-and (invoke interface-class 'getModifiers) #x200))
;; getInterfaces answers null when the class implements none; the
;; reader stores the empty list as null rather than as a zero-length array.
(check "reader-interface-count" 0
       (let ((interfaces (invoke interface-class 'getInterfaces)))
         (if interfaces
             (java.lang.reflect.Array:getLength interfaces)
             0)))

;; ---------------------------------------------------------------------
;; 6. The collision rule (INTERNAL-MANUAL 21.4): same name, different
;;    shape gets the next $_N name; the first class keeps its name.
;; ---------------------------------------------------------------------

(define collision-a
  (read-bytes
   (asm-class-bytes "probe/Collision"
                    (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                    '((method "first" "()V")))
   #t))

(define collision-b
  (read-bytes
   (asm-class-bytes "probe/Collision"
                    (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                    '((method "second" "()V")))
   #t))

(check "reader-collision-first-name" "gnu.kawa.runtime.probe.Collision"
       (invoke collision-a 'getName))
(check "reader-collision-second-name" "gnu.kawa.runtime.probe.Collision$_1"
       (invoke collision-b 'getName))
(check-true "reader-collision-first-method"
            (invoke collision-a 'getDeclaredMethod "first" 0))
(check-true "reader-collision-second-method"
            (invoke collision-b 'getDeclaredMethod "second" 0))

;; ---------------------------------------------------------------------
;; 7. Bad input fails with ClassFormatError, not with an internal
;;    exception from the parser (the entry points wrap ASM's
;;    IllegalArgumentException as well).
;; ---------------------------------------------------------------------

(define (bytes-of-string str)
  (let* ((n (string-length str))
         (b (byte[] length: n)))
    (do ((i 0 (+ i 1)))
        ((= i n))
      (set! (b i) (char->integer (string-ref str i))))
    b))

(check-error "reader-raw-garbage"
             (lambda ()
               (gnu.bytecode.ClassFileInput:readClassTypeRaw
                (bytes-of-string "not a class file"))))

(check-error "reader-policy-garbage"
             (lambda ()
               (read-bytes (bytes-of-string "not a class file") #t)))

(check-error "reader-empty-stream"
             (lambda ()
               (gnu.bytecode.ClassFileInput:readClassType
                (java.io.ByteArrayInputStream
                 (let ((b (byte[] length: 0))) b)))))

;; ---------------------------------------------------------------------
;; 8. Documented limits B-23 and B-24 (USER-MANUAL 22.3-22.4).
;;
;; B-23: registration is skipped for every namespace name, so a second
;; policy read of the same bytes parses again.  The name is stable; the
;; object is not reused.
;; ---------------------------------------------------------------------

(define identity-bytes
  (asm-class-bytes "probe/IdentityClass"
                   (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                   '((method "self" "()Lprobe/IdentityClass;"))))
(define identity-first (read-bytes identity-bytes #t))
(define identity-second (read-bytes identity-bytes #t))

(check "reader-b23-name-stable"
       (invoke identity-first 'getName)
       (invoke identity-second 'getName))
(check "reader-b23-new-object" #f
       (eq? identity-first identity-second))

;; ---------------------------------------------------------------------
;; B-24: readClassTypeRaw does no explicit registration, but a descriptor
;; that mentions the class itself publishes an empty placeholder through
;; the normal type lookup.
;; ---------------------------------------------------------------------

(define raw-self-bytes
  (asm-class-bytes "probe/RawSelfPlaceholder"
                   (static-field org.objectweb.asm.Opcodes 'ACC_PUBLIC)
                   '((method "self" "()Lprobe/RawSelfPlaceholder;"))))
(define raw-self
  (gnu.bytecode.ClassFileInput:readClassTypeRaw raw-self-bytes))

(check "reader-b24-raw-name" "probe.RawSelfPlaceholder"
       (invoke raw-self 'getName))
(check "reader-b24-placeholder-methods" 0
       (invoke (gnu.bytecode.Type:lookupType "probe.RawSelfPlaceholder")
               'getMethodCount))

(finish!)
