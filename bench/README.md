# Ibex V 0.6.0 benchmarks

[Report](../docs/benchmarks.md) · [All timings](results-0.6.0/samples.csv) · [Pooled CLI and embedded statistics](results-0.6.0/summary.csv) · [CSV comparison](results-0.6.0/targets.csv) · [Complete target audit](results-0.6.0/targets.json)

## Reproduce the release comparison

Use Linux x86-64, mise, GCC, GNU ld 2.38+, Python 3.11+ and rustup with Rust 1.99.1. Use a clean checkout at [expo/ibex d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b). The [upstream build](../docs/build-expo.md) populates the Cargo cache for the offline benchmark build. Extract the previous 0.5.0 CLI separately. The optimized build also uses Python 3 for the [collector test](../tools/test-cli-gc.py). Run from the product directory on an idle host and use a new output directory.

```sh
mise run release-optimized
sh bench/build-stock.sh /path/to/ibex /tmp/stock
install -m 755 /tmp/stock/ibex3 /tmp/stock/ibex3c bin/
mise exec -- sh bench/repeat.sh /path/to/0.5.0/bin/ibex-v /tmp/stock benchmark-results
python3 -B bench/aggregate.py benchmark-results
python3 -B bench/targets.py benchmark-results/run-* --strict > strict.json
```

The normal run uses the default Linux CPU set. A second control uses the same permitted CPU for the entire process tree, including every baseline, Node, the benchmark drivers and MCP. In this release the normal CPU set was 0–4, and the control used CPU 1. Choose a permitted core on your machine. Run the control separately after the first set completes. Reusing the same three prebuilt benchmark hosts for both experiments avoids introducing build differences. The supplied repeat script rebuilds the hosts with the same commands. The comparison checks host hashes, guest source hashes, expected outputs, flags and seeds. Temporary source paths are recorded in bytecode, so bytecode hashes can differ between runs.

```sh
taskset -c 1 mise exec -- sh bench/repeat.sh /path/to/0.5.0/bin/ibex-v /tmp/stock control-results
python3 -B bench/aggregate.py control-results
python3 -B bench/scorecard.py benchmark-results control-results > comparison.csv
```

To verify the measurements already included in the archive, use the following commands.

```sh
python3 -B bench/scorecard.py bench/results-0.6.0 bench/pinned-0.6.0 > comparison.csv
python3 -B bench/targets.py bench/results-0.6.0/run-* --strict > strict.json
```

The last check deliberately exits with status 1 on any loss, even if all pooled medians favor V. A normal audit writes the same JSON without enforcing the exit status. The audit includes minima, maxima and median absolute deviation as distribution diagnostics. Independent hosts run in blocks. Comparing samples by index is a consistency test, without implying simultaneous measurements. Run `python3 -B -m unittest bench.test_compare bench.test_targets` to test the report reader.

The stock build uses Cargo's release settings for the bare compiler and VM. It links the two direct Rust hosts to the same optimized VM library. The linked V binding remains an optional compatibility path built with the settings in [its build script](../linked/build.sh). Its timings are listed separately. The CLI uses GCC profile data from the inventory example and language exercises. All in-process V hosts use `v -prod`.

Each run has five CLI warmups and 100 measured rounds. Seeds 8053, 8054 and 8055 change the order. All three use guest seed 1. The source comparison adds the bare compiler and VM wall and CPU times, and takes the larger peak RSS. The precompiled comparison starts from existing VIB and IBC. The launcher measures process creation through exit. Embedded results use ten warmup and 100 measured batches of 1,000 calls. Repeated VM calls, cache misses, cache hits and digest replay use separate timers over local stdio. For [changing inputs](varying/README.md), every invocation is checked against an independent integer oracle and the basket is checked after each batch. Only the compiled bytes are shared between fresh VMs.

Every run folder contains the measured environment, raw samples, session and varying-input records, and the detailed Markdown and JSON comparison. The pooled report recomputes statistics from individual samples. It checks executable identities and checksums before combining runs.

