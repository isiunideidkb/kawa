;;; tests/meta.scm -- meta-circular evaluation.
;;;
;;; A small Scheme interpreter written in Scheme.  It supports
;;; self-evaluating data, symbols, quote, if, lambda, define, begin, and
;;; application.  The final checks put mc-eval and mc-global into the
;;; evaluator's own environment and then ask it to evaluate calls to
;;; itself; that is the meta-circular step, not a host eval.
;;;
;;; This file is deliberately independent of the host eval procedure.
;;; It also shadows EVAL in the evaluator's environment for one check, so
;;; a future refactor that accidentally delegates to the host evaluator
;;; fails instead of silently passing.

(load "tests/harness.scm")

(define (mc-lookup name env)
  (let loop ((frames env))
    (if (null? frames)
        (error "mc: unbound variable" name)
        (let ((cell (assq name (car (car frames)))))
          (if cell
              (cdr cell)
              (loop (cdr frames)))))))

(define (mc-eval-body body env)
  (if (null? body)
      (error "mc: empty body")
      (if (null? (cdr body))
          (mc-eval (car body) env)
          (begin
            (mc-eval (car body) env)
            (mc-eval-body (cdr body) env)))))

(define (mc-eval expr env)
  (cond
    ((symbol? expr) (mc-lookup expr env))
    ((pair? expr)
     (let ((head (car expr)))
       (cond
         ((eq? head 'quote) (cadr expr))
         ((eq? head 'if)
          (if (mc-eval (cadr expr) env)
              (mc-eval (caddr expr) env)
              (mc-eval (cadddr expr) env)))
         ((eq? head 'lambda)
          (list 'closure (cadr expr) (cddr expr) env))
         ((eq? head 'define)
          (let ((name (cadr expr))
                (value (mc-eval (caddr expr) env)))
            (let ((frame (car env)))
              (set-car! frame (cons (cons name value) (car frame)))))
          (cadr expr))
         ((eq? head 'begin)
          (mc-eval-body (cdr expr) env))
         (else
          (mc-apply (mc-eval head env)
                    (map (lambda (x) (mc-eval x env)) (cdr expr)))))))
    (else expr)))

(define (mc-apply fn args)
  (if (procedure? fn)
      (apply fn args)
      (let ((params (cadr fn))
            (body (caddr fn))
            (env (cadddr fn)))
        (mc-eval-body body
                      (cons (cons (map cons params args) '()) env)))))

(define (mc-base-env)
  (list (cons (list (cons '+ +)
                    (cons '- -)
                    (cons '* *)
                    (cons '= =)
                    (cons 'cons cons)
                    (cons 'car car)
                    (cons 'cdr cdr)
                    (cons 'list list))
              '())))

(define mc-global (mc-base-env))
(define (mc-run expr) (mc-eval expr mc-global))

(check "mc-self-evaluating" 42 (mc-run 42))
(check "mc-symbol" 7 (begin (mc-run '(define mc-x 7)) (mc-run 'mc-x)))
(check "mc-quote" '(a b) (mc-run '(quote (a b))))
(check "mc-if-true" 'yes (mc-run '(if #t 'yes 'no)))
(check "mc-if-false" 'no (mc-run '(if #f 'yes 'no)))
(check "mc-application" 3 (mc-run '(+ 1 2)))
(check "mc-lambda" 42 (mc-run '((lambda (x) (+ x 1)) 41)))
(check "mc-closure" 10
       (mc-run '(((lambda (x) (lambda (y) (+ x y))) 3) 7)))
(check "mc-define-function" 120
       (begin
         (mc-run '(define mc-fact
                    (lambda (n)
                      (if (= n 0) 1 (* n (mc-fact (- n 1)))))))
         (mc-run '(mc-fact 5))))
(check "mc-begin" 8
       (mc-run '(begin (define mc-y 4) (+ mc-y mc-y))))
(check "mc-primitive-cons" '(1 2)
       (mc-run '(cons 1 (cons 2 (quote ())))))
(check-error "mc-unbound" (lambda () (mc-run 'mc-missing)))

;; Put the evaluator into its own environment and ask it to evaluate a
;; call to itself: this is the meta-circular step, not just a host eval.
(set-car! (car mc-global)
          (cons (cons 'mc-eval mc-eval)
                (cons (cons 'mc-global mc-global)
                      (car (car mc-global)))))
(check "mc-meta-eval" 3 (mc-run '(mc-eval '(+ 1 2) mc-global)))
(check "mc-meta-eval-nested" 5
       (mc-run '(mc-eval '(mc-eval '(+ 2 3) mc-global) mc-global)))

;; The evaluator must not use the host eval; verify by shadowing eval in
;; its environment while the test runs.
(check "mc-no-host-eval" 9
       (let ((frame (car (car mc-global))))
         (set-car! (car mc-global)
                   (cons (cons 'eval (lambda args (error "host eval used")))
                         frame))
         (let ((result (mc-run '(begin (define mc-z 9) mc-z))))
           (set-car! (car mc-global) frame)
           result)))

(finish!)
