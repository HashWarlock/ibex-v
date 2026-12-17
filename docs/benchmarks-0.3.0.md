# Ibex V 0.3.0 benchmark results

**Reuse one native V session for repeated calls.** Over local MCP the median quote took 87 µs in an open VM, 3.08 ms when a new VM used cached bytecode and 5.94 ms on a cache miss. The open VM retains state. Use an ordinary run for clean globals.

All measurements use an AMD EPYC 9V74 Linux x86-64 host with a four-CPU quota and a 16 GiB memory limit. We ran optimized V 0.5.3 builds, Node 24.22.3 and [Expo Ibex d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b) on 13 December 2026. [Reproduce the runs](../bench/README.md) · [Baseline](../bench/baseline-0.2.0/) · [Release data](../bench/results-0.3.0/)

## Starting from source

Each cell gives the median wall time in milliseconds for a complete process. Each test used 40 measured launches per mode, except the final batch from the separate 30-round scale test. Lower values are better.

| Work per launch | V 0.2.0 | V 0.3.0 | Expo source | Expo direct IBC | Node.js |
| --- | ---: | ---: | ---: | ---: | ---: |
| Print 42 | 1.35 | 1.43 | 5.36 | 1.77 | 25.63 |
| One checkout | 1.51 | 1.52 | 5.96 | 1.77 | 26.17 |
| 500 checkouts | 6.52 | 3.18 | 5.86 | 1.88 | 26.29 |
| 25,000 arithmetic steps | 37.84 | 6.55 | 6.19 | 2.44 | 26.12 |
| 200 JSON round trips | 4.74 | 4.17 | 6.17 | 2.24 | 26.57 |
| TypeScript route picker | 1.54 | 1.60 | 6.05 | 1.84 | 58.57 |
| 5,000 checkouts | 54.70 | 17.62 | 6.32 | 2.48 | 25.55 |

V compiles in process without the disk cache. Expo source includes the wrapper, compiler and runtime. Direct IBC launches the upstream runtime with an existing binary and excludes compilation. Node includes startup and, for routes, type stripping. The small increases for tiny V launches fall within ordinary run-to-run variation. The unchanged Node and Expo binaries also varied across the two runs. The 0.2.0 and 0.3.0 runs were sequential on the same host.

The arithmetic speedup was **5.78×**. V took 5.7% longer than Expo from source. With compilation excluded, VIB took 6.78 ms and direct IBC took 2.44 ms. On this arithmetic test median peak RSS was 2.02 MiB for V, 6.50 MiB for Expo from source, 4.41 MiB for direct IBC and 50.04 MiB for Node. The process observer reports the largest individual peak in each process tree.

The [batch sweep](../bench/results-0.3.0/scale-summary.csv) puts V ahead of Expo from source at 1,000 quotes (4.93 vs 5.83 ms) and behind by 2,500 (9.41 vs 6.04 ms). Direct IBC was already faster at 200 quotes. No exact crossover is inferred. Repeating an identical calculation gives optimizing engines unusually favorable conditions.

## Repeated calls

Five fresh runs used the same three-item [checkout function](../bench/workloads/policy.js). The pooled median and p95 include request serialization, the local pipe and response parsing. Each result was checked against 5,080 cents. The worker comparisons use line-delimited JSON. The MCP measurements include a separate Node server and its worker.

| Request | Calls | Median, µs | p95, µs |
| --- | ---: | ---: | ---: |
| Persistent V worker | 20,000 | 24.83 | 63.92 |
| Persistent Node worker | 20,000 | 26.21 | 77.22 |
| Persistent V over MCP | 20,000 | 86.96 | 219.70 |
| Fresh V over MCP, hit | 200 | 3,076 | 4,695 |
| Fresh V over MCP, miss | 200 | 5,940 | 8,233 |
| Fresh Expo over MCP, hit | 200 | 3,392 | 5,020 |
| Fresh Expo over MCP, miss | 200 | 7,053 | 10,179 |

V and Node worker medians overlapped across restarts. Their respective ranges were 23.7–31.4 µs and 25.3–31.1 µs. Both measurements include IPC. A new MCP connection took a median of 40.04 ms and opening the initial V session another 10.52 ms across five setups. These setup observations are outside the repeated-call timings. The cached V request took 35.4 times as long as a call in an open session. See [raw session summary](../bench/results-0.3.0/session-summary.csv).

## In the host process

The median V call improved from 11.109 to 3.793 µs, a **2.93×** speedup. The same V call still took about **19×** as long as the Expo host call and **227×** as long as a cached function call in Node with JIT. This gap matters for compute-heavy services. Each sample averages 1,000 calls, with 40 measured batches after ten warmups.

| Warm host API | Median per call | p95 of batch averages |
| --- | ---: | ---: |
| V 0.2.0 session | 11,109.1 ns | 16,494.3 ns |
| V 0.3.0 session | 3,792.7 ns | 4,132.4 ns |
| Expo Rust VM | 196.3 ns | 322.8 ns |
| Node.js without JIT | 163.3 ns | 237.8 ns |
| Node.js with JIT | 16.7 ns | 22.7 ns |

The V host resolves a named function, charges fuel and produces a report. A separate [Rust host](../bench/expo-embedded/README.md) reused one pinned Expo interpreter with default unlimited fuel, resolved the same name and drained microtasks. Node called a cached function. These API differences and the repetitive fixture limit how far the ratios generalize. [V and Node measurements](../bench/results-0.3.0/summary.csv) · [Expo measurements](../bench/results-0.3.0/expo-embedded.json)

## Optional V disk cache

| Program | No cache | Cold write | Warm hit |
| --- | ---: | ---: | ---: |
| 470-byte checkout | 1.44 ms | 1.71 ms | 1.42 ms |
| 68,579-byte sum | 12.10 ms | 15.22 ms | 8.06 ms |

The generated sum contains 4,096 addition statements. Reusing bytecode cut the median launch by about one third. The smaller script showed little change on hits and paid extra to write the first entry. This cache is opt-in. Use a [trusted private directory](bytecode-cache.md).

## What changed

For the arithmetic loop the [original profile](../bench/baseline-0.2.0/arithmetic-profile.txt) recorded 100,003 calls to parse numbers and 175,003 calls to resolve names in scope maps. The [new profile](../bench/results-0.3.0/arithmetic-profile.txt) recorded six and one respectively. Both spent 750,018 fuel units. The profiles use separate instrumented builds and only their call counts are compared. The VM now prepares verified operands and numbers once, indexes small local scopes and groups common arithmetic operations when fuel and deadline settings allow. It preserves the original VIB format, program counter targets, guest fuel and source traces. The session and disk caches retain different data. Only sessions retain mutations.

All measurements cover supported guest programs. Native V passes 26 of 185 pinned upstream cases. The bundled Expo backend passes all 185 CLI cases and 184 single-source MCP cases. See [compatibility and remaining differences](compatibility.md).
