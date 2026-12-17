# Ibex V 0.6.0 benchmark comparison

Measured 2026-12-14T04:18:16.692541+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.5.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 493/0/7 | 3/0/2 × 1, 4/0/1 × 5, 5/0/0 × 94 |
| previous.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 490/0/10 | 4/0/1 × 10, 5/0/0 × 90 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 41/0/459 | 0/0/5 × 61, 1/0/4 × 37, 2/0/3 × 2 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 1/1/3 | 23/0/477 | 0/0/5 × 79, 1/0/4 × 19, 2/0/3 × 2 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 442/0/58 | 2/0/3 × 1, 3/0/2 × 9, 4/0/1 × 37, 5/0/0 × 53 |
| previous.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 423/0/77 | 2/0/3 × 2, 3/0/2 × 17, 4/0/1 × 37, 5/0/0 × 44 |
| linked.ibc | expo.direct | 0/0/5 | 1/0/4 | 0/0/5 | 0/0/5 | 41/0/459 | 0/0/5 × 63, 1/0/4 × 33, 2/0/3 × 4 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 2/0/3 | 23/0/477 | 0/0/5 × 79, 1/0/4 × 19, 2/0/3 × 2 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.094 | 5.538 | 2.925 | 5.129 | — | — | — |
| v.source | 1.241 (-59.89%) | 1.987 (-64.12%) | 1.163 (-60.25%) | 2.348 (-54.23%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.352 (-56.29%) | 1.764 (-68.14%) | 1.261 (-56.88%) | 2.402 (-53.16%) | 100/0/0 | 100/0/0 | 100/0/0 |
| linked.source | 4.279 (+38.32%) | 6.373 (+15.07%) | 4.171 (+42.64%) | 6.055 (+18.05%) | 8/0/92 | 6/0/94 | 0/0/100 |
| expo.source | 4.928 (+59.31%) | 7.527 (+35.91%) | 4.745 (+62.27%) | 5.145 (+0.30%) | 7/0/93 | 4/0/96 | 44/3/53 |
| node | 25.714 (+731.23%) | 34.240 (+518.24%) | 25.015 (+755.34%) | 42.574 (+730.08%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.465 | 2.704 | 1.383 | 3.684 | — | — | — |
| v.vib | 1.191 (-18.72%) | 2.161 (-20.08%) | 1.105 (-20.14%) | 2.180 (-40.83%) | 82/0/18 | 84/1/15 | 100/0/0 |
| previous.vib | 1.299 (-11.32%) | 2.382 (-11.90%) | 1.231 (-10.99%) | 2.340 (-36.48%) | 67/0/33 | 70/0/30 | 100/0/0 |
| linked.ibc | 2.218 (+51.36%) | 4.665 (+72.53%) | 2.125 (+53.65%) | 5.828 (+58.22%) | 8/0/92 | 4/0/96 | 0/0/100 |
| expo.ibc | 2.664 (+81.84%) | 4.715 (+74.36%) | 2.569 (+85.76%) | 3.688 (+0.11%) | 5/0/95 | 2/0/98 | 50/9/41 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.223 | 4.622 | 3.068 | 5.129 | — | — | — |
| v.source | 1.244 (-61.39%) | 1.873 (-59.48%) | 1.177 (-61.64%) | 2.469 (-51.87%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.376 (-57.29%) | 2.596 (-43.83%) | 1.296 (-57.76%) | 2.652 (-48.29%) | 96/0/4 | 99/0/1 | 100/0/0 |
| linked.source | 4.487 (+39.24%) | 6.965 (+50.70%) | 4.293 (+39.94%) | 6.086 (+18.66%) | 9/0/91 | 4/0/96 | 0/0/100 |
| expo.source | 5.039 (+56.35%) | 7.685 (+66.27%) | 4.866 (+58.60%) | 5.145 (+0.30%) | 3/0/97 | 2/0/98 | 45/4/51 |
| node | 26.407 (+719.42%) | 36.278 (+684.93%) | 25.784 (+740.40%) | 44.949 (+776.39%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.537 | 2.268 | 1.452 | 3.688 | — | — | — |
| v.vib | 1.197 (-22.11%) | 2.111 (-6.93%) | 1.117 (-23.07%) | 2.352 (-36.23%) | 82/0/18 | 81/0/19 | 100/0/0 |
| previous.vib | 1.283 (-16.53%) | 2.360 (+4.06%) | 1.188 (-18.18%) | 2.385 (-35.33%) | 78/0/22 | 83/0/17 | 100/0/0 |
| linked.ibc | 2.283 (+48.52%) | 3.314 (+46.10%) | 2.164 (+49.07%) | 5.820 (+57.84%) | 7/0/93 | 6/0/94 | 0/0/100 |
| expo.ibc | 2.766 (+79.94%) | 3.906 (+72.20%) | 2.676 (+84.33%) | 3.684 (-0.11%) | 4/0/96 | 2/0/98 | 47/10/43 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.559 | 6.651 | 3.392 | 5.018 | — | — | — |
| v.source | 1.380 (-61.23%) | 2.384 (-64.16%) | 1.290 (-61.98%) | 2.344 (-53.29%) | 98/0/2 | 99/0/1 | 100/0/0 |
| previous.source | 1.476 (-58.54%) | 2.842 (-57.28%) | 1.379 (-59.34%) | 2.527 (-49.63%) | 98/0/2 | 100/0/0 | 100/0/0 |
| linked.source | 4.957 (+39.26%) | 7.274 (+9.37%) | 4.826 (+42.30%) | 6.055 (+20.67%) | 13/0/87 | 6/0/94 | 0/0/100 |
| expo.source | 5.426 (+52.47%) | 8.197 (+23.24%) | 5.154 (+51.98%) | 5.016 (-0.04%) | 6/0/94 | 4/0/96 | 50/10/40 |
| node | 28.607 (+703.77%) | 46.782 (+603.36%) | 27.319 (+705.51%) | 47.582 (+848.31%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.090 | 3.048 | 2.013 | 3.633 | — | — | — |
| v.vib | 1.296 (-38.02%) | 1.790 (-41.28%) | 1.216 (-39.62%) | 2.109 (-41.94%) | 96/0/4 | 96/0/4 | 100/0/0 |
| previous.vib | 1.442 (-31.02%) | 2.075 (-31.92%) | 1.349 (-32.99%) | 2.277 (-37.31%) | 95/0/5 | 98/0/2 | 100/0/0 |
| linked.ibc | 2.876 (+37.60%) | 5.604 (+83.86%) | 2.751 (+36.66%) | 5.816 (+60.11%) | 8/0/92 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.462 (+65.61%) | 5.717 (+87.57%) | 3.351 (+66.47%) | 3.703 (+1.94%) | 4/0/96 | 3/0/97 | 47/4/49 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.365 | 4.913 | 3.186 | 5.188 | — | — | — |
| v.source | 1.309 (-61.11%) | 2.097 (-57.31%) | 1.230 (-61.39%) | 2.586 (-50.15%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.388 (-58.77%) | 2.007 (-59.16%) | 1.317 (-58.65%) | 2.652 (-48.87%) | 98/0/2 | 99/0/1 | 100/0/0 |
| linked.source | 4.787 (+42.24%) | 7.095 (+44.42%) | 4.641 (+45.68%) | 6.178 (+19.09%) | 4/0/96 | 2/0/98 | 0/0/100 |
| expo.source | 5.186 (+54.11%) | 7.805 (+58.86%) | 5.032 (+57.96%) | 5.195 (+0.15%) | 4/0/96 | 1/0/99 | 47/2/51 |
| node | 26.813 (+696.74%) | 35.957 (+631.87%) | 25.974 (+715.25%) | 44.949 (+766.49%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.737 | 3.254 | 1.648 | 3.957 | — | — | — |
| v.vib | 1.295 (-25.45%) | 3.220 (-1.05%) | 1.201 (-27.12%) | 2.570 (-35.04%) | 84/0/16 | 83/0/17 | 100/0/0 |
| previous.vib | 1.333 (-23.24%) | 2.491 (-23.45%) | 1.238 (-24.88%) | 2.652 (-32.97%) | 88/0/12 | 91/0/9 | 100/0/0 |
| linked.ibc | 2.658 (+52.99%) | 5.659 (+73.89%) | 2.526 (+53.31%) | 6.074 (+53.50%) | 10/0/90 | 4/0/96 | 0/0/100 |
| expo.ibc | 2.959 (+70.33%) | 4.543 (+39.60%) | 2.849 (+72.88%) | 3.959 (+0.05%) | 5/0/95 | 1/0/99 | 48/4/48 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.709 | 4.901 | 3.522 | 5.145 | — | — | — |
| v.source | 1.304 (-64.84%) | 2.954 (-39.74%) | 1.222 (-65.32%) | 2.469 (-52.01%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.406 (-62.09%) | 2.079 (-57.57%) | 1.323 (-62.44%) | 2.652 (-48.44%) | 98/0/2 | 98/0/2 | 100/0/0 |
| linked.source | 5.126 (+38.21%) | 7.125 (+45.37%) | 4.902 (+39.20%) | 6.055 (+17.69%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.source | 5.574 (+50.28%) | 8.725 (+78.02%) | 5.350 (+51.90%) | 5.145 (+0.00%) | 3/0/97 | 2/0/98 | 42/8/50 |
| node | 29.061 (+683.58%) | 40.249 (+721.19%) | 28.192 (+700.44%) | 45.201 (+778.63%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.126 | 3.639 | 2.037 | 3.688 | — | — | — |
| v.vib | 1.242 (-41.56%) | 1.697 (-53.36%) | 1.169 (-42.59%) | 2.355 (-36.12%) | 98/0/2 | 100/0/0 | 100/0/0 |
| previous.vib | 1.351 (-36.44%) | 2.406 (-33.88%) | 1.248 (-38.73%) | 2.436 (-33.95%) | 95/0/5 | 97/0/3 | 100/0/0 |
| linked.ibc | 2.812 (+32.28%) | 3.556 (-2.28%) | 2.728 (+33.90%) | 5.816 (+57.73%) | 8/0/92 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.377 (+58.84%) | 4.889 (+34.38%) | 3.275 (+60.75%) | 3.684 (-0.11%) | 5/0/95 | 3/0/97 | 51/9/40 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 175.394 | 256.379 |
| v | 14.361 (-91.81%) | 15.112 (-94.11%) |
| v.no-memo | 34.887 (-80.11%) | 48.872 (-80.94%) |
| linked | 241.498 (+37.69%) | 384.117 (+49.82%) |
| node | 15.062 (-91.41%) | 20.351 (-92.06%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 15.422 | 30.315 | — |
| vCli | 10,000 | 8.943 (-42.01%) | 16.515 (-45.52%) | 100/0/0 |
| linkedMcp | 10,000 | 49.203 | 115.471 | — |
| vMcp | 10,000 | 22.454 (-54.36%) | 61.140 (-47.05%) | 100/0/0 |
| expoMiss | 100 | 5,909.447 | 7,422.052 | — |
| vMiss | 100 | 3,155.981 (-46.59%) | 4,208.662 (-43.30%) | 100/0/0 |
| expoHit | 100 | 2,946.151 | 3,975.718 | — |
| vHit | 100 | 227.422 (-92.28%) | 384.699 (-90.32%) | 100/0/0 |
| expoReplay | 100 | 2,855.572 | 3,966.343 | — |
| vReplay | 100 | 190.452 (-93.33%) | 679.925 (-82.86%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