[0.5.0 report](../docs/benchmarks-0.5.0.md) · [0.5.0 measurements](results-0.5.0/) · [0.4.0 report](../docs/benchmarks-0.4.0.md) · [0.4.0 measurements](results-0.4.0/)

## Historical 0.3.0 measurements

Choose the measurement that matches how you use Ibex. The [main results](results-0.3.0/summary.csv) cover compilation, command launches, local MCP requests and repeated calls inside a running host. The [batch sweep](results-0.3.0/scale-summary.csv) shows how much startup matters as more work shares a process.

Read the [0.3.0 report](../docs/benchmarks-0.3.0.md) for comparisons. We reran the released 0.2.0 archive using the unmodified main and scale harnesses on the same host. The [fresh baseline](baseline-0.2.0/) is separate from the [earlier measurements](results/).

### Reproduce the older runs

Work from the `ibex-v/` directory on Linux. Use Python 3, a C toolchain with `cc`, Clang for ahead-of-time compilation (AOT), and an executable temporary directory. Review [mise.toml](../mise.toml) before trusting it. It pins V 0.5.3 and Node 24.22.3.

```sh
mise trust
mise install
```

The Linux x64 bundle includes the binaries. For a source checkout, run `mise run release` for optimized Ibex V and follow the [Expo build instructions](../docs/build-expo.md) for `bin/ibex3`, `bin/ibex3c` and `bin/libibex_aot_rt.a`. The benchmarks use the executables already in `bin/`. The development build and demo can replace the optimized V binary.

Run these commands sequentially on an otherwise idle machine. They write separate files to the same directory.

```sh
mise exec -- python3 bench/run.py --out benchmark-results
mise exec -- python3 bench/scale.py --out benchmark-results
mise exec -- python3 bench/cache.py > benchmark-results/cache.json
for run in 1 2 3 4 5; do
  mise exec -- node bench/session.mjs > "benchmark-results/sessions-$run.json"
done
python3 bench/summarize-sessions.py benchmark-results/sessions-*.json > benchmark-results/session-summary.csv
```

The first two commands default to `benchmark-results/`. The other commands write to stdout. Use an empty results directory each time. Use `--quick` for a two-round setup check. Use `run.py`’s `--no-aot` to skip native builds or `--no-embedded` to skip the in-process comparison. Keep partial runs in a separate directory. Compare binary hashes and machine details with [environment.json](results-0.3.0/environment.json) and the sweep settings with [scale-environment.json](results-0.3.0/scale-environment.json).

## What runs

The [checkout policy](workloads/policy.js) prices three basket lines with a quantity discount and delivery fee. One call returns 5,080 cents. The CLI runs six workloads and checks each process’s exit status and trimmed stdout.

| Workload | Work per launch |
| --- | --- |
| `minimal` | Print 42 |
| `quote` | Price the basket once |
| `batch` | Sum 500 identical quotes |
| `arithmetic` | Update a modular recurrence 25,000 times |
| `json` | Parse, price and serialize an order 200 times |
| `routes` | Run the [TypeScript route picker](../examples/routes.ts) |

**CLI.** [run.py](run.py) shuffles 47 workload and mode combinations each round, discards five warmups and retains 40 rounds. Every sample launches a fresh process. Filesystem caches can stay warm. The [observer](observe.c) measures monotonic time from immediately before process creation through exit.

- `v.source` compiles in process. `v.vib` loads prebuilt V bytecode and includes verification.
- `expo.source` launches the V wrapper, Expo compiler and runtime, including temporary file handling. `expo.ibc` keeps the wrapper and runs prebuilt Expo bytecode. `expo.direct` runs that bytecode directly with `ibex3`.
- `expo.aot` launches an already built native executable. The separate `compile` phase measures nine fresh builds of the single-quote workload per format, including compiler startup and output writing.
- `node` runs source. `node.jitless` disables JIT compilation and covers JavaScript only because Node’s TypeScript stripping requires WebAssembly.

