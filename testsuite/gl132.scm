;; Test for Issue #132 on GitLab from Maciek Godek <godek.maciek@gmail.com>
;; spurious "integer N not in range of ulong" for literals >= 2^32

(define a ::ulong 4294967295)   ; 2^32-1: silent
(define b ::long #x8000000000000000)
;; Diagnostic: gl132.scm:5:18: warning - integer 9223372036854775808 not in range of long
(define c ::ulong #x80000000000000000)
;; Diagnostic: gl132.scm:7:19: warning - integer 147573952589676412928 not in range of ulong
(define d ::ulong 4294967296)   ; 2^32 - silent
(define e ::ulong #x8000000000000000)
(format #t "d:~s is 2^32:~s~%" d (expt 2 32))
;; Output: d:4294967296 is 2^32:4294967296
(format #t "e:~s is 2^63:~s~%" e (expt 2 63))
;; Output: e:9223372036854775808 is 2^63:9223372036854775808
