#!/bin/sh
# Build test executables in a private directory alongside their runtime.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
work=$(cd "$work" && pwd)
lib=libibex_linked.so
cp "bin/$lib" "$work/$lib"
v -cc gcc -d ibex_linked_shared -o "$work/linked-tests" linked/linked_test.v
"$work/linked-tests"
v -cc gcc -d ibex_linked -d ibex_linked_shared -o "$work/cli-tests" cmd/ibex-v/linked_test.v
"$work/cli-tests"
v -cc gcc -d ibex_linked -d ibex_linked_shared -o "$work/ibex-v" cmd/ibex-v

# Prove the loader follows the real executable, not its invocation symlink.
mkdir "$work/isolated"
ln -s "$work/ibex-v" "$work/isolated/through-link"
"$work/isolated/through-link" --engine linked --describe --json > "$work/ok"
grep -Fq '"lockedDown":true' "$work/ok"

# A load fault must produce an actionable CLI error with no engine fallback.
cp "$work/ibex-v" "$work/isolated/ibex-v"
cd "$work"
expect_load_error() {
    rc=0
    LD_LIBRARY_PATH="$work" isolated/ibex-v --engine linked --json --describe > failed || rc=$?
    test "$rc" = 2
    grep -Fq '"exitCode":2' failed
    grep -Fq "$1" failed
}
expect_load_error "cannot load sibling $lib"
test "$(isolated/ibex-v --print-result -e '6 * 7')" = 42

# A stub with every session symbol but the wrong ABI must be refused. Its
# constructor also catches eager loads by V-only invocations.
gcc -fPIC -shared -x c -o "isolated/$lib" - <<'C'
#include <stdio.h>
#include <stdint.h>
__attribute__((constructor)) static void trace_load(void) { fputs("loaded", stderr); }
uint32_t ibex_linked_abi(void) { return 42; }
void ibex_linked_open(void) {}
void ibex_linked_turn(void) {}
void ibex_linked_close(void) {}
C
test "$(isolated/ibex-v --engine v --print-result -e '6 * 7' 2> trace)" = 42
test ! -s trace
expect_load_error "incompatible $lib" 2> trace
grep -Fq loaded trace
# The ABI number alone does not guarantee that the runtime is complete.
gcc -fPIC -shared -x c -o "isolated/$lib" - <<'C'
#include <stdint.h>
uint32_t ibex_linked_abi(void) { return 1; }
C
expect_load_error "incompatible $lib"
echo 'Shared runtime, CLI, loader and ABI checks passed.'
