(module-name (srfi 253))
(module-export check-arg values-checked
               let-checked lambda-checked case-lambda-checked
               define-checked)
(import (scheme case-lambda))

(cond-expand
 (srfi-145 #t)
 ((or r6rs chicken loko)
  (define-syntax assume
    (syntax-rules ()
      ((_ expr . rest)
       (assert expr)))))
 (else (define-syntax assume
         (syntax-rules ()
           ((_ expr . rest)
            (or expr
                (error "assumption violated" 'expr . rest)))))))

(cond-expand
 (guile
  (use-modules (rnrs base) (srfi srfi-16)))
 (else))

(define-syntax check-arg
  (syntax-rules ()
    ((_ pred val . rest)
     (assume (pred val) "argument should match the specification"  '(pred val) val . rest))))

(define-syntax values-checked
  (syntax-rules (as
                 number? complex? real? rational? exact-integer? integer? inexact?
                 symbol? keyword? list? pair? string? char?
                 vector? procedure? input-port? output-port?

                 number complex real rational integer double
                 symbol keyword list pair string character
                 vector procedure input-port output-port)
    ((_ (number?) value) (as number value))
    ((_ (complex?) value) (as complexvalue))
    ((_ (real?) value) (as real value))
    ((_ (rational?) value) (as rational value))
    ;; These are quite opinionated, erring on the side of caution
    ;; and more lenient types.
    ((_ (exact-integer?) value) (as integer value))
    ((_ (integer?) value) (as integer value))
    ((_ (inexact?) value) (as double value))
    ((_ (symbol?) value) (as symbol value))
    ((_ (keyword?) value) (as keyword value))
    ((_ (list?) value) (as list value))
    ((_ (pair?) value) (as pair value))
    ((_ (string?) value) (as string value))
    ((_ (char?) value) (as character value))
    ((_ (vector?) value) (as vector value))
    ((_ (procedure?) value) (as procedure value))
    ((_ (input-port?) value) (as input-port value))
    ((_ (output-port?) value) (as output-port value))
    ((_ (predicate) value)
     (let ((v value))
       (check-arg predicate v 'values-checked)
       v))
    ((_ (predicate ...) value ...)
     (values (values-checked (predicate) value) ...))))

(define-syntax let-checked
  (syntax-rules ()
    ((_ () body ...)
     (begin body ...))
    ((_ ((name pred) bindings ...) body ...)
     (let ((name (values-checked (pred) name)))
       (let-checked
        (bindings ...)
        body ...)))
    ((_ (((name ...) (pred ...) val) bindings ...) body ...)
     (call-with-values
         (lambda () val)
       (lambda (name ...)
         (let ((name (values-checked (pred) name))
               ...)
           (let-checked
            (bindings ...)
            body ...)))))
    ((_ ((name pred val) bindings ...) body ...)
     (let ((name (values-checked (pred) val)))
       (let-checked
        (bindings ...)
        body ...)))))

(define-syntax %lambda-checked
  (syntax-rules (as
                 number? complex? real? rational? exact-integer? integer? inexact?
                 symbol? keyword? list? pair? string? char?
                 vector? procedure? input-port? output-port?

                 ::number ::complex ::real ::rational ::integer ::double
                 ::symbol ::keyword ::list ::pair ::string ::character
                 ::vector ::procedure ::input-port ::output-port)
    ((_ name (body ...) (args ...) (checks ...))
     (lambda (args ...)
       checks ...
       body ...))
    ((_ name body (args ...) (checks ...) (arg number?) . rest)
     (%lambda-checked name body (args ... arg ::number) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg complex?) . rest)
     (%lambda-checked name body (args ... arg ::complex) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg real?) . rest)
     (%lambda-checked name body (args ... arg ::real) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg rational?) . rest)
     (%lambda-checked name body (args ... arg ::rational) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg exact-integer?) . rest)
     (%lambda-checked name body (args ... arg ::integer) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg integer?) . rest)
     (%lambda-checked name body (args ... arg ::integer) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg inexact?) . rest)
     (%lambda-checked name body (args ... arg ::double) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg symbol?) . rest)
     (%lambda-checked name body (args ... arg ::symbol) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg keyword?) . rest)
     (%lambda-checked name body (args ... arg ::keyword) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg list?) . rest)
     (%lambda-checked name body (args ... arg ::list) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg pair?) . rest)
     (%lambda-checked name body (args ... arg ::pair) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg string?) . rest)
     (%lambda-checked name body (args ... arg ::string) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg char?) . rest)
     (%lambda-checked name body (args ... arg ::character) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg vector?) . rest)
     (%lambda-checked name body (args ... arg ::vector) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg procedure?) . rest)
     (%lambda-checked name body (args ... arg ::procedure) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg input-port?) . rest)
     (%lambda-checked name body (args ... arg ::input-port) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg output-port?) . rest)
     (%lambda-checked name body (args ... arg ::output-port) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg pred) . rest)
     (%lambda-checked
      name body
      (args ... arg) (checks ... (check-arg pred arg name)) . rest))
    ((_ name body (args ...) (checks ...) arg . rest)
     (%lambda-checked
      name body
      (args ... arg) (checks ...) . rest))
    ((_ (body ...) (args ...) (checks ...) . last)
     (lambda (args ... . last)
       checks ...
       body ...))))

