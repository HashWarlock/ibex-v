# Ibex V 0.4.0 performance

**Native V had a lower median than Expo’s compiler plus VM on all five source workloads. The JSON result was effectively a tie.** The [native interpreter passed 185/185 pinned cases](compatibility.md). One repeated checkout in an embedded session has a particularly large speedup because the VM can safely reuse its previous result. When every invocation is interpreted, Expo is faster.

## Starting from source

Median wall time in milliseconds for a new process, including compilation and visible output. Every script produced the expected answer. Smaller values are faster.

| Workload | V 0.3.0 | V 0.4.0 | Expo compiler + VM | Expo via wrapper | Node.js |
| --- | ---: | ---: | ---: | ---: | ---: |
| One quote | 1.699 | 1.981 | 4.246 | 6.302 | 26.400 |
| 500 quotes | 3.368 | 2.021 | 4.212 | 6.422 | 26.376 |
| 5,000 quotes | 17.369 | 2.128 | 4.628 | 6.913 | 26.383 |
| 25,000 iterations | 6.926 | 2.617 | 4.601 | 6.958 | 26.226 |
| 200 JSON orders | 4.483 | 4.352 | 4.396 | 6.707 | 26.068 |

- The 5,000-quote batch improved **8.16×**. The VM can reuse a pure numeric call inside the loop while preserving every addition and the original fuel and heap costs. The single-quote launch took 1.17× the previous time.
- The arithmetic loop improved **2.65×** using unboxed numeric operations. It has no guest function calls to memoize.
- Each JSON order parses a record, maps item costs, reduces a total, then serializes a new record. V took 4.352 ms and direct Expo from source took 4.396 ms. Differences smaller than the observed dispersion are inconclusive.

The bare Expo source column adds the measured runtimes of `ibex3c` and `ibex3` with newly compiled IBC. The wrapper column also includes starting `ibex-v --engine expo`. V compiles in the same process. Node uses its default JIT. All launch times include startup and exit.

## Starting from bytecode

Median milliseconds per new process using each implementation's own precompiled program. V led for 5,000 quotes. Direct Expo had a lower median in the other four tests. The JSON ratio was 2.06× Expo's time. The linked option includes V process startup and loads Expo bytecode without a separate runtime process.

| Workload | Native VIB | Direct Expo IBC | Linked Expo IBC |
| --- | ---: | ---: | ---: |
| One quote | 1.898 | 1.797 | 2.506 |
| 500 quotes | 2.015 | 1.848 | 2.316 |
| 5,000 quotes | 1.961 | 2.405 | 2.829 |
| 25,000 iterations | 2.481 | 2.428 | 3.104 |
| 200 JSON orders | 4.375 | 2.121 | 2.765 |

## Repeated in-process checkout

Nanoseconds per call, calculated over 40 batches of 1,000 calls after 10 warmup batches in each host. Each batch returned the same checksum of 5,080,000 cents. The p95 column is the 95th percentile of batch averages.

| Host | Median ns | p95 ns |
| --- | ---: | ---: |
| V with guarded reuse | 12.8 | 73.4 |
| V with reuse disabled | 2,563.3 | 3,137.5 |
| Direct Expo in Rust | 194.7 | 265.9 |
| Expo linked into V | 299.2 | 634.2 |
| Node.js in a warm V8 context | 16.7 | 30.2 |

The basket is unchanged for the entire experiment. The default V run reuses the previous numeric result after observing a qualifying call. The second V row sets `disable_memo` and executes the guest function each time. Direct Expo interprets the function inside its Rust host. Node executes a warmed function in a V8 context. V returns a report, and the linked binding uses a numeric return. These host APIs and optimization strategies differ. For changing inputs the reuse result is a poor estimate.

## Persistent worker requests

Median and p95 microseconds per serialized request, including IPC, JSON handling and host response. The default MCP wall-clock deadline disables V result reuse and instruction grouping. Replaying cached bytecode in a fresh process still incurs startup.

| Worker | Median µs | p95 µs |
| --- | ---: | ---: |
| Persistent V CLI | 21.6 | 56.5 |
| Persistent Node CLI | 25.6 | 75.1 |
| Persistent V via MCP | 107.3 | 211.5 |
| Persistent linked VM via MCP | 96.0 | 205.0 |
| Fresh V worker using cached VIB | 3,984.2 | 5,275.3 |
| Fresh Expo worker using cached IBC | 3,848.9 | 4,696.9 |

## Peak memory

Median peak RSS in MiB. For Expo's two sequential processes this is the larger peak. The CLI release starts Boehm GC with a 512 KiB heap. The guest heap limit measures separate logical allocations.

| Workload | V source | Expo compiler + VM | Direct IBC | Node.js |
| --- | ---: | ---: | ---: | ---: |
| One quote | 4.02 | 6.50 | 4.49 | 42.29 |
| 500 quotes | 4.02 | 6.51 | 4.50 | 44.57 |
| 5,000 quotes | 3.99 | 6.50 | 4.50 | 50.07 |
| 25,000 iterations | 3.87 | 6.52 | 4.42 | 49.95 |
| 200 JSON orders | 5.64 | 6.46 | 4.54 | 44.72 |

## Reproduction

Measured on 2026-12-13 UTC on Linux x86-64, AMD EPYC 9V74, four-CPU quota, 16 GiB memory limit, V 0.5.3, GCC 14.2, Node 24.22.3 and Expo Ibex d6968a4. The 0.3.0 baseline came from the previous release archive. The CLI test used 40 shuffled rounds after five warmups, with fuel 1,000,000, heap 32 MiB, seed 1 and clock zero. All 2,400 timed process and embedded samples passed output checks. Shared-host scheduling contributes noise.

[Instructions](../bench/README.md) · [Raw samples](../bench/results-0.4.0/samples.csv) · [Medians, dispersion and p95](../bench/results-0.4.0/summary.csv) · [Worker data](../bench/results-0.4.0/sessions.json) · [Binary hashes and environment](../bench/results-0.4.0/environment.json)
