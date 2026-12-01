;;; Matrices as vectors of vectors.  Loaded by tests/project/run.scm.
;;; Exercises make-vector, vector-set!, nested loops, and higher-order
;;; helpers across file boundaries.

(define (make-matrix rows cols init)
  (let ((m (make-vector rows)))
    (let loop ((i 0))
      (if (< i rows)
          (begin
            (vector-set! m i (make-vector cols init))
            (loop (+ i 1)))
          m))))

(define (matrix-ref m i j)
  (vector-ref (vector-ref m i) j))

(define (matrix-set! m i j v)
  (vector-set! (vector-ref m i) j v))

(define (matrix-identity n)
  (let ((m (make-matrix n n 0)))
    (let loop ((i 0))
      (if (< i n)
          (begin
            (matrix-set! m i i 1)
            (loop (+ i 1)))
          m))))

(define (matrix-trace m n)
  (let loop ((i 0) (s 0))
    (if (= i n)
        s
        (loop (+ i 1) (+ s (matrix-ref m i i))))))

(define (matrix-map! m f)
  (let ((rows (vector-length m)))
    (let loop ((i 0))
      (if (< i rows)
          (let* ((row (vector-ref m i))
                 (cols (vector-length row)))
            (let cols-loop ((j 0))
              (if (< j cols)
                  (begin
                    (vector-set! row j (f (vector-ref row j)))
                    (cols-loop (+ j 1)))
                  #!void))
            (loop (+ i 1)))
          m))))
