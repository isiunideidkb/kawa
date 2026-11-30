(module-name (kawa process-keywords))

(require <kawa.lib.prim_imports>)
(require <kawa.lib.std_syntax>)

(define-syntax process-keywords
  (syntax-rules ()
		((process-keywords obj args handle-keyword handle-non-keyword)
		 (let ((num-args :: <int> args:length))
		   (let loop ((i :: <int> 0))
		     (if (< i num-args)
			 (let ((arg (args i)))
			   (cond ((? k::gnu.expr.Keyword arg)
				  (handle-keyword obj k:name (args (+ i 1)))
				  (loop (+ i 2)))
				 (else
				  (handle-non-keyword obj arg)
				  (loop (+ i 1)))))))))))
