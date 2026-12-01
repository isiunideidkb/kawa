;;; Multi-file project load test.
;;;
;;; Run by `ant test-load`.  Five files are loaded in dependency order
;;; into one environment with (load ...), the way a project that is
;;; written as several small Scheme files is put together: helpers,
;;; a stateful closure, a matrix library, and an entry point that uses
;;; all of them.  Every file is compiled by kawa.repl before its body
;;; runs, so this exercises the compiler over five separate units and
;;; the loader over the classes they produce.

(load "tests/harness.scm")

(load "tests/project/util.scm")
(load "tests/project/queue.scm")
(load "tests/project/matrix.scm")
(load "tests/project/main.scm")

;;; --- util.scm ------------------------------------------------------
(check "project-range" '(3 4 5) (range 3 6))
(check "project-sum-squares" 385 (sum-squares (range 1 11)))
(check "project-compose2" 9
       ((compose2 square (lambda (x) (+ x 1))) 2))

;;; --- queue.scm -----------------------------------------------------
(check "project-queue-fifo" '(1 2 3)
       (let ((q (make-queue)))
         (q 'enqueue 1)
         (q 'enqueue 2)
         (q 'enqueue 3)
         (list (q 'dequeue) (q 'dequeue) (q 'dequeue))))
(check "project-queue-empty" #t
       (let ((q (make-queue)))
         (q 'empty?)))
(check "project-queue-size" 3
       (let ((q (make-queue)))
         (q 'enqueue 'a)
         (q 'enqueue 'b)
         (q 'enqueue 'c)
         (queue-size q)))
(check-error "project-queue-bad-op"
             (lambda ()
               (let ((q (make-queue)))
                 (q 'no-such-operation))))

;;; --- matrix.scm -----------------------------------------------------
(check "project-matrix-ref" 0 (matrix-ref (make-matrix 2 2 0) 0 1))
(check "project-matrix-set!" 7
       (let ((m (make-matrix 2 2 0)))
         (matrix-set! m 0 1 7)
         (matrix-ref m 0 1)))
(check "project-matrix-trace" 4 (matrix-trace (matrix-identity 4) 4))
(check "project-matrix-map" 8
       (let ((m (matrix-identity 4)))
         (matrix-map! m (lambda (v) (* v 2)))
         (matrix-trace m 4)))

;;; --- main.scm: the entry point really runs -------------------------
(check "project-run-all" #t
       (begin (run-all) #t))

(finish!)