(define-syntax lambda-checked
  (syntax-rules ()
    ((_ () body ...)
     (lambda () body ...))
    ((_ (arg . args) body ...)
     (%lambda-checked lambda-checked (body ...) () () arg . args))
    ;; Case of arg->list lambda, no-op.
    ((_ arg body ...)
     (lambda arg body ...))))

(define-syntax %case-lambda-checked
  (syntax-rules ()
    ((_ (clauses-so-far ...)
        ()
        args-so-far (checks-so-far ...) (body ...))
     (case-lambda
       clauses-so-far ...
       (args-so-far
        checks-so-far ...
        body ...)))
    ((_ (clauses-so-far ...)
        ((() body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      () () (body-to-process ...)))
    ((_ (clauses-so-far ...)
        (((arg . args-to-process) body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      () () (body-to-process ...) arg . args-to-process))
    ((_ (clauses-so-far ...)
        ((arg-to-process body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      arg-to-process () (body-to-process ...)))
    ((_ (clauses-so-far ...) (clauses-to-process ...)
        (args-so-far ...) (checks-so-far ...) (body ...) (arg pred) . args)
     (%case-lambda-checked
      (clauses-so-far ...) (clauses-to-process ...)
      (args-so-far ... arg)
      (checks-so-far ... (check-arg pred arg 'case-lambda-checked))
      (body ...) . args))
    ((_ (clauses-so-far ...) (clauses-to-process ...)
        (args-so-far ...) (checks-so-far ...) (body ...) arg . args)
     (%case-lambda-checked
      (clauses-so-far ...) (clauses-to-process ...)
      (args-so-far ... arg) (checks-so-far ...) (body ...) . args))
    ((_ (clauses-so-far ...) (clauses-to-process ...)
        (args-so-far ...) (checks-so-far ...) (body ...) . arg)
     (%case-lambda-checked
      (clauses-so-far ...) (clauses-to-process ...)
      (args-so-far ... . arg) (checks-so-far ...) (body ...)))))
(define-syntax case-lambda-checked
  (syntax-rules ()
    ((_ (() first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) () () (first-body ...)))
    ((_ ((first-arg . first-args) first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) () () (first-body ...) first-arg . first-args))
    ((_ (args-var first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) args-var () (first-body ...)))))

(define-syntax define-checked
  (syntax-rules ()
    ;; Procedure
    ((_ (name . args) body ...)
     (define name (%lambda-checked name (body ...) () () . args)))
    ;; Variable
    ((_ name pred value)
     (define name (values-checked (pred) value)))))
