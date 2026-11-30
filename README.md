# KAWA, THE JAVA-BASED SCHEME SYSTEM (Scheme-only tree)

Kawa is an implementation of the Scheme programming language.
It is implemented in Java, and compiles Scheme into Java byte-codes.

## This tree is trimmed

This is not the full Kawa distribution.  Only the Scheme implementation
remains: reader, translator, compiler, run-time and the Scheme
libraries.  XQuery/Q2, XML, Common Lisp, ECMAScript, JEmacs, BRL,
servlets, Android, JavaFX, Swing/SWT front ends and the upstream test
suite have been removed.

Read these, in this order:

* CHANGELOG          what was deleted and what was patched, with reasons
* USER-MANUAL.html   how to build, run and compile; what is missing,
                    and what this tree does when the environment is odd
* INTERNAL-MANUAL.html  the package map, compiler phases, run-time model
                    and the source-level bug register

Historical papers, kept for provenance but never as instructions:
TODO.old, NEWS.old, ANNOUNCE.old, INSTALL.old, ChangeLog.old,
ChangeLog.old.invoke, USER-MANUAL.old, INTERNAL-MANUAL.old.

Build:

    ant                 # classes + lib/kawa.jar + bin/kawa.sh
    java -cp lib/kawa.jar kawa.repl

Original upstream Kawa: http://www.gnu.org/software/kawa/
Kawa's copyright is in the file COPYING.

	--Per Bothner
per@bothner.com
