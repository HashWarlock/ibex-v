# Ibex V 0.5.0 performance against stock Expo Ibex

Native V passed **185/185** pinned CLI fixtures and **184/184** single-source fixtures over MCP. The performance audit met **58/58** pooled targets. **The every-run requirement failed.** Native V took no longer in 1463/1500 source pairs and 1207/1500 precompiled pairs. OS scheduling, cold pages, clock frequency, garbage collection and IPC can all affect individual samples. These runs cannot establish a speed guarantee for arbitrary guest programs.

[Downloadable data in this release](../bench/results-0.5.0/) · [Reproduction guide](../bench/README.md) · [Compatibility and limits](compatibility.md) · [Target audit](../bench/results-0.5.0/targets.json)

## Consistency across runs

The 58 targets cover four measurements for each of five workloads in two launch modes, two latency measurements for each of two embedded modes, three changing-input scenarios and four MCP operations. The launch measurements are median and p95 wall time, median CPU time and median peak resident memory. All other latency comparisons use median and p95. A tie meets the target. The earlier [trial build](../bench/trial-0.5.0/targets.json) met 56 of 58 pooled targets. After that trial we removed duplicate VIB verification, specialized numeric field reads and added a bounded replay allowance for isolated MCP sessions. Each run uses a different randomized launch order. The pooled row recomputes statistics from raw observations.

| Run | Primary targets met | Including ranges and spread | Source wall pairs | Bytecode wall pairs |
| --- | ---: | ---: | ---: | ---: |
| run-8053 | 55/58 | 92/97 | 484/500 | 397/500 |
| run-8054 | 55/58 | 91/97 | 489/500 | 404/500 |
| run-8055 | 57/58 | 93/97 | 490/500 | 406/500 |
| Pooled | 58/58 | 93/97 | 1463/1500 | 1207/1500 |

## How frequently V matched or beat Expo

The wall-time pairs include ties. Each observation represents one launch, one fresh VM, one batch or one MCP request. The [consistency file](../bench/results-0.5.0/consistency.csv) also lists the largest V minus Expo difference in each comparison and its sample index.

| Mode | Targets met | Wall pairs | V slower | V equal or faster |
| --- | ---: | ---: | ---: | ---: |
| From source | 20/20 | 1,500 | 37 | 97.5% |
| From bytecode | 20/20 | 1,500 | 293 | 80.5% |
| Fixed inputs | 4/4 | 600 | 7 | 98.8% |
| Changing inputs | 6/6 | 900 | 121 | 86.6% |
| MCP requests | 8/8 | 30,900 | 2,304 | 92.5% |

### Which measurements were slower?

| Run | Precompiled launch p95 | Changing inputs |
| --- | --- | --- |
| 8053 | One quote and 500 quotes | First call p95 |
| 8054 | 500 quotes and JSON | First call median |
| 8055 | JSON | None |

Pooled over all three runs, V met every primary target. The broader audit recorded four misses among 97 measurements.

| Pooled measurement | Native V | Expo |
| --- | ---: | ---: |
| Slowest precompiled single quote | 37.554 ms | 6.858 ms |
| Slowest precompiled JSON batch | 19.014 ms | 14.478 ms |
| Median absolute deviation, fixed inputs with result reuse disabled | 3.716 ns | 2.984 ns |
| Median absolute deviation, first changing quote | 445.5 ns | 426.0 ns |

The longest precompiled V quote occurred in round 81 of run 8054. It used 37.494 ms of CPU time over 37.554 ms of elapsed time. A delay waiting to be scheduled cannot explain that observation on its own. The process counters do not establish a root cause.

The extended count includes minima, maxima and median absolute deviations where recorded. The stricter `bench/targets.py --strict` also checks individual observations and exits with status 1 on any loss. Each CLI pair shares the same workload and round. Embedded and changing-input hosts run in blocks, so matching by index is descriptive. The counts below show individual pairs at or below Expo, except for the p95 column which compares distributions.

| Comparison | Wall pairs | p95 wall | CPU time | Peak RSS |
| --- | ---: | ---: | ---: | ---: |
| Source | 1463/1500 | 5/5 workloads | 1462/1500 | 1500/1500 |
| Precompiled | 1207/1500 | 5/5 workloads | 1208/1500 | 1500/1500 |

