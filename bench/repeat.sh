#!/bin/sh
# Run from the product directory after building the pinned stock Expo hosts.
set -eu
if [ "$#" != 3 ]; then
    echo 'Usage: sh bench/repeat.sh PREVIOUS_CLI STOCK_HOSTS_DIR OUTPUT_DIRECTORY' >&2
    exit 2
fi
previous=$(realpath "$1")
stock=$(realpath "$2")
out=$(realpath -m "$3")
cmp bin/ibex3 "$stock/ibex3"
cmp bin/ibex3c "$stock/ibex3c"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
v -prod -o "$work/native" bench/embedded
v -prod -o "$work/linked" bench/linked-host
v -prod -o "$work/varying" bench/varying/main.v
for seed in 8053 8054 8055; do
    dir="$out/run-$seed"
    python3 -B bench/parity.py --previous "$previous" --expo-host "$stock/embedded" \
        --out "$dir" --hosts "$work" --seed "$seed"
    node bench/session.mjs > "$dir/sessions.json"
    python3 -B bench/varying/run.py --node --v-host "$work/varying" --expo-host "$stock/varying" > "$dir/varying.json"
    python3 -B bench/compare.py "$dir" --json > "$dir/comparison.json"
    python3 -B bench/compare.py "$dir" > "$dir/comparison.md"
    head -14 "$dir/comparison.md"
done