**Scale.** [scale.py](scale.py) changes only the [batch loop bound](workloads/batch.js) across ten sizes from 1 to 5,000. It shuffles four modes across sizes for five warmup and 30 measured rounds. Each launch checks the sum against 5,080 times the batch size. Divide launch time by `work` for amortized cost per quote.

**MCP.** [One connected client](mcp.mjs) rotates source, replay and comparison requests over five warmup and 40 measured rounds. Timings include the local tool round trip and guest process work. Server startup and initial compilation for digest replay occur before timing. The client checks results, source hashes and logs. `compare` runs both engines. With automatic caching in 0.3.0, the harness primes source requests when preparing replay. Version 0.2.0 compiled every source request. Use the separate miss/hit comparison to isolate cache effects within this release.

**Sessions.** [session.mjs](session.mjs) starts a fresh MCP server and one worker for each direct CLI. It opens the native VM once per connection and records startup separately. Each of five runs discards five warmup rounds, then measures 40 rounds with 100 sequential calls per mode. Order rotates each round. Every call must return 5,080 with no output. [The Node worker](session-node.mjs) uses a cached function in a VM context and the same line protocol. V charges VM budgets and returns a report. Node has no matching fuel counter. For each engine, the same script then clears the MCP cache outside the timer and measures 40 pairs of forced misses and hits, checking digests and cache flags. The pooled [summary](results-0.3.0/session-summary.csv) uses all individual samples. The first raw run is named `sessions.json` and subsequent files have numeric suffixes.

**Disk cache.** [cache.py](cache.py) uses two fixtures and three modes with five warmups and 40 shuffled rounds. Each timed invocation is a fresh process. Bypass omits the cache flag, cold uses an empty slot, and warm uses a primed slot. The harness validates each result, verifies cold writes and checks that warm runs leave the primed entry unchanged. [Samples and summaries](results-0.3.0/cache.json) use the same observer as the CLI runs.

**Embedded.** Each [host](embedded/) initializes once and runs ten warmup batches followed by 40 timed batches of 1,000 calls. Checksums validate each measured batch. V calls a named session function and receives a report, with a cumulative 2,047 MiB guest allocation budget. Node invokes a cached function from a VM context, with or without JIT. The host interfaces and optimization opportunities differ.

For the [in-process Expo measurement](results-0.3.0/expo-embedded.json), follow the [Rust benchmark instructions](expo-embedded/README.md). This separate host uses the same policy, timed batch sizes and checksums. The normal two-engine suite runs without a Rust checkout.

To reproduce the arithmetic call counts in each source tree, use a separate build with V profiling. Compare `builtin__string__f64` and `ibex__resolve`. The timing tables use uninstrumented release binaries.

```sh
mise exec -- v -profile /tmp/ibex-profile.txt -o /tmp/ibex-profile cmd/ibex-v
/tmp/ibex-profile --print-fuel bench/workloads/arithmetic.js
```

## Read the files

[Main samples](results-0.3.0/samples.csv) contain 2,227 observations. [Scale samples](results-0.3.0/scale-samples.csv) add 1,200. Summary wall times use `wall_ns / operations / 1,000,000` milliseconds. Embedded rows have 1,000 operations per batch, so their p95 describes batch averages. All CLI and scale times cover the entire launch.

P95 uses the nearest rank, so it is the 38th of 40 sorted samples and the maximum of nine compile samples. Median absolute deviation describes run-to-run spread. These small local samples provide limited evidence about production tail latency.

For processes, Linux `wait4` reports user plus system CPU in microseconds and peak resident memory in KiB. Summaries give median CPU milliseconds and median peak MiB. CPU includes waited-for descendants. Peak RSS reflects the largest individual process high-water mark across that tree. Concurrent memory totals and guest heap usage require separate measurements. Blank counters mean unmeasured.
