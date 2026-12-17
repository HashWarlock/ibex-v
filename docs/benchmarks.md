# Ibex V 0.6.0 performance against stock Expo Ibex

Native V passed **185/185** pinned CLI fixtures and **184/184** single-source fixtures over MCP. Under default scheduling, V met **58/58** primary targets and **93/97** when including ranges and spread. V met all 58 primary targets in each individual default-scheduler run. The single-CPU control scored **58/58** and **93/97** respectively. **The every-run requirement failed.** V matched or beat Expo in 1479/1500 source pairs and 1357/1500 precompiled pairs. OS scheduling, cold pages, clock frequency, garbage collection and IPC can all affect individual samples. These runs cannot establish a speed guarantee for arbitrary guest programs.

[Downloadable data in this release](../bench/results-0.6.0/) · [Reproduction guide](../bench/README.md) · [Compatibility and limits](compatibility.md) · [Target audit](../bench/results-0.6.0/targets.json)

## Consistency across runs

The 58 targets cover four measurements for each of five workloads in two launch modes, two latency measurements for each of two embedded modes, three changing-input scenarios and four MCP operations. The launch measurements are median and p95 wall time, median CPU time and median peak resident memory. All other latency comparisons use median and p95. A tie meets the target. The 97-measurement audit includes maxima, minima and median absolute deviations (MAD) where recorded. Ordinary Linux scheduling is the primary comparison. A separate three-run control restricts all engines to the same CPU. The results remain separate. Each run uses a different randomized launch order. The pooled row recomputes statistics from raw observations.

| Run | Primary targets met | Including ranges and spread | Source wall pairs | Bytecode wall pairs |
| --- | ---: | ---: | ---: | ---: |
| run-8053 | 58/58 | 91/97 | 494/500 | 451/500 |
| run-8054 | 58/58 | 91/97 | 491/500 | 447/500 |
| run-8055 | 58/58 | 93/97 | 494/500 | 459/500 |
| Pooled | 58/58 | 93/97 | 1479/1500 | 1357/1500 |

## How frequently V matched or beat Expo

The wall-time pairs include ties. Each observation represents one launch, one fresh VM, one batch or one MCP request. The [consistency file](../bench/results-0.6.0/consistency.csv) also lists the largest V minus Expo difference in each comparison and its sample index.

| Mode | Targets met | Wall pairs | V slower | V equal or faster |
| --- | ---: | ---: | ---: | ---: |
| From source | 20/20 | 1,500 | 21 | 98.6% |
| From bytecode | 20/20 | 1,500 | 143 | 90.5% |
| Fixed inputs | 4/4 | 600 | 9 | 98.5% |
| Changing inputs | 6/6 | 900 | 40 | 95.6% |
| MCP requests | 8/8 | 30,900 | 2,698 | 91.3% |

### Primary measurements that favored Expo

| Run seed | Higher V costs |
| --- | ---: |
| 8053 | None |
| 8054 | None |
| 8055 | None |
| Pooled | None |

### All pooled measurements that favored Expo

| Operation | Measure | V | Expo |
| --- | ---: | ---: | ---: |
| Source, one quote | Maximum (ms) | 15.410 | 9.364 |
| Bytecode, one quote | MAD (ms) | 0.131 | 0.126 |
| Bytecode, JSON orders | Maximum (ms) | 14.871 | 8.041 |
| fixed inputs, no reuse | Maximum (ns) | 879.691 | 589.642 |

The slowest native source quote in run 8055, round 7, used 14.320 ms of CPU in 15.410 ms elapsed. The slowest precompiled JSON run in the same set, round 50, used 11.322 ms of CPU over 14.871 ms. Time spent waiting to run cannot explain either difference by itself. The maximum for fixed inputs with result reuse disabled occurred in batch 15 of run 8054. It averaged 879.691 ns per call across 1,000 calls. These observations remain in the scores.

The stricter `bench/targets.py --strict` also checks individual observations and exits with status 1 on any loss. Each CLI pair shares the same workload and round. Embedded and changing-input hosts run in blocks, so matching by index is descriptive. The counts below show individual pairs at or below Expo, except for the p95 column which compares distributions.

| Comparison | Wall pairs | p95 wall | CPU time | Peak RSS |
| --- | ---: | ---: | ---: | ---: |
| Source | 1479/1500 | 5/5 workloads | 1480/1500 | 1500/1500 |
| Precompiled | 1357/1500 | 5/5 workloads | 1363/1500 | 1500/1500 |

## End-to-end launch time

Median milliseconds, including compilation. The Expo pipeline measures the bare compiler and bare VM as separate processes. Node uses its default JIT. Each value covers 300 launches. Source speedup is Expo time divided by V time.

