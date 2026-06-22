# Native C reference

`stress-test-c.c` is a hand-written C implementation of the same program as
[`../stress_test.cm`](../stress_test.cm) — the same globals, structs, and logic, with a
small `print()` shim over `printf`.

It serves as an independent **oracle** for the compiler: compiling and running it with a
standard C compiler reproduces [`../stress_test.expected`](../stress_test.expected)
exactly, which is how that golden baseline was validated.

## Usage

```sh
cc -O2 -o stress-test-c stress-test-c.c
./stress-test-c | diff - ../stress_test.expected   # prints nothing if they match
```

The compiled `stress-test-c` binary is git-ignored.
