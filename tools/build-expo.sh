#!/bin/sh
# Keep the complete set of Cargo dependency files in one clean target directory.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
revision=d6968a41acdacf3c0c6f3066ce72da7a62c7573b
scratch=$(mktemp -d "${TMPDIR:-/tmp}/ibex-expo.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
src=$scratch/ibex

git clone --no-checkout https://github.com/expo/ibex.git "$src"
git -C "$src" checkout --detach "$revision"
test "$(git -C "$src" rev-parse HEAD)" = "$revision"
(
    cd "$src"
    export CARGO_TARGET_DIR="$PWD/target"
    cargo +1.99.1 build --locked --release -j4 --bin ibex3c --bin ibex3
    # The all-features build reuses the ibex3 output path.
    cp target/release/ibex3 target/release/ibex3-default
    export CARGO_PROFILE_RELEASE_OPT_LEVEL=1 CARGO_PROFILE_RELEASE_LTO=off
    export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
    cargo +1.99.1 build --locked --release -j4 -p ibex-aot-rt
    cargo +1.99.1 build --locked --release -j4 -p ibex-cli --all-features --bin ibex3
    cargo +1.99.1 build --locked --release -j4 -p ibex-agent --all-features --bin ibex3-agent
)

python3 "$root/tools/expo-notices.py" "$src"
mkdir -p "$root/bin"
release=$src/target/release
install -m 755 "$release/ibex3-default" "$root/bin/ibex3"
install -m 755 "$release/ibex3" "$root/bin/ibex3-full"
install -m 755 "$release/ibex3c" "$release/ibex3-agent" "$root/bin/"
install -m 644 "$release/libibex_aot_rt.a" "$root/bin/"
