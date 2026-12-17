#!/bin/sh
# Linux x86-64, V 0.5.3, GCC and GNU ld (binutils >= 2.38).
# PGO uses examples and language conformance exercises only.
set -eu
if [ "$#" -gt 1 ]; then
    echo "Usage: sh tools/optimized-release.sh [OUTPUT]" >&2
    exit 2
fi
case "$(uname -sm)" in
    'Linux x86_64') ;;
    *) echo "This build targets Linux x86-64." >&2; exit 1 ;;
esac
export LC_ALL=C TZ=UTC
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
output=${1:-"$root/bin/ibex-v"}
mkdir -p -- "$(dirname -- "$output")"
dest=$(CDPATH= cd -- "$(dirname -- "$output")" && pwd)
output=$dest/$(basename -- "$output")
work=$(mktemp -d "$dest/.ibex-pgo.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
compiler=$(command -v gcc)
"$compiler" -O2 -fPIC -Wall -Wextra -Werror -c "$root/tools/cli-gc.c" -o "$work/cli-gc.o"
export IBEX_GCC="$compiler" IBEX_PGO="$work"

# Run both passes over the same V-generated C, in the same directory and
# with identical object names. V compiles its runtime dependencies separately.
cat >"$work/gcc" <<'DRIVER'
#!/bin/sh
set -eu
case " $* " in
    *' -o out src.c '*) ;;
    *) exec "$IBEX_GCC" "$@" ;;
esac
# The V driver supplies -w, which also silences missing-profile errors.
for arg in "$@"; do
    shift
    if [ "$arg" != -w ]; then set -- "$@" "$arg"; fi
done
set -- "$@" "$IBEX_PGO/cli-gc.o" -Wl,--wrap=v_gc_init -flto=2 -ffunction-sections -fdata-sections -Wl,--gc-sections,-z,pack-relative-relocs \
    -frandom-seed=ibex-v "-ffile-prefix-map=$PWD=." "-fprofile-prefix-path=$PWD"
profiles=$IBEX_PGO/profiles
mkdir "$profiles"
"$IBEX_GCC" "$@" "-fprofile-generate=$profiles"
cp "$IBEX_PGO/inventory.ts" inventory.ts
./out check inventory.ts >/dev/null
test "$(./out inventory.ts)" = "29 36 5 29,36"
./out compile inventory.ts -o inventory.vib >/dev/null
./out --json inventory.vib >/dev/null
# Block shadowing, object destructuring and a named recursive closure.
./out --json -e 'let x=1; {let x=2; console.log(x)} console.log(x)' >/dev/null
./out -e 'const {a,...rest}={a:1,b:2,c:3}; console.log(a,Object.keys(rest).join(","))' >/dev/null
./out --print-result -e 'const fact=function f(n){return n<=1?1:n*f(n-1)}; fact(6)' >/dev/null
test -s "$(find "$profiles" -type f -name '*.gcda' -print -quit)"
"$IBEX_GCC" "$@" "-fprofile-use=$profiles" -Werror=missing-profile -Werror=coverage-mismatch
touch "$IBEX_PGO/used"
DRIVER
chmod 700 "$work/gcc"

# Supply the example's inventory and fee callback in the guest for training.
cd "$root"
cat examples/embed/rules.ts >"$work/inventory.ts"
cat >>"$work/inventory.ts" <<'GUEST'

const inventory = JSON.parse('{"available":10,"price":12,"receipts":[]}');
function fee(count: number): number { return count < 3 ? 5 : 0; }
const totals = [];
for (const quantity of [2, 3]) totals.push(reserve(quantity));
console.log(totals[0], totals[1], inventory.available, inventory.receipts.join(","));
GUEST

v -prod -cc "$work/gcc" -cflags -DGC_INITIAL_HEAP_SIZE=524288 \
    -d ibex_linked -d ibex_linked_shared -o "$work/ibex-v" cmd/ibex-v
if [ ! -f "$work/used" ]; then
    echo "V did not run both GCC profile passes. Check the V compiler version." >&2
    exit 1
fi
test "$("$work/ibex-v" "$work/inventory.ts")" = "29 36 5 29,36"
python3 tools/test-cli-gc.py "$work/ibex-v"
chmod 755 "$work/ibex-v"
mv -fT -- "$work/ibex-v" "$output"
printf 'Optimized CLI written to %s\n' "$output"