## End-to-end launch time

Median milliseconds, including compilation. The Expo pipeline measures the bare compiler and bare VM as separate processes. Node uses its default JIT. Each value covers 300 launches. Source speedup is Expo time divided by V time.

| Workload | V 0.4 | V 0.5 | Expo pipeline | Node.js | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| One quote | 2.135 | 1.603 | 3.488 | 28.019 | 2.18× |
| 500 quotes | 2.148 | 1.609 | 3.555 | 28.825 | 2.21× |
| 5,000 quotes | 2.192 | 1.652 | 4.151 | 29.321 | 2.51× |
| 25,000 iterations | 2.825 | 1.669 | 3.997 | 29.233 | 2.39× |
| 200 JSON orders | 4.611 | 1.625 | 3.799 | 28.836 | 2.34× |

### Precompiled VIB and IBC

These columns exclude compilation. Both engines start a new process for each observation. The linked binding is measured separately in the raw results.

| Workload | V median ms | Expo median ms | V p95 ms | Expo p95 ms | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| One quote | 1.466 | 1.674 | 2.560 | 2.740 | 1.14× |
| 500 quotes | 1.538 | 1.710 | 3.077 | 3.199 | 1.11× |
| 5,000 quotes | 1.535 | 2.268 | 2.808 | 3.796 | 1.48× |
| 25,000 iterations | 1.650 | 2.310 | 2.524 | 3.759 | 1.40× |
| 200 JSON orders | 1.567 | 1.915 | 3.208 | 3.847 | 1.22× |

### Process resources

Median CPU milliseconds and peak resident MiB. Source pipeline CPU adds the compiler and runtime costs and its peak RSS takes the larger of their respective high-water marks. These measure the OS processes. Guest heap limits and fuel consumption have different meanings in the two engines.

| Workload | V source CPU | Expo source CPU | V VIB CPU | Expo IBC CPU | V VIB MiB | Expo IBC MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| One quote | 1.522 | 3.295 | 1.400 | 1.584 | 2.205 | 3.887 |
| 500 quotes | 1.530 | 3.381 | 1.458 | 1.603 | 2.309 | 3.887 |
| 5,000 quotes | 1.580 | 3.965 | 1.449 | 2.182 | 2.309 | 3.930 |
| 25,000 iterations | 1.577 | 3.797 | 1.542 | 2.195 | 2.203 | 3.910 |
| 200 JSON orders | 1.534 | 3.642 | 1.494 | 1.849 | 2.551 | 4.117 |

## Fixed and changing prices

For an unchanged basket, each sample is the average of 1,000 calls to the same VM, in nanoseconds per call. A reusable V result still consumes the original guest fuel and allocation budget. The second row disables result reuse and evaluates a guarded register program on every call. Both paths return 5,080 cents. The upstream host uses `Vm::call_global`, the V host returns a full report and Node calls a function in a warmed V8 context.

| Fixed inputs | Median ns | p95 ns |
| --- | ---: | ---: |
| V with guarded result reuse | 14.5 | 50.0 |
| V recomputing each quote | 70.3 | 131.0 |
| Expo in a Rust host | 175.4 | 410.6 |
| Linked Expo in a V host | 243.7 | 486.7 |
| Node.js in a V8 context | 18.8 | 40.9 |

The changing-input policy updates a basket line, applies discounts and shipping and restores the previous quantity. Each batch checks all 1,000 answers against an integer oracle, checks the restored basket and sums to 6,854,184 cents across 54 distinct prices. Cold time includes decoding, initialization and the first quote in a running process. First-call time is a subset of cold time. Warm time is per call across 300 batches. The p95 of batch averages does not describe the slowest 5% of individual calls.

| Changing inputs | V median | Expo median | Node median | V p95 | Expo p95 | Node p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Fresh VM and first quote (µs) | 43.77 | 222.61 | 1007.35 | 186.61 | 391.72 | 1726.65 |
| First quote alone (µs) | 3.33 | 3.70 | 5.37 | 5.54 | 5.70 | 10.30 |
| Warm changing quotes (ns) | 122.63 | 253.66 | 283.95 | 242.14 | 394.64 | 562.88 |