| Workload | V 0.5 | V 0.6 | Expo pipeline | Node.js | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| One quote | 1.461 | 1.373 | 3.367 | 27.087 | 2.45× |
| 500 quotes | 1.487 | 1.417 | 3.388 | 26.622 | 2.39× |
| 5,000 quotes | 1.522 | 1.442 | 3.951 | 27.517 | 2.74× |
| 25,000 iterations | 1.536 | 1.452 | 3.820 | 27.019 | 2.63× |
| 200 JSON orders | 1.460 | 1.421 | 3.616 | 27.034 | 2.54× |

### Precompiled VIB and IBC

These columns exclude compilation. Both engines start a new process for each observation. The linked binding is measured separately in the raw results.

| Workload | V median ms | Expo median ms | V p95 ms | Expo p95 ms | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| One quote | 1.301 | 1.566 | 2.095 | 2.727 | 1.20× |
| 500 quotes | 1.316 | 1.606 | 2.344 | 2.395 | 1.22× |
| 5,000 quotes | 1.356 | 2.163 | 2.084 | 3.401 | 1.60× |
| 25,000 iterations | 1.385 | 2.229 | 2.218 | 3.531 | 1.61× |
| 200 JSON orders | 1.371 | 1.858 | 2.203 | 2.958 | 1.35× |

### Process resources

Median CPU milliseconds and peak resident MiB. Source pipeline CPU adds the compiler and runtime costs and its peak RSS takes the larger of their respective high-water marks. These measure the OS processes. Guest heap limits and fuel consumption have different meanings in the two engines.

| Workload | V source CPU | Expo source CPU | V VIB CPU | Expo IBC CPU | V VIB MiB | Expo IBC MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| One quote | 1.303 | 3.201 | 1.228 | 1.494 | 2.176 | 3.688 |
| 500 quotes | 1.349 | 3.236 | 1.238 | 1.532 | 2.352 | 3.688 |
| 5,000 quotes | 1.367 | 3.808 | 1.277 | 2.087 | 2.352 | 3.703 |
| 25,000 iterations | 1.377 | 3.679 | 1.316 | 2.143 | 2.109 | 3.570 |
| 200 JSON orders | 1.343 | 3.477 | 1.300 | 1.776 | 2.570 | 3.969 |

## Fixed and changing prices

For an unchanged basket, each sample is the average of 1,000 calls to the same VM, in nanoseconds per call. A reusable V result still consumes the original guest fuel and allocation budget. The second row disables result reuse and evaluates a guarded register program on every call. Both paths return 5,080 cents. The upstream host uses `Vm::call_global`, the V host returns a full report and Node calls a function in a warmed V8 context.

| Fixed inputs | Median ns | p95 ns |
| --- | ---: | ---: |
| V with guarded result reuse | 14.5 | 14.8 |
| V recomputing each quote | 34.2 | 108.2 |
| Expo in a Rust host | 179.6 | 300.9 |
| Linked Expo in a V host | 233.4 | 383.5 |
| Node.js in a V8 context | 11.9 | 26.5 |

The changing-input policy updates a basket line, applies discounts and shipping and restores the previous quantity. Each batch checks all 1,000 answers against an integer oracle, checks the restored basket and sums to 6,854,184 cents across 54 distinct prices. Cold time includes decoding, initialization and the first quote in a running process. First-call time is a subset of cold time. Warm time is per call across 300 batches. The p95 of batch averages does not describe the slowest 5% of individual calls.

| Changing inputs | V median | Expo median | Node median | V p95 | Expo p95 | Node p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Fresh VM and first quote (µs) | 35.73 | 232.34 | 484.39 | 185.72 | 610.11 | 1280.24 |
| First quote alone (µs) | 2.42 | 3.88 | 4.97 | 3.91 | 8.00 | 7.27 |
| Warm changing quotes (ns) | 109.36 | 252.51 | 259.26 | 236.13 | 460.34 | 433.71 |

## What changed in 0.6.0

Four pooled diagnostics favored Expo on the previous release. The historical 0.5 column comes from [that release](benchmarks-0.5.0.md). Maxima and dispersion depend heavily on the environment. The fresh source and bytecode comparisons in this release include the prior V executable in the same randomized rounds.

| Operation | Measure | Historical V 0.5 | V 0.6 | Expo | Met |
| --- | ---: | ---: | ---: | ---: | ---: |
| Bytecode, one quote | Maximum (ms) | 37.554 | 6.814 | 19.722 | Yes |
| Bytecode, JSON orders | Maximum (ms) | 19.014 | 14.871 | 8.041 | No |
| fixed inputs, no reuse | MAD (ns) | 3.716 | 0.405 | 5.663 | Yes |
| first call | MAD (µs) | 0.446 | 0.110 | 0.625 | Yes |

