# tests/ — Scheme test suite for the trimmed Kawa tree

These are Scheme programs, not Java unit tests.  Each file is compiled by
`kawa.repl` and run in a fresh JVM; a failing check is printed, counted,
and finally raised as a Scheme error, so `kawa.repl` exits non-zero and the
Ant target fails.

The checks are taken from `USER-MANUAL.html` and `INTERNAL-MANUAL.html`.
Where the manual names a feature this tree does not have, the test is
omitted (the list at the bottom records those cases); no test asserts a
behaviour merely because an upstream Kawa release had it.

The suite exists because the class emitter now goes through ASM
(`gnu/bytecode/AsmClassWriter.java`) and the `.class` loader through
`gnu/bytecode/ClassFileInput.java`.  Anything the compiler emits has to
survive the JVM's own verification before a single check can print, so the
tests double as a check on the emitted bytes: fields, methods,
StackMapTable frames, exception tables, and the constant pool.

## Layout

| Path | Checks | What it is |
| --- | --- | --- |
| `harness.scm` | -- | `check`, `check-true`, `check-error`, `finish!`, `tc-same?` |
| `core.scm` | 83 | core Scheme semantics: numbers, strings, lists, vectors, control, records, parameters, ports, promises, continuations, `eval`, locations |
| `objects.scm` | 59 | `define-simple-class`: constructors, fields, static members, inheritance, interfaces, overloads, optional/rest arguments (including an explicit supplied parameter), `try-finally`, arrays, anonymous classes, enums |
| `libs.scm` | 90 | `kawa/lib` and the SRFI surfaces: lists, strings, vectors, bytevectors, SRFI 1/13/69, regex, ports, `format` |
| `manual.scm` | 79 | executable examples of the forms the user manual documents, section by section |
| `syntax.scm` | 89 | lexical syntax and datum forms (chapters 4 and 7), macros, argument lists, import sets and libraries |
| `data.scm` | 106 | numbers, bitwise operations, characters, strings, lists, vectors, uniform vectors, arrays, streams, `(rnrs hashtables)` |
| `java.scm` | 50 | Java interoperability: static members, constructors, varargs (including an explicit array), primitive and object arrays, casts, exceptions, null |
| `reader.scm` | 40 | `gnu.bytecode.ClassFileInput`: policy on/off, raw parsing, platform names, collisions, malformed input, documented limits B-23/B-24 |
| `meta.scm` | 15 | a meta-circular evaluator self-hosted in Scheme (`mc-eval`), independent of the host eval; shields `eval` in its own environment to prove it |
| `cli.scm` | 25 | command line: actions, `--help`/`--version`, removed options, exit status, `--scriptN` and `--script N`, `--target`, `--main`, and two diagnosed class-method limits |
| `project/` | 12 | five files loaded with `(load ...)` in dependency order: helpers, a closure-based queue, a matrix library, an entry point |
| `compile/Hello.scm` | 5 | compiled to a `.class` file, then run as a class; nothing is interpreted |

## Targets

Run from the repository root, with `JAVA_HOME` pointing at a JDK and Ant
on `PATH`:

```
ant test              # everything below
ant test-smoke        # CLI: kawa.repl -e '(display (+ 1 2))' prints 3
ant test-core         # tests/core.scm
ant test-objects      # tests/objects.scm
ant test-libs         # tests/libs.scm
ant test-manual       # tests/manual.scm
ant test-syntax       # tests/syntax.scm
ant test-data         # tests/data.scm
ant test-java         # tests/java.scm
ant test-reader       # tests/reader.scm
ant test-meta         # tests/meta.scm
ant test-cli          # tests/cli.scm
ant test-load         # tests/project/run.scm
ant test-compile      # compile tests/compile/Hello.scm, then run the .class
```

Every target depends on `classes`, so a build failure shows up before a
test runs.  The `test` target runs them in the order above.

