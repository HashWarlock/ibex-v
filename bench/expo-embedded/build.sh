#!/bin/sh
set -eu
if [ "$#" -ne 2 ]; then
    echo 'Usage: sh bench/expo-embedded/build.sh EXPO_CHECKOUT OUTPUT_BINARY' >&2
    exit 2
fi
pin=d6968a41acdacf3c0c6f3066ce72da7a62c7573b
if [ "$(git -C "$1" rev-parse HEAD)" != "$pin" ] ||
    ! git --no-optional-locks -C "$1" diff --quiet HEAD --; then
    echo "Expected a clean expo/ibex checkout at $pin" >&2
    exit 1
fi
target=$(mktemp -d)
trap 'rm -rf "$target"' EXIT
# Match the VM features linked into the bundled default ibex3 executable.
export CARGO_PROFILE_RELEASE_OPT_LEVEL=1 CARGO_PROFILE_RELEASE_LTO=off
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
cargo +1.99.1 build --frozen --release -j1 --manifest-path "$1/Cargo.toml" \
    --target-dir "$target" -p ibex-vm --features shared-memory
rustc +1.99.1 --edition 2024 -C opt-level=1 -C codegen-units=16 -C lto=off \
    -C panic=abort -C strip=symbols -L "dependency=$target/release/deps" \
    --extern "ibex_vm=$target/release/libibex_vm.rlib" "$(dirname "$0")/main.rs" -o "$2"
