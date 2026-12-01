;;; A small mutable queue built from two lists, with the operations
;;; dispatched on a symbol.  Loaded by tests/project/run.scm.
;;;
;;; This is the "stateful object written as a closure" style: the queue
;;; holds mutable variables in a let, and the returned procedure closes
;;; over them.  It exercises closures, set!, rest arguments, and cond.

(define (make-queue)
  (let ((front '())
        (back '()))
    (lambda (op . args)
      (cond ((eq? op 'enqueue)
             (set! back (cons (car args) back))
             #!void)
            ((eq? op 'empty?)
             (and (null? front) (null? back)))
            ((eq? op 'dequeue)
             (if (null? front)
                 (begin
                   (set! front (reverse back))
                   (set! back '())
                   #!void)
                 #!void)
             (let ((x (car front)))
               (set! front (cdr front))
               x))
            (else
             (error "unknown queue operation" op))))))

(define (queue-size q)
  (let loop ((n 0))
    (if (q 'empty?)
        n
        (begin (q 'dequeue) (loop (+ n 1))))))
