;;; The command line: actions, options, exit status, compilation modes.
;;;
;;; Run by `ant test-cli`.  USER-MANUAL chapter 3 and 16 describe what
;;; each option does.  Each check starts a real second kawa.repl (or a
;;; compiled main class) with the same class path as this test, so it
;;; exercises argument parsing, the launcher path, exit status, and the
;;; class files written by -C in one go.

(load "tests/harness.scm")

;;; ---------------------------------------------------------------------
;;; Running a child JVM.
;;; ---------------------------------------------------------------------

(define (java-exe)
  (string-append (java.lang.System:getProperty "java.home") "/bin/java"))

(define (run-classpath)
  (java.lang.System:getProperty "java.class.path"))

(define (read-all in)
  (let ((out (java.io.ByteArrayOutputStream)))
    (let loop ((b (invoke in 'read)))
      (if (>= b 0)
          (begin
            (invoke out 'write b)
            (loop (invoke in 'read)))
          #!void))
    (invoke out 'toByteArray)))

;; Start java -cp CP CLASS ARGS..., wait, and return (code stdout stderr).
;; The command list is an ArrayList<String>.  ProcessBuilder(List<String>)
;; is used here; ProcessBuilder(String...) with an explicit String[] also
;; works now and is covered by tests/java.scm.
(define (run-java classpath-prefix class . args)
  (let* ((cp (string-append classpath-prefix ":" (run-classpath)))
         (all (cons (java-exe) (cons "-cp" (cons cp (cons class args)))))
         (cmd (java.util.ArrayList)))
    (for-each (lambda (x)
                (invoke cmd 'add (java.lang.String:valueOf x)))
              all)
    (let* ((pb (java.lang.ProcessBuilder cmd))
           (p (invoke pb 'start))
           (out (read-all (invoke p 'getInputStream)))
           (err (read-all (invoke p 'getErrorStream)))
           (code (invoke p 'waitFor)))
      (list code
            (java.lang.String out "UTF-8")
            (java.lang.String err "UTF-8")))))

(define (kawa-run . args)
  (apply run-java (cons "" (cons "kawa.repl" args))))

(define (code-of r) (list-ref r 0))
(define (out-of r) (list-ref r 1))
(define (err-of r) (list-ref r 2))

(define (text-contains? text needle)
  (invoke text 'contains needle))

(define (combined-contains? r needle)
  (or (text-contains? (out-of r) needle)
      (text-contains? (err-of r) needle)))

(define (write-text-file filename text)
  (let ((out (open-output-file filename)))
    (display text out)
    (close-output-port out)))

(define (delete-if-present filename)
  (invoke (java.nio.file.Files:deleteIfExists
           (java.nio.file.Paths:get filename))
          'toString))

;; Ensure the build's scratch directory exists.
(invoke (java.io.File "tmp/tests") 'mkdirs)

;;; ---------------------------------------------------------------------
;;; 3.2 basic actions and diagnostics.
;;; ---------------------------------------------------------------------

(define r-e (kawa-run "-e" "(begin (display (+ 1 2)) (newline))"))
(check "cli-e-exit" 0 (code-of r-e))
(check-true "cli-e-output" (text-contains? (out-of r-e) "3"))

(define r-version (kawa-run "--version"))
(check "cli-version-exit" 0 (code-of r-version))
(check-true "cli-version-output"
            (text-contains? (out-of r-version) "Kawa 3.1.1"))

(define r-help (kawa-run "--help"))
(check "cli-help-exit" 0 (code-of r-help))
(check-true "cli-help-output" (text-contains? (out-of r-help) "-e <expr>"))

;; Removed features still fail with a named message and a non-zero
;; status (3.2, 16.4).  The manual's 3.5 says 255; the checks accept any
;; non-zero status so a JVM that maps the exit differently still passes.
(define r-w (kawa-run "-w"))
(check-true "cli-w-nonzero" (> (code-of r-w) 0))
(check-true "cli-w-message" (combined-contains? r-w "not available"))

(define r-servlet (kawa-run "--servlet"))
(check-true "cli-servlet-nonzero" (> (code-of r-servlet) 0))
(check-true "cli-servlet-message"
            (combined-contains? r-servlet "not available"))

(define r-bad (kawa-run "--no-such-option"))
(check-true "cli-bad-option-nonzero" (> (code-of r-bad) 0))
(check-true "cli-bad-option-message"
            (combined-contains? r-bad "bad option"))

;;; ---------------------------------------------------------------------
;;; 3.4 --scriptN skips N header lines.  The number is attached to the
;;; option (the spaced --script N form is not accepted; see ERRATA).
;;; ---------------------------------------------------------------------

(define script-file "tmp/tests/CliScript.scm")
(write-text-file script-file
                 "header line\n(display \"script-ok\") (newline)\n")
(define r-script (kawa-run "--script1" script-file))
(check "cli-script-exit" 0 (code-of r-script))
(check-true "cli-script-output"
            (text-contains? (out-of r-script) "script-ok"))

;; The spaced form is also accepted when a file argument follows; a
;; bare "--script 3" still treats 3 as the file name.
(define r-script-spaced (kawa-run "--script" "1" script-file))
(check "cli-script-spaced-exit" 0 (code-of r-script-spaced))
(check-true "cli-script-spaced-output"
            (text-contains? (out-of r-script-spaced) "script-ok"))

;;; ---------------------------------------------------------------------
;;; 3.2 + 22.2 --target picks the class-file major version (44 + N).
;;; ---------------------------------------------------------------------

(define target-source "tmp/tests/CliTarget.scm")
(define target-class "tmp/tests/CliTarget.class")
(delete-if-present target-class)
(write-text-file target-source "(display \"target-ok\") (newline)\n")
(define r-target
  (kawa-run "-d" "tmp/tests" "-T" "CliTarget" "--target" "7"
            "-C" target-source))
(check "cli-target-exit" 0 (code-of r-target))
(check "cli-target-major-version" 51
       (let ((bytes ::byte[] (java.nio.file.Files:readAllBytes
                              (java.nio.file.Paths:get target-class))))
         (+ (* (bytes 6) 256) (bytes 7))))

;;; ---------------------------------------------------------------------
;;; 16.1-16.2 --main writes a public static main; the class runs
;;; directly with java, without kawa.repl.
;;; ---------------------------------------------------------------------

(define main-source "tmp/tests/CliMain.scm")
(define main-class "tmp/tests/CliMain.class")
(delete-if-present main-class)
(write-text-file main-source "(display \"main-ok\") (newline)\n")
(define r-main-compile
  (kawa-run "-d" "tmp/tests" "-T" "CliMain" "--main" "-C" main-source))
(check "cli-main-compile-exit" 0 (code-of r-main-compile))
(define r-main (run-java "tmp/tests" "CliMain"))
(check "cli-main-run-exit" 0 (code-of r-main))
(check-true "cli-main-output" (text-contains? (out-of r-main) "main-ok"))

;;; ---------------------------------------------------------------------
;;; Diagnosed class-method limits: these used to emit a class the JVM
;;; rejected (ClassFormatError / VerifyError); now they are ordinary
;;; compile-time errors with a message.
;;; ---------------------------------------------------------------------

(define bad-init-source "tmp/tests/CliBadObjInit.scm")
(write-text-file bad-init-source
                 "(object (java.lang.Object)\n  ((*init* (a ::int)) a))\n")
(define r-bad-init (kawa-run bad-init-source))
(check-true "cli-object-init-nonzero" (> (code-of r-bad-init) 0))
(check-true "cli-object-init-message"
            (combined-contains? r-bad-init "cannot take required arguments"))

(define bad-key-source "tmp/tests/CliBadKey.scm")
(write-text-file bad-key-source
                 "(define-simple-class CliKey ()\n  ((g (a ::int) #!key b) ::int a))\n")
(define r-bad-key (kawa-run bad-key-source))
(check-true "cli-key-nonzero" (> (code-of r-bad-key) 0))
(check-true "cli-key-message"
            (combined-contains? r-bad-key "#!key is not supported"))

;;; Clean up the files this test wrote.
(delete-if-present target-source)
(delete-if-present target-class)
(delete-if-present main-source)
(delete-if-present main-class)
(delete-if-present script-file)
(delete-if-present bad-init-source)
(delete-if-present bad-key-source)

(finish!)