`test-compile` writes into `tmp/tests/` (`build.tmp`), copies
`Hello.scm` there, compiles it with `-d tmp/tests -T Hello`, checks that
`Hello.class` appeared, and then runs `kawa.repl Hello` with `tmp/tests`
first on the classpath.  That last step is the only place where a class
file produced by the writer is read back and verified by the JVM as a
module, rather than merely executed from memory.

`test-reader` goes the other way: it parses real class files and class
files built in memory with ASM, without loading any of them, so the
namespace policy and the collision rule are exercised without writing
files.

`test-cli` starts real child JVMs with the same class path and checks
argument parsing and exit status, then compiles one file with `--target 7`
and one with `--main` and runs the generated main class directly.

## Coverage against the manuals

`USER-MANUAL.txt` / `USER-MANUAL.html`:

| Manual section | Covered by |
| --- | --- |
| 3.2 command-line options (`-e`, `--help`, `--version`, `-w`, `--servlet`, bad option) | `test-smoke`, `test-cli` |
| 3.4 scripts and shebang comments | `tests/syntax.scm` (shebang, continuation), `tests/cli.scm` (`--scriptN`) |
| 3.5 exit status | every target: an uncaught error exits non-zero; `test-cli` checks the child status |
| 4.1 comments, reader directives, `#!fold-case` | `tests/syntax.scm` |
| 4.2 identifiers (bar-quoted, backslash, hex escape) | `tests/syntax.scm` |
| 4.3 numbers (radix, exactness, rationals, exponent markers) | `tests/syntax.scm`, `tests/core.scm`, `tests/data.scm` |
| 4.4 datum labels and cycles | `tests/manual.scm` |
| 4.5 hash-prefixed forms (uniform vectors, keywords, `#/.../`) | `tests/syntax.scm`, `tests/data.scm` |
| 4.6 colon notation (static field, array length, cast, namespaces) | `tests/syntax.scm` |
| 4.8 definitions inside a body | `tests/syntax.scm` |
| 4.9 macros (`let-syntax`, `letrec-syntax`, `define-macro`, `syntax-case`) | `tests/syntax.scm` |
| 4.10 `cond-expand`, `provide`, `(features)` | `tests/syntax.scm` |
| 5.1 booleans and conditionals | `tests/core.scm` |
| 5.2 definitions and binding (`define-constant`, `fluid-let`, `letrec*`, `define-values`, `receive`) | `tests/core.scm` |
| 5.3 promises (`delay-force`, blank promise) | `tests/core.scm` |
| 5.4 exceptions (`guard`, `with-exception-handler`) | `tests/manual.scm`, `tests/java.scm` |
| 5.5 threads (`future`) | `tests/manual.scm` |
| 5.6 system inquiry (`current-second`, `current-jiffy`, environment, `command-line`) | `tests/manual.scm` |
| 6.2 multiple values | `tests/core.scm`, `tests/libs.scm` |
| 6.3 continuations and `dynamic-wind` | `tests/core.scm` |
| 6.4 procedure properties | `tests/syntax.scm` |
| 6.5 `apply` with leading arguments | `tests/syntax.scm` |
| 7.1-7.3 symbols, namespaces, keywords | `tests/syntax.scm` |
| 8.1-8.5 argument lists, arity errors, `case-lambda`, setters | `tests/syntax.scm`, `tests/core.scm` |
| 9.1-9.3 numbers and bitwise operations | `tests/data.scm` |
| 9.4 characters (Unicode scalar values, categories) | `tests/data.scm` |
| 9.5-9.6 strings (mutation, comparison, escapes) | `tests/data.scm` |
| 9.7 regular expressions | `tests/data.scm`, `tests/libs.scm` |
| 10.1-10.2 lists and vectors | `tests/data.scm`, `tests/libs.scm` |
| 10.3 uniform vectors and bytevectors | `tests/data.scm` |
| 10.4 multidimensional arrays | `tests/data.scm`, `tests/manual.scm` |
| 10.5 streams | `tests/data.scm` |
| 10.6 hash tables (SRFI 69 and R6RS) | `tests/libs.scm`, `tests/data.scm` |
| 11.1 environments and `eval` | `tests/core.scm`, `tests/manual.scm` |
| 11.2 locations | `tests/core.scm` |
| 11.3 parameter converters | `tests/core.scm` |
| 12.1 ports (text and binary) | `tests/libs.scm` |
| 12.2 paths | `tests/manual.scm` |
| 12.4 formatting | `tests/libs.scm`, `tests/manual.scm` |
| 13.2 classes (`init:`, static members) | `tests/manual.scm`, `tests/objects.scm` |
| 13.3 records | `tests/core.scm` |
| 13.4 anonymous classes and object literals | `tests/manual.scm`, `tests/objects.scm` |
| 13.5 enumeration types | `tests/objects.scm` |
| 14 Java interoperability | `tests/java.scm` (explicit procedures, fields, null, `javax.script`), `tests/objects.scm`, `tests/compile` |
| 15.2-15.3 libraries and import sets | `tests/syntax.scm` |
| 15.4-15.6 modules (load and compile paths) | `tests/project/`, `test-compile` |
| 16 compiling and packaging | `test-compile`, `test-cli` (`--main`, `--target`) |
| 17.1 namespace printing | `tests/syntax.scm` (`(namespace "foo")`) |
| 21 building and testing with the ASM jars | this file and the targets above |
| 22.3-22.4 reading a class file, runtime namespace | `tests/reader.scm` |

