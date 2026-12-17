# Expo Ibex embedded benchmark

For 0.5.0 use [the stock build](../README.md) with Cargo's release profile and 100 measured batches. The instructions below reproduce the earlier reduced-optimization Rust baseline.


From the Ibex V project root, use a clean checkout of [expo/ibex at d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b), Rust 1.99.1 via rustup, a C toolchain and the matching `bin/ibex3c`. The build uses the upstream lockfile in offline mode. The Cargo dependencies must already be cached, for example from a [build of the Expo tools](../../docs/build-expo.md).

```sh
sh bench/expo-embedded/build.sh /path/to/ibex /tmp/expo-embedded
/tmp/expo-embedded bench/workloads/policy.js 1000 40 10
```

The host runs `ibex3c` once to produce IBC v2 bytecode, initializes one interpreter and reuses it for ten warmup batches and 40 measured batches of 1,000 calls. Each batch must sum to 5,080,000 cents. Divide each JSON `elapsedNs` value by 1,000 for an average in nanoseconds per call. Compilation, VM startup, checksum verification and output are outside the timer. No AOT code is used.

The VM is `ibex-vm` 0.1.0 built with its defaults (`laser-vm-simd`) and the `shared-memory` feature linked into the bundled default `ibex3`. The host installs no shared-memory globals. It uses the VM defaults of 64 MiB heap and unlimited fuel. The release build uses optimization level 1, 16 codegen units and no LTO.

This measures the host API on a single deterministic fixture. Expo's `call_global` does a name lookup and drains microtasks. V returns a session report, and Node calls a cached function. All three check numeric results and add them to the sum inside the timer. Their heap policies and host costs differ.
