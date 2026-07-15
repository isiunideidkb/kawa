(write (bytevector 3))
(newline)
;; Output: #u8(3)

;; (write (apply bytevector '(3))) ;; Doesn't work - cast required
(write (apply bytevector (list (->ubyte 3))))
(newline)
;; Output: #u8(3)

(write ((car (list bytevector)) (->ubyte 3)))
(newline)
;; Output: #u8(3)

(write (bytevector 3))
(newline)
;; Output: #u8(3)

(write (make-bytevector 3))
(newline)
;; Output: #u8(0 0 0)

(write (apply make-bytevector '(3)))
(newline)
;; Output: #u8(0 0 0)

(write (apply make-bytevector '(3)))
(newline)
;; Output: #u8(0 0 0)