## Effect of verifying the session once

The [previous three runs](../bench/two-pass-0.5.0/targets.json) used the same 0.5.0 CLI and passed 56 of 58 pooled targets. In those runs, V's fresh VM and first-call p95 exceeded Expo's. The new `open_bytecode_session` combines verification and preparation, so V can skip the additional verification in `decode` without skipping any bytecode checks.

A separate [alternating study](../bench/loader-study-0.5.0/summary.json) ran ten 100-round blocks for each loader. The table includes the Expo observations paired with the one-pass host. Both loaders beat their respective Expo medians and p95s in this experiment. The one-pass loader reduced median time to a first result by 8.9%. Its fresh VM p95 was 1.5% higher than the two-pass loader. First-call timing begins after initialization, so the direct effect of removing one verification is limited to cold time. Variation also affected these samples.

| Changing inputs | Two-pass V | One-pass V | Expo | Two-pass p95 | One-pass p95 | Expo p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Fresh VM and first quote (µs) | 48.96 | 44.60 | 221.53 | 200.22 | 203.26 | 356.66 |
| First quote alone (µs) | 3.00 | 3.03 | 3.79 | 4.72 | 5.40 | 5.66 |
| Warm changing quotes (ns) | 114.12 | 116.34 | 249.64 | 188.36 | 185.46 | 362.12 |

## Persistent workers and replay

Microseconds per request over stdio. Timers include JSON encoding, IPC and response parsing. The session comparisons use the linked Expo binding because the upstream CLI has no equivalent persistent MCP endpoint in this project. Cache and replay requests compare the V and Expo engines of the same server. A matching V worker keeps the artifact and starts a fresh VM for every ordinary replay. Open sessions keep their guest state.

| Request | Count | Median µs | p95 µs |
| --- | ---: | ---: | ---: |
| V CLI session | 30,000 | 21.46 | 56.48 |
| Node CLI session | 30,000 | 24.81 | 81.34 |
| V MCP session | 30,000 | 51.50 | 122.00 |
| Linked Expo MCP session | 30,000 | 94.16 | 226.78 |
| V source, cache miss | 300 | 3,704.76 | 5,053.92 |
| Expo source, cache miss | 300 | 6,912.69 | 9,682.55 |
| V source, cache hit | 300 | 387.60 | 736.45 |
| Expo source, cache hit | 300 | 3,474.95 | 4,631.90 |
| V digest replay | 300 | 343.64 | 639.89 |
| Expo digest replay | 300 | 3,500.10 | 4,749.55 |

## Reproduction and scope

On 14 December 2026 UTC, Linux x86-64 on AMD EPYC 9V74 with a four-CPU quota and a 16 GiB limit. V 0.5.3, GCC 14.2, Node 24.22.3, Rust 1.99.1 and Expo Ibex [d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b). Direct Expo and the two Rust hosts use upstream release optimization level 3, fat LTO, one codegen unit and the same VM library. The optional V binding uses its own level 1 build. Native CLI uses GCC profile-guided compilation on separate language examples. Embedded V hosts use `-prod`.

Three 100-round runs produced 18,000 checked CLI and fixed-input embedded observations plus 121,800 worker requests. The CLI discards five warmups per run. The embedded hosts discard ten batches. Guest CLI flags set fuel to 1,000,000, heap to 32 MiB, seed to 1 and time to zero. The 0.4.0 executable came from the previous archive. No outliers were removed. The same script can have different fuel and heap usage under different engines.

Detailed comparisons for [8053](../bench/results-0.5.0/run-8053/comparison.md), [8054](../bench/results-0.5.0/run-8054/comparison.md) and [8055](../bench/results-0.5.0/run-8055/comparison.md) include all wrappers and individual workload pairs. The [full CSV](../bench/results-0.5.0/targets.csv) lists every target and delta in its original unit. The [previous report](benchmarks-0.4.0.md) used the earlier bundled level 1 Expo build. Compare the side-by-side measurements in this release when assessing speedups.
