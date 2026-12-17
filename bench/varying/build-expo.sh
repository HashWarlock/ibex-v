#!/bin/sh
set -eu
if [ "$#" -ne 2 ]; then
    echo "Usage: sh $0 EXPO_CHECKOUT OUTPUT_BINARY" >&2
    exit 2
fi
pin=d6968a41acdacf3c0c6f3066ce72da7a62c7573b
if [ "$(git -C "$1" rev-parse HEAD)" != "$pin" ] ||
    ! git --no-optional-locks -C "$1" diff --quiet HEAD --; then
    echo "Expected a clean expo/ibex checkout at $pin" >&2
    exit 1
fi

if [ -n "${CARGO_TARGET_DIR:-}" ]; then
    target=$CARGO_TARGET_DIR
else
    target=$(mktemp -d)
    trap 'rm -rf "$target"' EXIT
fi
# Match the default ibex3 release build, including the VM's shared-memory feature.
export CARGO_PROFILE_RELEASE_OPT_LEVEL=1 CARGO_PROFILE_RELEASE_LTO=off
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
cargo +1.99.1 build --quiet --frozen --release -j2 --manifest-path "$1/Cargo.toml" \
    --target-dir "$target" -p ibex-vm -p ibex-value --features ibex-vm/shared-memory
rustc +1.99.1 --edition 2024 -C opt-level=1 -C codegen-units=16 -C lto=off \
    -C panic=abort -C strip=symbols -L "dependency=$target/release/deps" \
    --extern "ibex_vm=$target/release/libibex_vm.rlib" \
    --extern "ibex_value=$target/release/libibex_value.rlib" "$(dirname "$0")/main.rs" -o "$2"
