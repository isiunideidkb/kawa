(module-name (srfi 253))
(import (kawa base))
(module-export check-arg values-checked
               check-case
               lambda-checked define-checked
               case-lambda-checked
               define-record-type-checked)

(define-syntax assume
  (syntax-rules ()
    ((_ expr . rest)
     (or expr
         (error "assumption violated" 'expr . rest)))))

(define-syntax check-arg
  (syntax-rules (:: !
                    number? complex? real? rational? exact-integer? integer? inexact?
                    symbol? keyword? list? pair? string? char? vector? procedure? input-port? output-port?

                    number complex real rational integer double
                    symbol keyword list pair string character vector procedure input-port output-port)
    ((_ number? val caller)      (! var :: number val))
    ((_ complex? val caller)     (! var :: complex val))
    ((_ real? val caller)        (! var :: real val))
    ((_ rational? val caller)    (! var :: rational val))
    ((_ exact-integer? val caller) (! var :: integer val))
    ((_ integer? val caller)     (! var :: number val))
    ((_ inexact? val caller)     (! var :: double val))
    ((_ symbol? val caller)      (! var :: symbol val))
    ((_ keyword? val caller)     (! var :: keyword val))
    ((_ list? val caller)        (! var :: list val))
    ((_ pair? val caller)        (! var :: pair val))
    ((_ string? val caller)      (! var :: string val))
    ((_ char? val caller)        (! var :: character val))
    ((_ vector? val caller)      (! var :: vector val))
    ((_ procedure? val caller)   (! var :: procedure val))
    ((_ input-port? val caller)  (! var :: input-port val))
    ((_ output-port? val caller) (! var :: output-port val))
    ((_ (check-impl? type) val caller) (! var :: type val))
    ((_ pred val)
     (check-arg pred val 'check-arg))
    ((_ pred val caller)
     (assume (pred val) "argument should match the specification"  '(pred val) val caller))))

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
    ((_ (check-impl? type) val caller) (as type value))
    ((_ (predicate) value)
     (let ((v value))
       (check-arg predicate v 'values-checked)
       v))
    ((_ (predicate ...) value ...)
     (values (values-checked (predicate) value) ...))))

(define-syntax %check-case
  (syntax-rules (else)
    ((_ val (clause ...) (else body ...))
     (cond
      clause ...
      (else body ...)))
    ((_ val ((clause-check clause-body ...) ...))
     (cond
      (clause-check clause-body ...)
      ...
      (else (assume (or clause-check ...)
                    "at least one branch of check-case should be true"
                    'clause-check ...))))
    ((_ val (clause ...) (pred body ...) rest ...)
     (%check-case
      val
      (clause ... ((pred val) body ...))
      rest ...))))

(define-syntax check-case
  (syntax-rules ()
    ((_ value clause ...)
     (let ((v value))
       (%check-case v () clause ...)))))

(define-syntax %lambda-checked/returning
  (syntax-rules (::
                 number? complex? real? rational? exact-integer? integer? inexact?
                 symbol? keyword? list? pair? string? char?
                 vector? procedure? input-port? output-port?

                 number complex real rational integer double
                 symbol keyword list pair string character
                 vector procedure input-port output-port)
    ((_ (args ...) (number?) body ...)
     (lambda (args ...) :: number
       body ...))
    ((_ (args ...) (complex?) body ...)
     (lambda (args ...) :: complex
       body ...))
    ((_ (args ...) (real?) body ...)
     (lambda (args ...) :: real
       body ...))
    ((_ (args ...) (rational?) body ...)
     (lambda (args ...) :: rational
       body ...))
    ((_ (args ...) (exact-integer?) body ...)
     (lambda (args ...) :: integer
       body ...))
    ((_ (args ...) (integer?) body ...)
     (lambda (args ...) :: integer
             body ...))
    ((_ (args ...) (inexact?) body ...)
     (lambda (args ...) :: double
             body ...))
    ((_ (args ...) (symbol?) body ...)
     (lambda (args ...) :: symbol
             body ...))
    ((_ (args ...) (keyword?) body ...)
     (lambda (args ...) :: keyword
             body ...))
    ((_ (args ...) (list?) body ...)
     (lambda (args ...) :: list
             body ...))
    ((_ (args ...) (pair?) body ...)
     (lambda (args ...) :: pair
             body ...))
    ((_ (args ...) (string?) body ...)
     (lambda (args ...) :: string
             body ...))
    ((_ (args ...) (char?) body ...)
     (lambda (args ...) :: character
             body ...))
    ((_ (args ...) (vector?) body ...)
     (lambda (args ...) :: vector
             body ...))
    ((_ (args ...) (procedure?) body ...)
     (lambda (args ...) :: procedure
             body ...))
    ((_ (args ...) (input-port?) body ...)
     (lambda (args ...) :: input-port
             body ...))
    ((_ (args ...) (output-port?) body ...)
     (lambda (args ...) :: output-port
             body ...))
    ((_ (args ...) ((check-impl? type)) body ...)
     (lambda (args ...) :: type
             body ...))
    ((_ (args ...) (returns ...) body ...)
     (lambda (args ...)
       (values-checked
        (returns ...)
        (begin
          body ...))))))

(define-syntax %lambda-checked
  (syntax-rules (:: =>
                 number? complex? real? rational? exact-integer? integer? inexact?
                 symbol? keyword? list? pair? string? char?
                 vector? procedure? input-port? output-port?

                 number complex real rational integer double
                 symbol keyword list pair string character
                 vector procedure input-port output-port)
    ((_ (=> (returns ...) body ...) (args ...) (checks ...))
     (%lambda-checked/returning (args ...) (returns ...)
       checks ...
       body ...))
    ((_ (body ...) (args ...) (checks ...))
     (lambda (args ...)
       checks ...
       body ...))
    ((_ body (args ...) (checks ...) (arg number?) . rest)
     (%lambda-checked body (args ... arg :: number) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg complex?) . rest)
     (%lambda-checked body (args ... arg :: complex) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg real?) . rest)
     (%lambda-checked body (args ... arg :: real) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg rational?) . rest)
     (%lambda-checked body (args ... arg :: rational) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg exact-integer?) . rest)
     (%lambda-checked body (args ... arg :: integer) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg integer?) . rest)
     (%lambda-checked body (args ... arg :: integer) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg inexact?) . rest)
     (%lambda-checked body (args ... arg :: double) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg symbol?) . rest)
     (%lambda-checked body (args ... arg :: symbol) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg keyword?) . rest)
     (%lambda-checked body (args ... arg :: keyword) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg list?) . rest)
     (%lambda-checked body (args ... arg :: list) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg pair?) . rest)
     (%lambda-checked body (args ... arg :: pair) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg string?) . rest)
     (%lambda-checked body (args ... arg :: string) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg char?) . rest)
     (%lambda-checked body (args ... arg :: character) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg vector?) . rest)
     (%lambda-checked body (args ... arg :: vector) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg procedure?) . rest)
     (%lambda-checked body (args ... arg :: procedure) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg input-port?) . rest)
     (%lambda-checked body (args ... arg :: input-port) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg output-port?) . rest)
     (%lambda-checked body (args ... arg :: output-port) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg (check-impl? type)) . rest)
     (%lambda-checked body (args ... arg :: type) (checks ...) . rest))
    ((_ body (args ...) (checks ...) (arg pred) . rest)
     (%lambda-checked
      body
      (args ... arg) (checks ... (check-arg pred arg 'lambda-checked)) . rest))
    ((_ body (args ...) (checks ...) arg . rest)
     (%lambda-checked
      body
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
     (%lambda-checked (body ...) () () arg . args))
    ;; Case of arg->list lambda, no-op.
    ((_ arg body ...)
     (lambda arg body ...))))

(define-syntax %case-lambda-checked
  (syntax-rules (=>)
    ;; Terminal case, generate the actual lambda
    ((_ (clauses-so-far ...)
        ()
        args-so-far (checks-so-far ...) (body ...))
     (case-lambda
       clauses-so-far ...
       (args-so-far
        checks-so-far ...
        body ...)))
    ;; Empty arglist with returns
    ((_ (clauses-so-far ...)
        ((() => (returns ...) body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      () () (values-checked (returns ...) (begin body-to-process ...))))
    ;; Empty arglist without returns
    ((_ (clauses-so-far ...)
        ((() body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      () () (body-to-process ...)))
    ;; Regular args with returns
    ((_ (clauses-so-far ...)
        (((args-to-process ...) => (returns ...) body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      () () ((values-checked (returns ...) (begin body-to-process ...))) args-to-process ...))
    ;; Regular args without returns
    ((_ (clauses-so-far ...)
        (((args-to-process ...) body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      () () (body-to-process ...) args-to-process ...))
    ;; Rest arg with returns
    ((_ (clauses-so-far ...)
        ((arg-to-process => (returns ...) body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      arg-to-process () ((values-checked (returns ...) (begin body-to-process ...)))))
    ;; Rest arg without returns
    ((_ (clauses-so-far ...)
        ((arg-to-process body-to-process ...) clauses-to-process ...)
        args-so-far (checks-so-far ...) (body ...))
     (%case-lambda-checked
      (clauses-so-far ... (args-so-far checks-so-far ... body ...))
      (clauses-to-process ...)
      arg-to-process () (body-to-process ...)))
    ;; Predicate-bearing checked arg
    ((_ (clauses-so-far ...) (clauses-to-process ...)
        (args-so-far ...) (checks-so-far ...) (body ...) (arg pred) args ...)
     (%case-lambda-checked
      (clauses-so-far ...) (clauses-to-process ...)
      (args-so-far ... arg)
      (checks-so-far ... (check-arg pred arg 'case-lambda-checked))
      (body ...) args ...))
    ;; Regular arg
    ((_ (clauses-so-far ...) (clauses-to-process ...)
        (args-so-far ...) (checks-so-far ...) (body ...) arg args ...)
     (%case-lambda-checked
      (clauses-so-far ...) (clauses-to-process ...)
      (args-so-far ... arg) (checks-so-far ...) (body ...) args ...))))

(define-syntax case-lambda-checked
  (syntax-rules (=>)
    ;; First clause: empty arglist with returns
    ((_ (() => (returns ...) first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) () ()
                           ((values-checked (returns ...) (begin first-body ...)))))
    ;; First clause: empty arglist without returns
    ((_ (() first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) () () (first-body ...)))
    ;; First clause: regular args with returns
    ((_ ((arg args ...) => (returns ...) first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) () ()
                           ((values-checked (returns ...) (begin first-body ...))) arg args ...))
    ;; First clause: regular args without returns
    ((_ ((arg args ...) first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) () () (first-body ...) arg args ...))
    ;; First clause: rest arg with returns
    ((_ (args-var => (returns ...) first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) args-var ()
                           ((values-checked (returns ...) (begin first-body ...)))))
    ;; First clause: rest arg without returns
    ((_ (args-var first-body ...) rest-clauses ...)
     (%case-lambda-checked () (rest-clauses ...) args-var () (first-body ...)))))

(define-syntax %define-checked/returning
  (syntax-rules (::
                 number? complex? real? rational? exact-integer? integer? inexact?
                 symbol? keyword? list? pair? string? char?
                 vector? procedure? input-port? output-port?

                 number complex real rational integer double
                 symbol keyword list pair string character
                 vector procedure input-port output-port)
    ((_ name (args ...) (number?) body ...)
     (define (name args ...) :: number
       body ...))
    ((_ name (args ...) (complex?) body ...)
     (define (name args ...) :: complex
       body ...))
    ((_ name (args ...) (real?) body ...)
     (define (name args ...) :: real
       body ...))
    ((_ name (args ...) (rational?) body ...)
     (define (name args ...) :: rational
       body ...))
    ((_ name (args ...) (exact-integer?) body ...)
     (define (name args ...) :: integer
       body ...))
    ((_ name (args ...) (integer?) body ...)
     (define (name args ...) :: integer
             body ...))
    ((_ name (args ...) (inexact?) body ...)
     (define (name args ...) :: double
             body ...))
    ((_ name (args ...) (symbol?) body ...)
     (define (name args ...) :: symbol
             body ...))
    ((_ name (args ...) (keyword?) body ...)
     (define (name args ...) :: keyword
             body ...))
    ((_ name (args ...) (list?) body ...)
     (define (name args ...) :: list
             body ...))
    ((_ name (args ...) (pair?) body ...)
     (define (name args ...) :: pair
             body ...))
    ((_ name (args ...) (string?) body ...)
     (define (name args ...) :: string
             body ...))
    ((_ name (args ...) (char?) body ...)
     (define (name args ...) :: character
             body ...))
    ((_ name (args ...) (vector?) body ...)
     (define (name args ...) :: vector
             body ...))
    ((_ name (args ...) (procedure?) body ...)
     (define (name args ...) :: procedure
             body ...))
    ((_ name (args ...) (input-port?) body ...)
     (define (name args ...) :: input-port
             body ...))
    ((_ name (args ...) (output-port?) body ...)
     (define (name args ...) :: output-port
             body ...))
    ((_ name (args ...) ((check-impl? type)) body ...)
     (define (name args ...) :: type
             body ...))
    ((_ name (args ...) (returns ...) body ...)
     (define (name args ...)
       (values-checked
        (returns ...)
        (begin
          body ...))))))

(define-syntax %define-checked
  (syntax-rules (:: =>
                    number? complex? real? rational? exact-integer? integer? inexact?
                    symbol? keyword? list? pair? string? char?
                    vector? procedure? input-port? output-port?

                    number complex real rational integer double
                    symbol keyword list pair string character
                    vector procedure input-port output-port)
    ((_ name (=> (returns ...) body ...) (args ...) (checks ...))
     (%define-checked/returning name (args ...) (returns ...)
                                checks ...
                                body ...))
    ((_ name (body ...) (args ...) (checks ...))
     (define (name args ...)
       checks ...
       body ...))
    ((_ name body (args ...) (checks ...) (arg number?) . rest)
     (%define-checked name body (args ... arg :: number) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg complex?) . rest)
     (%define-checked name body (args ... arg :: complex) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg real?) . rest)
     (%define-checked name body (args ... arg :: real) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg rational?) . rest)
     (%define-checked name body (args ... arg :: rational) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg exact-integer?) . rest)
     (%define-checked name body (args ... arg :: integer) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg integer?) . rest)
     (%define-checked name body (args ... arg :: integer) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg inexact?) . rest)
     (%define-checked name body (args ... arg :: double) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg symbol?) . rest)
     (%define-checked name body (args ... arg :: symbol) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg keyword?) . rest)
     (%define-checked name body (args ... arg :: keyword) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg list?) . rest)
     (%define-checked name body (args ... arg :: list) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg pair?) . rest)
     (%define-checked name body (args ... arg :: pair) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg string?) . rest)
     (%define-checked name body (args ... arg :: string) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg char?) . rest)
     (%define-checked name body (args ... arg :: character) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg vector?) . rest)
     (%define-checked name body (args ... arg :: vector) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg procedure?) . rest)
     (%define-checked name body (args ... arg :: procedure) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg input-port?) . rest)
     (%define-checked name body (args ... arg :: input-port) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg output-port?) . rest)
     (%define-checked name body (args ... arg :: output-port) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg (check-impl? type)) . rest)
     (%define-checked name body (args ... arg :: type) (checks ...) . rest))
    ((_ name body (args ...) (checks ...) (arg pred) . rest)
     (%define-checked
      name body
      (args ... arg) (checks ... (check-arg pred arg name)) . rest))
    ((_ name body (args ...) (checks ...) arg . rest)
     (%define-checked
      name body
      (args ... arg) (checks ...) . rest))))

