#!/bin/sh
set -eu
kind=staticlib
name=libibex_linked.a
if [ "${1:-}" = --shared ]; then
    shift
    kind=cdylib
    name=libibex_linked.so
fi
if [ "$#" -ne 1 ]; then
    echo 'Usage: sh linked/build.sh [--shared] EXPO_CHECKOUT' >&2
    exit 2
fi
pin=d6968a41acdacf3c0c6f3066ce72da7a62c7573b
if [ "$(git -C "$1" rev-parse HEAD)" != "$pin" ] ||
    ! git --no-optional-locks -C "$1" diff --quiet HEAD --; then
    echo "Expected a clean expo/ibex checkout at $pin" >&2
    exit 1
fi
here=$(cd "$(dirname "$0")" && pwd)
out=${IBEX_LINKED_OUTPUT:-"$here/../bin"}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
target=${IBEX_LINKED_TARGET:-"$work/target"}
# Match ibex3's VM features and optimization settings. Use unwind at the FFI boundary.
export CARGO_PROFILE_RELEASE_OPT_LEVEL=1 CARGO_PROFILE_RELEASE_LTO=off
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
export CARGO_PROFILE_RELEASE_PANIC=unwind
cargo +1.99.1 build --quiet --frozen --release -j2 --manifest-path "$1/Cargo.toml" \
    --target-dir "$target" -p ibex-vm -p ibex-value --features ibex-vm/shared-memory
cp "$here/bridge.rs" "$1/crates/ibex-cli/src/json_out.rs" "$work/"
rustc +1.99.1 --edition 2024 --crate-type "$kind" --crate-name ibex_linked \
    -C opt-level=1 -C codegen-units=16 -C lto=off -C panic=unwind \
    -L "dependency=$target/release/deps" \
    --extern "ibex_vm=$target/release/libibex_vm.rlib" \
    --extern "ibex_value=$target/release/libibex_value.rlib" \
    "$work/bridge.rs" -o "$work/$name"
strip -g "$work/$name"
mkdir -p "$out"
mv "$work/$name" "$out/$name"