`INTERNAL-MANUAL.html` describes the source level (ClassType, CodeAttr,
the emitter), which Scheme code cannot address directly.  The parts that
can be observed from Scheme are exercised indirectly:

| Internal topic | How it shows up here |
| --- | --- |
| class file layout: fields, methods, attributes | `tests/objects.scm`, `tests/syntax.scm` |
| CodeAttr as assembler: stack, locals, jumps | `tests/core.scm`, `tests/objects.scm`: loops, `do`, `case`, deep expressions |
| StackMapTable / frame replay | every branch and every `try-catch` above; `tests/compile` verifies the written file |
| exception tables | `tests/objects.scm`, `tests/compile` |
| constant pool and class references | `tests/syntax.scm` (Java statics), `tests/java.scm` (arrays, strings) |
| `.class` reader and the `gnu.kawa.runtime` namespace | `tests/reader.scm`: policy on/off, raw parse, shape collisions, malformed bytes |

## Notes and limits

- `(exit n)` is not tested inside a test file: a successful `(exit 0)`
  would end the file before `finish!`.  Exit status is covered by the
  targets themselves, which fail on any non-zero status.
- The suite assumes a clean build. `build.classes` is the repository root
  and `kawac` skips `.scm` files whose `.class` is newer, so after
  changing compiler code run `ant clean` (or delete the stale
  `kawa/lib/*.class` files) before `ant test`.

### Manual claims this tree does not support

The ERRATA repair pass brought the manual and the implementation back
into agreement: array construction, the explicit field procedures,
`location?`, `--script N`, and exit status are now stated in the manual
the way the tree behaves and the working forms are exercised here.
Two class-method shapes cannot be given sensible semantics from the
class path — a required-argument `*init*` on an object literal and
`#!key` in a class method — and are compile-time errors rather than
invalid class files; `../ERRATA` records the messages and the
regressions.  The tests assert only behaviour that works, plus the two
cli checks that the diagnostics are reported.

## Where the details are

- `BYTECODE` (tree root, plain text): the class-file format, the constant
  pool, attributes, the instruction set, exception tables, verification
  frames, the frame replay algorithm, the reader policy, worked examples
  and the VerifyError catalogue.
- `INTERNAL-MANUAL.html` chapters 20-22: the writer, the reader and this
  harness at source level.
- `USER-MANUAL.html` chapters 21-22: the same from a builder's point of
  view, including how to read the output of these targets.
