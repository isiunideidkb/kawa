;;; Helpers for the multi-file "project" load test.
;;; Loaded by tests/project/run.scm with (load ...), like a real project
;;; that is written as several small Scheme files instead of a module.

(define (square x) (* x x))

(define (sum-squares lst)
  (let loop ((l lst) (s 0))
    (if (null? l)
        s
        (loop (cdr l) (+ s (square (car l)))))))

(define (range a b)
  (let loop ((i (- b 1)) (acc '()))
    (if (< i a)
        acc
        (loop (- i 1) (cons i acc)))))

(define (compose2 f g)
  (lambda (x) (f (g x))))