(define-syntax define-checked
  (syntax-rules (::
                 number? complex? real? rational? exact-integer? integer? inexact?
                 symbol? keyword? list? pair? string? char?
                 vector? procedure? input-port? output-port?

                 number complex real rational integer double
                 symbol keyword list pair string character
                 vector procedure input-port output-port)
    ;; Procedure
    ((_ (name . args) body ...)
     (%define-checked name (body ...) () () . args))
    ;; Variable
    ((_ name number? value)
     (define name :: number value))
    ((_ name complex? value)
     (define name :: complex value))
    ((_ name real? value)
     (define name :: real value))
    ((_ name rational? value)
     (define name :: rational value))
    ((_ name exact-integer? value)
     (define name :: integer value))
    ((_ name integer? value)
     (define name :: integer value))
    ((_ name inexact? value)
     (define name :: double value))
    ((_ name symbol? value)
     (define name :: symbol value))
    ((_ name keyword? value)
     (define name :: keyword value))
    ((_ name list? value)
     (define name :: list value))
    ((_ name pair? value)
     (define name :: pair value))
    ((_ name string? value)
     (define name :: string value))
    ((_ name char? value)
     (define name :: character value))
    ((_ name vector? value)
     (define name :: vector value))
    ((_ name procedure? value)
     (define name :: procedure value))
    ((_ name input-port? value)
     (define name :: input-port value))
    ((_ name output-port? value)
     (define name :: output-port value))
    ((_ name (check-impl? type) value)
     (define name :: type value))
    ((_ name pred value)
     (define name (values-checked (pred) value)))))

