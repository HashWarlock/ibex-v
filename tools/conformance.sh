#!/bin/sh
# Run the original Expo interpreter suite against one explicitly selected engine.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
bin=$here/../bin
mode=${1-expo}

suite=${2-conformance}
usage() {
    echo "Usage: sh tools/conformance.sh [expo|v|direct|linked] [conformance|test262-core|real-libs]" >&2
    exit 2
}

require_bin() {
    if [ ! -x "$1" ]; then
        echo "Missing executable $1. Run $2 first." >&2
        exit 2
    fi
}

[ "$#" -le 2 ] || usage
case "$suite" in conformance|test262-core|real-libs) ;; *) usage ;; esac
case "$mode" in
    direct)
        IBEX3C_BIN=$bin/ibex3c
        IBEX3_BIN=$bin/ibex3
        echo 'Direct Expo baseline with ibex3c and ibex3 defaults.' >&2
        ;;
    v|expo|linked)
        require_bin "$bin/ibex-v" 'mise run build'
        export IBEX_V_TEST_ENGINE="$mode"
        IBEX3C_BIN=$here/drivers/compile
        IBEX3_BIN=$here/drivers/run
        echo "ibex-v --engine $mode with 1000000 fuel, 32 MiB heap, seed 1 and clock 0 ms." >&2
        ;;
    *) usage ;;
esac

if [ "$mode" != v ]; then
    require_bin "$bin/ibex3c" 'sh tools/build-expo.sh'
    require_bin "$bin/ibex3" 'sh tools/build-expo.sh'
fi

# AOT changes the harness to run standalone binaries, bypassing our runtime.
export IBEX3C_BIN IBEX3_BIN IBEX3_AOT=0 IBEX3_FEEDBACK=off
echo "Interpreter suite against $(node --version) or each fixture's expected output." >&2
exec node "$here/upstream/tests/$suite.mjs"
