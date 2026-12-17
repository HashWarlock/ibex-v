# Changing a checkout quote

## Release comparison

Versions 0.5.0 and 0.6.0 use [the stock build](../README.md) with Cargo's release profile and 100 measured batches. Follow those steps to measure the full suite. The [separate loader experiment](../loader-study-0.5.0/summary.json) alternates ten blocks per V API. It uses the exact same policy, timers and input tape. Each block runs V, stock Expo and Node sequentially. The two V hosts differ by the call that creates a fresh session. One calls `open_bytecode_session`. The other verifies once in `decode` and again during `open_session`. The original source of the latter is retained as [double-pass.v.txt](double-pass.v.txt). Run these commands from the project directory after building the stock hosts into /tmp/stock.

```sh
cp bench/varying/double-pass.v.txt /tmp/stock/double.v
mise exec -- v -prod -path "$PWD|@vlib|@vmodules" -o /tmp/stock/double /tmp/stock/double.v
mise exec -- v -prod -o /tmp/stock/direct bench/varying/main.v
mise exec -- python3 -B bench/varying/loaders.py /tmp/loader-study --hosts /tmp/stock
```

Read the included raw data again with `python3 -B bench/varying/loaders.py bench/loader-study-0.5.0`. Each summary contains 1,000 observations per engine for the specified loader. The associated Expo and Node readings come from the matching blocks. Times are in ns, normalized per invocation for hot batches. Losses count pairs where V took longer than Expo at the same observation index.


This benchmark measures an in-process call with three numeric inputs that change between quotes. The [guest policy](policy.js) temporarily changes the quantity of one of three basket lines, prices all lines, restores the original quantity and returns a new price in cents. There is one source file for the native V interpreter, direct Expo interpreter and optional Node comparison. The existing fixed-basket benchmarks run separately.

## Optional comparison with the historical level 1 Rust profile

Run from the project root. Use Python 3, V 0.5.3, a C compiler and the matching release compilers in `bin/`. The direct Expo host needs rustup with Rust 1.99.1 and a clean [Expo checkout at d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b). It builds offline with the upstream lockfile and cached Cargo dependencies from the [Expo tool build](../../docs/build-expo.md). The host links `ibex-vm` with its defaults and shared memory, using optimization level 1, 16 codegen units and LTO off.

```sh
sh bench/varying/build-expo.sh /path/to/ibex /tmp/ibex-varying-expo
mise exec -- v -prod -o /tmp/ibex-varying-native bench/varying/main.v
mise exec -- python3 bench/varying/run.py \
  --v-host /tmp/ibex-varying-native --expo-host /tmp/ibex-varying-expo \
  --node > /tmp/varying.json
```

Set `CARGO_TARGET_DIR` to a trusted existing build directory to reuse Cargo artifacts. Otherwise the build uses a temporary target. Omit `--node` to run just V and Expo. Add `--quick` for one warmup and two measured rounds of 100 calls. Supply `--v-compiler` or `--expo-compiler` to override `bin/ibex-v` or `bin/ibex3c`. Use a V compiler and native host built from the same source revision.

## Inputs and correctness

Each basket starts with quantities 2, 3 and 1 at 1,200, 650 and 425 cents. A buyer proposes a quantity from 0 through 9 excluding the existing quantity. Lines of three or more get 10% off, rounding the discounted price to the nearest cent with ties up. Express delivery adds 950 cents. Standard delivery adds 500 cents only when the discounted subtotal is below 5,000 cents.

[The driver](run.py) deterministically shuffles all 54 combinations per block using SHA-256 and seed 11989. It computes each expected price independently with integer arithmetic. Every host reads the same input sequence and prepares the three guest arguments before timing. Nonempty arguments and the guest's writes keep the zero-argument result cache out of this workload.

Each host checks every returned price, the restored basket and the batch checksum outside the timed region. The normal 1,000-call sequence produces 54 distinct prices and a checksum of **6,854,184 cents**. A mismatch stops the run. The JSON includes raw samples, the expected sum, input and artifact hashes, engine order and compiler versions.

## Reading the timings

The driver runs each host once, sequentially. Each host discards ten warmups and records 100 samples per phase. File reads, source compilation, host process startup and final output are outside the timers.

| Metric | Scope |
| --- | --- |
| `coldNs` | One new VM, bytecode loading, initialization and a single quote on the next input. V decodes and opens a session. Expo constructs a VM and calls `run_module` with a prepared IBC buffer. |
| `firstNs` | The first quote inside that cold sample, starting just after initialization. This is part of `coldNs`. |
| `hotNs` | The whole batch of 1,000 changing quotes in one persistent VM, reusing the same input order across batches. Each host records numeric results in a preallocated buffer. |

Cold refers to a fresh VM within a running host. The operating system and host process may already be warm. Node uses a fresh context and V8 script cache for each cold sample and the default JIT. Node may compile lazy functions during invocation.

`summaryNs` reports medians, nearest-rank p95 and median absolute deviations in nanoseconds. For `hotPerCall` the driver first divides each batch duration by the call count, so p95 describes batch averages. `vOverExpoMedian` divides the V median by the Expo median for each metric. Run on an idle machine and repeat to check sensitivity to host load.

V uses `Session.call` and returns a report on every call. Expo uses `Vm::call_global` and drains microtasks. Both request a fuel budget of 1,000,000 per call. `hotFuel` records V's sum of call reports and the difference in Expo's `live_fuel_spent()` counter across each batch. These counters use different charging rules and cannot be compared as instruction counts. V uses a cumulative 2,047 MiB logical allocation budget across a session. Expo uses its default 64 MiB managed heap. Node uses V8's own memory management and has no matching fuel counter.
