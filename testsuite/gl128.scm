;; Test for Issue #128 on GitLab, from Maciek Godek <godek.maciek@gmail.com>
;; Errors from methods invoking themselves without explicit (this)
(define-simple-class Foo ()
  ((get i ::int) 
   (if (<= i 0)
      0 (get (- i 1)))))

(display ((Foo):get 5)) (newline)
;; Output: 0

(define-simple-class Bar ()
  ((get i ::int j::int) ::int
   (if (<= i 0)
      j (get (- i 1) (+ j i)))))

(display ((Bar):get 5 3)) (newline)
;; Output: 18
