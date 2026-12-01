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
* BYTECODE           plain text: the class-file format, verification
                    frames, the writer and the reader, and why each rule
                    is the way it is

The class-file layer is written through ASM 9.6.  The five jars are in
lib/ (asm, asm-tree, asm-commons, asm-analysis, asm-util) and are part of
the tree, not build output.  The Scheme test suite lives in tests/ and
runs with `ant test`.

Historical papers, kept for provenance but never as instructions:
TODO.old, NEWS.old, ANNOUNCE.old, INSTALL.old, ChangeLog.old,
ChangeLog.old.invoke, USER-MANUAL.old, INTERNAL-MANUAL.old.

Build:

    ant                 # classes + lib/kawa.jar + bin/kawa.sh
    ant test            # the Scheme test suite
    java -cp lib/kawa.jar kawa.repl

lib/kawa.jar contains the ASM classes, so the last command needs no
extra jars on the class path.

Original upstream Kawa: http://www.gnu.org/software/kawa/
Kawa's copyright is in the file COPYING.

	--Per Bothner
per@bothner.com
