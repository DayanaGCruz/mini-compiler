#!/usr/bin/env bash
# Diagnostic (negative) test runner.
#
# For each negative-tests/*.cm:
#   - if a matching <name>.experr exists, the compiler MUST reject the program
#     (non-zero exit) and its output MUST contain every substring listed in the
#     .experr file (one expected diagnostic per line);
#   - otherwise the program MUST compile cleanly (exit 0). These are the valid
#     optimizer / runtime-guard demos that happen to live alongside the error
#     cases.
#
# Every check is at compile time, so no MIPS simulator is required.
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
MINICOMPILER="$REPO_ROOT/minicompiler"
DIR="$REPO_ROOT/negative-tests"

if [[ ! -x "$MINICOMPILER" ]]; then
  echo "error: build minicompiler before running tests (run make)" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

pass=0
fail=0

printf "Running negative tests...\n\n"

for cm in "$DIR"/*.cm; do
  base=$(basename "${cm%.cm}")
  experr="$DIR/$base.experr"
  out="$tmp/$base.out"

  "$MINICOMPILER" "$cm" "$tmp/$base.s" >"$out" 2>&1
  status=$?

  if [[ -f "$experr" ]]; then
    if [[ $status -eq 0 ]]; then
      echo "[FAIL] $base (compiled cleanly but should have been rejected)"
      fail=$((fail + 1))
      continue
    fi
    missing=""
    while IFS= read -r needle; do
      [[ -z "$needle" ]] && continue
      grep -qF -- "$needle" "$out" || missing="$needle"
    done <"$experr"
    if [[ -n "$missing" ]]; then
      echo "[FAIL] $base (rejected, but missing expected diagnostic: $missing)"
      fail=$((fail + 1))
    else
      echo "[PASS] $base (rejected as expected)"
      pass=$((pass + 1))
    fi
  else
    if [[ $status -eq 0 ]]; then
      echo "[PASS] $base (valid program, compiles)"
      pass=$((pass + 1))
    else
      echo "[FAIL] $base (expected to compile, but exited $status)"
      fail=$((fail + 1))
    fi
  fi
done

printf "\nNegative tests: %d passed, %d failed\n" "$pass" "$fail"
exit $((fail == 0 ? 0 : 1))
