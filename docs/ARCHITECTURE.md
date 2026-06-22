# Architecture

This document walks through how the compiler turns a C-Minus source file into MIPS
assembly, phase by phase, and points at the code that implements each step. For a
feature-level overview see the [README](../README.md).

## Pipeline overview

```
source.cm
   │  scanner.l (Flex)        tokens
   ▼
 Lexer ───────────────────────────────►  Parser  (parser.y, Bison)
                                            │  builds the AST as it reduces
                                            ▼
                                          AST  (ast.c / ast.h)
                                            │  generateTAC()
                                            ▼
                              Three-Address Code  (tac.c / tac.h)
                                            │  optimizeTAC()
                                            ▼
                                  Optimized TAC
                                            │  generateMIPS()
                                            ▼
                                  MIPS assembly  (codegen.c)  ──►  output.s
```

Two modules cut across every phase:

- **`symtab.c` / `symtab.h`** — the symbol table: variable kinds, stack offsets, array
  sizes, and struct layouts. Populated during parsing and queried during code generation.
- **`errors.c` / `errors.h`** — centralized diagnostics. The lexer, parser, and semantic
  checks never `printf` errors directly; they call `report*Error()` so the compiler can
  count errors, attach keyword suggestions, and dump identifier/scope tables in one place.

`main.c` is the driver: it opens the input, runs each phase in order, prints the
educational phase banners, and (optionally) collects benchmark metrics.

## Phase 1 — Lexical analysis (`src/scanner.l`)

Flex turns the character stream into tokens (keywords, identifiers, literals,
operators, punctuation). Each token carries its source line so later phases can produce
located diagnostics. The lexer also rejects malformed identifiers and character
literals, and flags identifiers that look like misspelled keywords (e.g. `fi` → `if`)
via `noteKeywordCandidate()` so the parser can suggest a fix.

## Phase 2 — Parsing & AST construction (`src/parser.y`, `src/ast.c`)

Bison applies the grammar and, on each reduction, calls an `ast.c` constructor
(`createBinOp`, `createIf`, `createFuncDecl`, …) to build a node. The result is one
`ASTNode` tree rooted at the global `root`.

`ASTNode` (see `ast.h`) is a single tagged-union type: a `NodeType` discriminator plus a
`union` whose active member depends on the tag. For example a binary operation uses the
`binop { op, left, right }` member; a function declaration uses
`func_decl { returnType, name, params, body }`. Keeping one node type makes the tree
uniform to traverse and print (`printAST`).

Declarations are also recorded in the symbol table here, so redeclarations and scope
information are known before code generation.

## Phase 3 — Intermediate representation: TAC (`src/tac.c`, `src/tac.h`)

`generateTAC()` lowers the AST into **three-address code** — a flat linked list of
instructions where each does at most one operation (`result = arg1 op arg2`).
Expressions are lowered by `generateTACExpr()`, which allocates temporaries
(`t0, t1, …` via `newTemp()`) and returns the name holding each sub-result.

A `TACInstr` records the op, up to two arguments and a result, the inferred `DataType`
of each operand (used for `int`/`float` handling and call validation), and the source
line. Control flow becomes labels plus `TAC_GOTO` / `TAC_IFZ`; functions become
`TAC_FUNC_BEGIN` / `TAC_PARAM` / `TAC_CALL` / `TAC_RETURN`. Flattening to TAC is what
makes the next two phases simple: optimization and code generation both walk a linear
list instead of recursing over a tree.

## Phase 4 — Optimization (`src/tac.c`)

`optimizeTAC()` runs four classic passes over the TAC list:

| Pass | What it does |
| --- | --- |
| Constant folding | Evaluates compile-time-constant expressions (`6 * 7` → `42`). |
| Copy propagation | Replaces a variable with the constant/copy it was last assigned. |
| Loop unrolling | Fully unrolls small counted loops (trip count ≤ `LOOP_UNROLL_LIMIT`). |
| Dead-code elimination | Drops assignments whose results are never read. |

The before/after instruction counts are exposed through `TACMetrics` and surfaced in the
CLI benchmark summary.

## Phase 5 — Code generation (`src/codegen.c`)

`generateMIPS()` walks the optimized TAC and emits MIPS assembly for the SPIM/QtSpim
simulator:

- **Storage** — globals go in `.data`; locals live in a per-function stack frame, with
  offsets taken from the symbol table. `$t0`–`$t7` hold expression temporaries.
- **I/O** — `print` and the `input()` / `output()` built-ins are implemented with MIPS
  syscalls; helper stubs are emitted only when the program actually uses them.
- **Safety** — array accesses are bounds-checked and division is zero-checked at runtime;
  a failing check prints a diagnostic and halts.

## Cross-cutting: the symbol table (`src/symtab.c`)

`SymbolTable` is a dynamically grown array of `Symbol` entries (name, stack offset,
type flags, array size, struct type, parameter/function metadata). `enterScope()` /
`exitScope()` manage per-function locals over the global scope. Struct types are stored
in `StructTable` as field lists with computed offsets, so the code generator can compute
field addresses without re-deriving layout.

## Source map

| File | Responsibility |
| --- | --- |
| `src/scanner.l` | Flex lexer: characters → tokens |
| `src/parser.y` | Bison grammar: tokens → AST (+ declarations) |
| `src/ast.c` / `ast.h` | AST node types and constructors; `printAST` |
| `src/symtab.c` / `symtab.h` | Symbol table, scopes, struct layouts |
| `src/tac.c` / `tac.h` | AST → TAC lowering and the optimization passes |
| `src/codegen.c` / `codegen.h` | TAC → MIPS assembly |
| `src/errors.c` / `errors.h` | Diagnostics, scope/identifier tables, keyword hints |
| `src/main.c` | Driver, phase orchestration, benchmarking |

## Adding a feature

A new binary operator, as an example, touches each phase in turn:

1. **`scanner.l`** — tokenize the operator.
2. **`parser.y`** — add a grammar rule (with the right precedence) that builds a
   `NODE_BINOP` via `createBinOp`, and add the `BinaryOp` enum value in `ast.h`.
3. **`tac.c`** — map the AST op to a `TACOp` in `generateTACExpr`.
4. **`codegen.c`** — emit the MIPS instruction(s) for that `TACOp`.

The same shape (lex → parse/AST → TAC → MIPS) applies to new statements and types, which
is the main payoff of the phase-separated design.
