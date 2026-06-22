# C-Minus → MIPS Compiler

[![CI](https://github.com/DayanaGCruz/mini-compiler/actions/workflows/ci.yml/badge.svg)](https://github.com/DayanaGCruz/mini-compiler/actions/workflows/ci.yml)
![language](https://img.shields.io/badge/language-C-blue.svg)
![front%20end](https://img.shields.io/badge/front%20end-flex%20%2B%20bison-informational.svg)
![target](https://img.shields.io/badge/target-MIPS32-orange.svg)
![license](https://img.shields.io/badge/license-MIT-green.svg)

A small but complete optimizing compiler, written in C, that translates **C-Minus**
(a statically typed subset of C) into runnable **MIPS assembly**. It implements the
full pipeline — lexing, parsing, AST construction, a three-address-code (TAC)
intermediate representation, four optimization passes, and a stack-based MIPS code
generator — in roughly **8,000 lines of hand-written C** with no dependencies beyond
the C standard library, `flex`, and `bison`.

The generated assembly runs on the [SPIM / QtSpim](http://spimsimulator.sourceforge.net/)
MIPS simulator.

---

## Pipeline

```
  source.cm
     │
     ▼  ┌───────────────┐   tokens    ┌───────────────┐    AST     ┌───────────────┐
        │   Scanner     │ ──────────► │    Parser     │ ─────────► │      AST      │
        │  scanner.l    │             │   parser.y    │            │   ast.c/.h    │
        │   (flex)      │             │   (bison)     │            └───────┬───────┘
        └───────────────┘             └───────────────┘                    │
                                                                           ▼
        ┌───────────────┐  optimized  ┌───────────────┐    TAC     ┌───────────────┐
 out.s  │  Code Gen     │ ◄────────── │   Optimizer   │ ◄───────── │    TAC Gen    │
 ◄───── │  codegen.c    │     TAC     │    tac.c      │            │     tac.c     │
        └───────────────┘             └───────────────┘            └───────────────┘

  The symbol table (symtab.c) and centralized diagnostics (errors.c)
  thread through every phase and attach source-line info to errors.
```

Each phase is a separate translation unit communicating through the shared `ASTNode`
and `TACInstr` types, so a stage can be read, tested, or replaced in isolation.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for a phase-by-phase walkthrough of the
implementation.

---

## Example

A program with a compile-time-computable expression:

```c
// demo.cm
void main() {
  int x;
  int y;
  x = 6;
  y = x * 7;
  print(y);
}
```

```sh
./minicompiler demo.cm demo.s
```

**Constant folding** and **copy propagation** evaluate `x * 7` at compile time, so the
code generator emits a single immediate load instead of a multiply:

```mips
main:
    li   $t0, 42        # 6 * 7 folded at compile time
    move $a0, $t0
    li   $v0, 1         # syscall 1: print integer
    syscall
    ...
```

---

## Quick start

**Prerequisites:** `gcc`, `flex`, `bison`, and (to *run* the output) a MIPS simulator
such as `spim` / QtSpim.

```sh
make                              # build ./minicompiler (regenerates the scanner/parser)
./minicompiler input.cm output.s  # compile a C-Minus program to MIPS
spim -file output.s               # run it in the simulator
```

Optional benchmarking (compile-time metrics, and runtime metrics if `--benchmark` is given):

```sh
./minicompiler --benchmark input.cm output.s        # also executes output.s via spim
./minicompiler --spim /path/to/spim input.cm out.s  # point at a non-PATH simulator
```

The benchmark summary reports wall/CPU time and peak RSS for the compile (and the run),
plus TAC instruction counts before vs. after optimization, temporaries allocated, and
the size of the emitted assembly.

---

## Language features

- **Types:** `int`, `float`, `char` (with escape sequences), `bool` (`true`/`false`), `void`.
- **Data structures:** one-dimensional arrays of any scalar type, and `struct` types with
  typed fields, struct variables, struct assignment, and nested field/array access chains.
- **Expressions:** arithmetic (`+ - * /`), relational (`< <= > >=`), equality (`== !=`),
  logical (`&& || !`), unary minus, ternary `?:`, parentheses, and implicit `int → float`
  promotion.
- **Control flow:** `if`/`else`, `while`, `switch` with `case`/`default`/`break`.
- **Functions:** typed top-level functions, recursion, up to four positional parameters
  (scalar, sized/unsized array, or struct-by-value), `void` parameter lists, and built-in
  `input()` / `output()` helpers linked in only when referenced.
- **Diagnostics:** the lexer rejects malformed identifiers/characters and suggests keywords
  for likely typos (e.g. `fi` → `if`); the parser and semantic checks flag redeclarations,
  undeclared identifiers/structs, and call-site arity mismatches — each with the source line.

## Optimizer

The AST is lowered to three-address code, which the optimizer then rewrites:

- **Constant folding** — evaluate compile-time-constant expressions.
- **Copy propagation** — replace variables with their known constant/copy values.
- **Loop unrolling** — fully unroll small counted loops (bounded by a trip-count limit).
- **Dead-code elimination** — drop assignments whose results are never used.

## Code generation

The backend emits MIPS32 for SPIM: stack-frame allocation per function, `$t0–$t7` for
expression temporaries, syscalls for I/O, and **runtime guards** that trap array
out-of-bounds accesses and division by zero with a diagnostic message.

---

## Testing

```sh
make test    # builds, then compiles+runs every sample and diffs against its .expected baseline
```

- **22 positive samples** (`tests/*.cm`) — each paired with a golden `*.expected` file; the
  harness compiles, executes under SPIM, normalizes simulator boilerplate, and diffs the output.
- **6 diagnostic samples** (`negative-tests/*.cm`) — programs that should be *rejected*,
  exercising the semantic checker and runtime guards (bad indices, arity errors, undeclared
  identifiers, division by zero). Run e.g. `./minicompiler negative-tests/identifier_errors.cm`
  to view the emitted diagnostics.

> `make test` (a thin wrapper around `tests/run_tests.sh`) requires `spim` on your `PATH`.

---

## Project layout

```
src/                       Compiler sources
  scanner.l / parser.y     Lexer and grammar (flex / bison)
  ast.c, ast.h             AST node definitions and constructors
  symtab.c, symtab.h       Symbol table: scopes, offsets, struct layouts
  tac.c, tac.h             TAC generation + the four optimization passes
  codegen.c, codegen.h     MIPS code generation
  errors.c, errors.h       Centralized diagnostics and identifier/scope tables
  main.c                   CLI, phase orchestration, benchmarking
docs/                      ARCHITECTURE.md — phase-by-phase walkthrough
tests/, negative-tests/    Sample programs and golden outputs
build/                     Generated objects + flex/bison output (git-ignored)
```

`make` writes all generated files — Flex/Bison output and object files into `build/`, and the
`minicompiler` binary at the repo root — none of which are committed; run `make clean` to
remove them.

## Limitations / scope

By design (this is a teaching-scale compiler):

- Targets the SPIM/QtSpim MIPS32 simulator rather than a hardware ABI.
- Functions take up to four positional parameters; arrays are one-dimensional.
- The optimizer focuses on the four passes above rather than a general data-flow framework.

---

## Acknowledgments

Built for **CST-405 (Compiler Design)** at Grand Canyon University, starting from the course
[starter materials](https://github.com/isac-artzi/CST-405) and extended well beyond them
(booleans, chars, arrays, structs, typed functions/recursion, `switch`/`while`, the optimizer,
runtime guards, and benchmarking). Per course policy, an AI assistant was used as a coding aid
during development.

## License

[MIT](LICENSE) © Dayana Gonzalez Cruz
