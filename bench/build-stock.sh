#!/bin/sh
# Rebuild Expo's default CLI and the two in-process benchmark hosts using
# exactly the VM and value libraries Cargo selected for the stock workspace.
set -eu
if [ "$#" -ne 2 ]; then
    echo "Usage: sh bench/build-stock.sh EXPO_CHECKOUT OUTPUT_DIRECTORY" >&2
    exit 2
fi
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
src=$(CDPATH= cd -- "$1" && pwd -P)
out=$(realpath -m -- "$2")
case "$out/" in
    "$src/"*) echo 'Place the build directory outside the Expo checkout.' >&2; exit 2 ;;
esac
pin=d6968a41acdacf3c0c6f3066ce72da7a62c7573b
if [ "$(git -C "$src" rev-parse HEAD)" != "$pin" ] ||
    ! git --no-optional-locks -C "$src" diff --quiet HEAD --; then
    echo "Expected a clean expo/ibex checkout at $pin" >&2
    exit 1
fi
if env | grep -Eq '^(CARGO_PROFILE_[A-Z_0-9]+|CARGO_BUILD_TARGET|CARGO_([A-Z_0-9]+_)?RUSTFLAGS|RUSTFLAGS)='; then
    echo 'Clear Cargo profile, target and rustflags overrides before measuring stock Expo.' >&2
    exit 1
fi
version=+1.99.1
rustc "$version" -vV | grep -qx 'host: x86_64-unknown-linux-gnu' || {
    echo 'Expected the x86_64-unknown-linux-gnu Rust host.' >&2
    exit 1
}
mkdir -p "$out"
export CARGO_TARGET_DIR="$out/target"
stage=$(mktemp -d "$out/.stock.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
cd "$src"

# Select both binaries at workspace level so the dependency features match
# the default upstream build. --frozen enforces the lockfile and offline mode.
cargo "$version" build --quiet --frozen --release -j3 --bin ibex3 --bin ibex3c \
    --message-format=json-render-diagnostics >"$stage/artifacts.jsonl"
python3 - "$stage" <<'PY'
import json
from pathlib import Path
import sys

stage = Path(sys.argv[1])
required = {"ibex_vm": ".rlib", "ibex_value": ".rlib", "ibex3": "", "ibex3c": ""}
with (stage / "artifacts.jsonl").open() as messages:
    for line in messages:
        msg = json.loads(line)
        if msg["reason"] != "compiler-artifact":
            continue
        name = msg["target"]["name"]
        if name not in required:
            continue
        # Cargo also builds ibex-value without optimizations for build scripts.
        # Only the opt-level 3 artifact belongs to the release executable.
        if msg["profile"]["opt_level"] != "3" or msg["profile"]["debug_assertions"]:
            continue
        if name == "ibex_vm" and "shared-memory" not in msg["features"]:
            raise SystemExit("Workspace VM lacks shared-memory support")
        ext = required[name]
        files = [p for p in msg["filenames"] if p.endswith(ext)] if ext else [msg["executable"]]
        if len(files) != 1 or not files[0] or (stage / name).exists():
            raise SystemExit(f"Missing or ambiguous Cargo artifact for {name}")
        (stage / name).write_text(files[0])
for name in required:
    if not (stage / name).exists():
        raise SystemExit(f"No Cargo artifact for {name}")
PY
for cli in ibex3 ibex3c; do
    install -m 755 "$(cat "$stage/$cli")" "$out/$cli"
done
echo "Stock CLI and compiler ready in $out"

# Mirror the checkout's [profile.release] for these standalone Rust hosts.
build_host() {
    rustc "$version" --edition 2024 -C opt-level=3 -C lto=fat -C codegen-units=1 \
        -C panic=abort -C strip=symbols -L "dependency=$CARGO_TARGET_DIR/release/deps" \
        --extern "ibex_vm=$(cat "$stage/ibex_vm")" \
        --extern "ibex_value=$(cat "$stage/ibex_value")" \
        "$here/$1/main.rs" -o "$stage/$2"
    install -m 755 "$stage/$2" "$out/$2"
    echo "Ready $out/$2"
}
build_host expo-embedded embedded &
first=$!
build_host varying varying &
second=$!
status=0
wait "$first" || status=1
wait "$second" || status=1
exit "$status"
