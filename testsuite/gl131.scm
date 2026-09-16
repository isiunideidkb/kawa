;; Test for Issue #131 on GitLab from Maciek Godek <godek.maciek@gmail.com>
;; Inability to compute the length of a string passed as a type-tagged argument

(define (f s::string) 
  (length s))
(display (f "abcde")) (newline)
;; Output: 5
