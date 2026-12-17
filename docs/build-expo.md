# Building the Expo Ibex tools

The compiler, runtimes and SDKs come from [expo/ibex at d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b). Rebuild and distribute the following files together.

| File in `bin/` | Role |
| --- | --- |
| `ibex3c` | Compiler for source and ahead-of-time builds |
| `ibex3` | Bytecode runtime with the upstream default features |
| `ibex3-full` | Runtime with all features available to the upstream CLI |
| `libibex_aot_rt.a` | Static runtime for linking ahead-of-time native programs |
| `ibex3-agent` | Worker for the Python and TypeScript SDKs, built with all agent features |

## Build on a Unix host

Use Git, a POSIX shell, a C toolchain, Python 3.11 or newer, and rustup with toolchain 1.99.1 installed. The build needs access to GitHub and the Cargo registry. From the project root run

```sh
sh tools/build-expo.sh
```

The optional [mise environment](../mise.expo.toml) pins Rust only for source builds. With the rustup backend available, use `mise -E expo install` and `mise -E expo run expo`. Normal use of the Linux archive only requires Node for MCP.

The script clones into a temporary directory, checks out the pinned commit, builds all five outputs and generates `EXPO-NOTICES.txt`. It installs the outputs into `bin/`, replacing existing copies, then removes the temporary checkout. Running the resulting executables does not invoke Cargo or Python.

The compiler and default VM use the stock Cargo release profile with optimization level 3, fat LTO and one codegen unit. The auxiliary tools use level 1 with LTO off for build cost. The locked build uses these settings. Save the default runtime before compiling the full CLI because Cargo writes both to `target/release/ibex3`.

```sh
cargo +1.99.1 build --locked --release -j4 --bin ibex3c --bin ibex3
cp target/release/ibex3 target/release/ibex3-default
export CARGO_PROFILE_RELEASE_OPT_LEVEL=1 CARGO_PROFILE_RELEASE_LTO=off
export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
cargo +1.99.1 build --locked --release -j4 -p ibex-aot-rt
cargo +1.99.1 build --locked --release -j4 -p ibex-cli --all-features --bin ibex3
cargo +1.99.1 build --locked --release -j4 -p ibex-agent --all-features --bin ibex3-agent
```

The pinned `Cargo.lock` SHA-256 is `ba8486e9d179157b7277e21d28f4e59cbd6c29f28771c90cac3e07ab7668582e`. The selected optimization level and disabled link-time optimization favor shorter builds. Platform, linker, Cargo configuration and embedded paths can affect executable bytes. Record checksums for the binaries actually shipped.

## Check the upstream SDKs

The unmodified Python and TypeScript clients are under `tools/upstream/sdk/`. Their tests resolve the compiler and worker through environment variables. Run the checks with Python 3.11+ and Node 24 from the V project root.

```sh
export IBEX3_AGENT_BIN="$PWD/bin/ibex3-agent"
export IBEX3C_BIN="$PWD/bin/ibex3c"
python3 tools/upstream/tests/agent-sdk-py.py
node tools/upstream/tests/agent-sdk-ts.mjs
```

The TypeScript suite also reads `conformance.mjs`, `test262-core.mjs` and `real-libs.mjs` from its tests directory. Preserve their relative paths when packaging the SDKs. Run the tests on a host that permits child processes and supports the worker's sandbox requirements.

## Regenerate dependency notices offline

Use a clean checkout at the same commit after all four Cargo commands have finished in the same target directory. Keep the original Cargo registry source cache, `target/release/` outputs and generated dependency files in place. Run the following from the V project root, substituting the path of the built Expo checkout.

```sh
python3 tools/expo-notices.py /path/to/ibex
```

The generator verifies the Git revision, reads the Cargo dependency paths recorded by rustc in `.d` files and checks the package names and versions against `Cargo.lock`. It includes the upstream MIT license, crate license declarations and available notice texts. The inventory includes build-time crates and can include stale packages if the build directory was reused. System libraries and the Rust toolchain fall outside this Cargo inventory.

The Oxc 0.158.0 archives omit their repository license. The generator checks the recorded Oxc Git revision before using the [bundled text](../tools/expo-notices.oxc.txt) from [that revision](https://github.com/oxc-project/oxc/blob/74e5e665ab8227c3d43abf3ce0e4383830e80c12/LICENSE). When updating the engine, review both commit pins, Rust version, lockfile and dependency notices before packaging. Include `EXPO-NOTICES.txt` with the executables, library and SDKs.


## Run the extended CLI

The V wrapper and MCP server select `ibex3`. Use `ibex3-full` directly for optional upstream features such as Intl, profiling and Web Core. To see the exact flags and check the installed realms, run

```sh
bin/ibex3 --describe
bin/ibex3-full --describe
bin/ibex3-full --help
```

For native ahead-of-time output, install Clang, C headers and a linker. The compiler looks for the static library alongside its executable.

```sh
bin/ibex3c examples/routes.ts --aot -o bin/routes-native
bin/routes-native
```

This release also tested `--aot=size`. Both variants printed `Take Pines (15 min)`. Only run native executables compiled from trusted sources.