- The optimized Linux CLI skips the initial garbage collection on an empty heap. The normal thread-aware collector remains active. The [stress test](results/collector.txt) checks 2,000 stateful calls, a reset and multiple actual collections.
- V defers construction of more prototypes until first use and preallocates verifier worklists. A session can reuse storage for nonescaping local variables. Nested calls get independent storage.
- A numeric trace uses 128 registers checked before admission. Exceeding the bank falls back to normal execution. Numeric array-length comparisons and rounding run through guarded operations. [The design decision](decisions/ADR-0005-native-optimization.md) describes the conditions.

## Single-CPU control

The control repeats the exact workload with all child processes, including the Node and Expo baselines, restricted to the same logical CPU. System activity can still interrupt them. This is a separate test of sensitivity to scheduling. The [combined CSV](../bench/scorecard-0.6.0.csv) records every aggregate metric in both conditions. The individual losses remain visible in the [control audit](../bench/pinned-0.6.0/targets.json).

| Run seed | Primary met | Including spread | Source pairs | Bytecode pairs |
| --- | ---: | ---: | ---: | ---: |
| 8053 | 58/58 | 94/97 | 493/500 | 442/500 |
| 8054 | 57/58 | 93/97 | 493/500 | 458/500 |
| 8055 | 58/58 | 94/97 | 494/500 | 459/500 |
| Pooled | 58/58 | 93/97 | 1480/1500 | 1359/1500 |

| Run seed | Higher V costs on primary targets |
| --- | ---: |
| 8053 | None |
| 8054 | Bytecode, 500 quotes p95 |
| 8055 | None |
| Pooled | None |

### Pooled measurements that favored Expo on the single CPU

| Operation | Measure | V | Expo |
| --- | ---: | ---: | ---: |
| Source, one quote | Maximum (ms) | 9.803 | 6.913 |
| Bytecode, one quote | Maximum (ms) | 23.782 | 4.508 |
| Bytecode, 500 quotes | Maximum (ms) | 18.709 | 7.185 |
| Bytecode, arithmetic | Maximum (ms) | 9.713 | 5.573 |

## Persistent workers and replay

Microseconds per request over stdio. Timers include JSON encoding, IPC and response parsing. The session comparisons use the linked Expo binding because the upstream CLI has no equivalent persistent MCP endpoint in this project. Cache and replay requests compare the V and Expo engines of the same server. A matching V worker keeps the artifact and starts a fresh VM for every ordinary replay. Open sessions keep their guest state.

| Request | Count | Median µs | p95 µs |
| --- | ---: | ---: | ---: |
| V CLI session | 30,000 | 19.62 | 52.89 |
| Node CLI session | 30,000 | 24.33 | 77.38 |
| V MCP session | 30,000 | 37.62 | 110.72 |
| Linked Expo MCP session | 30,000 | 76.79 | 174.38 |
| V source, cache miss | 300 | 3,461.82 | 6,090.42 |
| Expo source, cache miss | 300 | 6,820.37 | 9,793.17 |
| V source, cache hit | 300 | 347.34 | 706.39 |
| Expo source, cache hit | 300 | 3,417.21 | 4,950.80 |
| V digest replay | 300 | 274.41 | 545.66 |
| Expo digest replay | 300 | 3,379.96 | 5,189.63 |

## Reproduction and scope

On 14 December 2026 UTC, Linux x86-64 on AMD EPYC 9V74 with a four-CPU quota and a 16 GiB limit. V 0.5.3, GCC 14.2, Node 24.22.3, Rust 1.99.1 and Expo Ibex [d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b). Direct Expo and the two Rust hosts use upstream release optimization level 3, fat LTO, one codegen unit and the same VM library. The optional V binding uses its own level 1 build. Native CLI uses GCC profile-guided compilation on separate language examples. Embedded V hosts use `-prod`.

For each scheduling condition, three 100-round runs produced 18,000 checked CLI and fixed-input embedded observations plus 121,800 worker requests. The CLI discards five warmups per run. The embedded hosts discard ten batches. Guest CLI flags set fuel to 1,000,000, heap to 32 MiB, seed to 1 and time to zero. The 0.5.0 executable came from the previous archive. No outliers were removed. The same script can have different fuel and heap usage under different engines.

Detailed comparisons for [8053](../bench/results-0.6.0/run-8053/comparison.md), [8054](../bench/results-0.6.0/run-8054/comparison.md) and [8055](../bench/results-0.6.0/run-8055/comparison.md) include all wrappers and individual workload pairs. The [full CSV](../bench/results-0.6.0/targets.csv) lists every target and delta in its original unit. The [previous report](benchmarks-0.5.0.md) used the same pinned stock Expo release profile. Compare the side-by-side measurements in this release when assessing speedups.