(define-syntax %define-record-type-checked
  (lambda (def)
    (syntax-case def ()
      ((_ type-name constructor predicate
          (fields ...) (field-wrappers ...))
       #'(begin
           (define-record-type
               type-name constructor predicate
               fields ...)
           field-wrappers ...))
      ((_ type-name constructor predicate
          (fields ...) (field-wrappers ...) (field pred accessor modifier)
          fields-to-process ...)
       (let ((internal-accessor (gentemp))
             (internal-modifier (gentemp)))
         #`(%define-record-type-checked
            type-name constructor predicate
            (fields ... (field #,internal-accessor #,internal-modifier))
            (field-wrappers
             ...
             (define-checked (accessor (record predicate))
               (#,internal-accessor record))
             (define-checked (modifier (record predicate) (val pred))
               (#,internal-modifier record val)))
            fields-to-process ...)))
      ((_ type-name constructor predicate
          (fields ...) (field-wrappers ...) (field pred accessor)
          fields-to-process ...)
       (let ((internal-accessor (gentemp)))
         #`(%define-record-type-checked
            type-name constructor predicate
            (fields ... (field #,internal-accessor))
            (field-wrappers
             ...
             (define-checked (accessor (record predicate))
               (#,internal-accessor record)))
            fields-to-process ...))))))

(define-syntax %wrap-constructor
  (syntax-rules ()
    ((_ constructor internal-constructor (arg-names ...) (args ...))
     (define-checked (constructor args ...)
       (internal-constructor arg-names ...)))
    ((_ constructor internal-constructor (arg-names ...) (args ...)
        (name pred rest ...) fields-to-process ...)
     (%wrap-constructor constructor internal-constructor
                        (arg-names ... name) (args ... (name pred))
                        fields-to-process ...))))
(define-syntax define-record-type-checked
  (lambda (def)
    (syntax-case def ()
      ((_ type-name (constructor constructor-args ...) predicate field ...)
       (let ((internal-constructor (gentemp)))
         #`(begin
             (%define-record-type-checked
              type-name
              (#,internal-constructor constructor-args ...)
              predicate
              () () field ...)
             (%wrap-constructor constructor #,internal-constructor () () field ...)))))))
