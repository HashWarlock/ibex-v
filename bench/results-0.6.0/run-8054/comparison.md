# Ibex V 0.6.0 benchmark comparison

Measured 2026-12-14T04:16:49.800254+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.5.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 491/0/9 | 3/0/2 × 1, 4/0/1 × 7, 5/0/0 × 92 |
| previous.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 495/0/5 | 4/0/1 × 5, 5/0/0 × 95 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 44/0/456 | 0/0/5 × 65, 1/0/4 × 28, 2/0/3 × 5, 3/0/2 × 2 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 2/1/2 | 33/0/467 | 0/0/5 × 75, 1/0/4 × 17, 2/0/3 × 8 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 447/0/53 | 1/0/4 × 1, 3/0/2 × 10, 4/0/1 × 29, 5/0/0 × 60 |
| previous.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 442/0/58 | 2/0/3 × 1, 3/0/2 × 8, 4/0/1 × 39, 5/0/0 × 52 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 35/0/465 | 0/0/5 × 71, 1/0/4 × 24, 2/0/3 × 4, 3/0/2 × 1 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 4/1/0 | 23/0/477 | 0/0/5 × 80, 1/0/4 × 17, 2/0/3 × 3 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.394 | 4.809 | 3.259 | 5.125 | — | — | — |
| v.source | 1.379 (-59.37%) | 2.293 (-52.32%) | 1.304 (-59.99%) | 2.348 (-54.19%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.477 (-56.48%) | 2.354 (-51.04%) | 1.409 (-56.77%) | 2.402 (-53.12%) | 98/0/2 | 99/0/1 | 100/0/0 |
| linked.source | 4.589 (+35.19%) | 7.030 (+46.19%) | 4.521 (+38.74%) | 6.061 (+18.25%) | 8/0/92 | 8/0/92 | 0/0/100 |
| expo.source | 5.278 (+55.48%) | 8.701 (+80.94%) | 5.221 (+60.19%) | 5.139 (+0.27%) | 3/0/97 | 3/0/97 | 45/2/53 |
| node | 28.064 (+726.78%) | 42.580 (+785.42%) | 27.712 (+750.32%) | 42.289 (+725.15%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.608 | 3.219 | 1.505 | 3.703 | — | — | — |
| v.vib | 1.355 (-15.78%) | 2.032 (-36.88%) | 1.254 (-16.71%) | 2.191 (-40.82%) | 83/0/17 | 84/0/16 | 100/0/0 |
| previous.vib | 1.347 (-16.27%) | 2.243 (-30.32%) | 1.282 (-14.85%) | 2.340 (-36.81%) | 81/0/19 | 83/0/17 | 100/0/0 |
| linked.ibc | 2.480 (+54.20%) | 4.115 (+27.81%) | 2.338 (+55.35%) | 5.820 (+57.17%) | 10/0/90 | 5/0/95 | 0/0/100 |
| expo.ibc | 2.943 (+82.95%) | 4.163 (+29.32%) | 2.871 (+90.76%) | 3.688 (-0.42%) | 6/0/94 | 3/0/97 | 50/5/45 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.495 | 5.976 | 3.303 | 5.139 | — | — | — |
| v.source | 1.458 (-58.28%) | 2.223 (-62.80%) | 1.393 (-57.82%) | 2.461 (-52.11%) | 97/0/3 | 98/0/2 | 100/0/0 |
| previous.source | 1.559 (-55.39%) | 2.440 (-59.17%) | 1.474 (-55.37%) | 2.652 (-48.38%) | 99/0/1 | 100/0/0 | 100/0/0 |
| linked.source | 4.726 (+35.22%) | 7.292 (+22.03%) | 4.678 (+41.65%) | 6.051 (+17.75%) | 8/0/92 | 8/0/92 | 0/0/100 |
| expo.source | 5.481 (+56.80%) | 7.451 (+24.69%) | 5.306 (+60.68%) | 5.139 (+0.00%) | 6/0/94 | 6/0/94 | 50/6/44 |
| node | 27.723 (+693.14%) | 37.083 (+520.58%) | 28.489 (+762.65%) | 44.566 (+767.27%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.652 | 2.711 | 1.586 | 3.688 | — | — | — |
| v.vib | 1.341 (-18.78%) | 2.684 (-1.01%) | 1.280 (-19.29%) | 2.355 (-36.12%) | 87/0/13 | 84/0/16 | 100/0/0 |
| previous.vib | 1.425 (-13.72%) | 2.162 (-20.24%) | 1.350 (-14.88%) | 2.402 (-34.85%) | 83/0/17 | 83/1/16 | 100/0/0 |
| linked.ibc | 2.537 (+53.63%) | 4.518 (+66.65%) | 2.442 (+53.97%) | 5.818 (+57.79%) | 4/0/96 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.051 (+84.72%) | 4.761 (+75.63%) | 2.975 (+87.58%) | 3.686 (-0.05%) | 4/0/96 | 5/0/95 | 48/6/46 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.908 | 6.143 | 3.740 | 5.020 | — | — | — |
| v.source | 1.521 (-61.09%) | 2.546 (-58.56%) | 1.419 (-62.06%) | 2.344 (-53.31%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.541 (-60.56%) | 2.523 (-58.93%) | 1.477 (-60.51%) | 2.527 (-49.65%) | 99/0/1 | 100/0/0 | 100/0/0 |
| linked.source | 5.180 (+32.57%) | 8.601 (+40.01%) | 5.099 (+36.35%) | 6.029 (+20.12%) | 7/0/93 | 7/0/93 | 0/0/100 |
| expo.source | 5.556 (+42.17%) | 7.543 (+22.80%) | 5.489 (+46.78%) | 4.988 (-0.62%) | 7/0/93 | 5/0/95 | 52/11/37 |
| node | 28.239 (+622.63%) | 38.323 (+523.85%) | 30.353 (+711.58%) | 49.945 (+895.02%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.296 | 3.585 | 2.237 | 3.570 | — | — | — |
| v.vib | 1.437 (-37.39%) | 2.841 (-20.74%) | 1.369 (-38.80%) | 2.109 (-40.92%) | 93/0/7 | 94/0/6 | 100/0/0 |
| previous.vib | 1.520 (-33.78%) | 2.333 (-34.93%) | 1.450 (-35.20%) | 2.277 (-36.21%) | 95/0/5 | 96/0/4 | 100/0/0 |
| linked.ibc | 3.055 (+33.08%) | 5.073 (+41.49%) | 2.978 (+33.10%) | 5.824 (+63.13%) | 8/0/92 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.666 (+59.69%) | 5.447 (+51.94%) | 3.603 (+61.09%) | 3.562 (-0.22%) | 6/0/94 | 3/0/97 | 49/7/44 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.730 | 6.621 | 3.557 | 5.195 | — | — | — |
| v.source | 1.474 (-60.48%) | 2.235 (-66.24%) | 1.389 (-60.94%) | 2.594 (-50.08%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.503 (-59.70%) | 2.134 (-67.77%) | 1.398 (-60.69%) | 2.652 (-48.95%) | 100/0/0 | 99/0/1 | 100/0/0 |
| linked.source | 5.066 (+35.82%) | 7.645 (+15.47%) | 5.027 (+41.36%) | 6.184 (+19.02%) | 14/0/86 | 7/0/93 | 0/0/100 |
| expo.source | 5.683 (+52.37%) | 7.807 (+17.91%) | 5.593 (+57.26%) | 5.188 (-0.15%) | 10/0/90 | 7/0/93 | 58/3/39 |
| node | 27.869 (+647.24%) | 34.464 (+420.53%) | 28.597 (+704.08%) | 44.719 (+760.75%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.944 | 2.987 | 1.844 | 3.969 | — | — | — |
| v.vib | 1.429 (-26.52%) | 2.189 (-26.73%) | 1.336 (-27.55%) | 2.570 (-35.24%) | 90/0/10 | 91/0/9 | 100/0/0 |
| previous.vib | 1.451 (-25.39%) | 2.561 (-14.25%) | 1.367 (-25.89%) | 2.652 (-33.17%) | 88/0/12 | 90/0/10 | 100/0/0 |
| linked.ibc | 2.775 (+42.72%) | 4.212 (+41.02%) | 2.686 (+45.63%) | 6.049 (+52.41%) | 6/0/94 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.319 (+70.73%) | 5.996 (+100.74%) | 3.272 (+77.47%) | 3.969 (+0.00%) | 5/0/95 | 5/0/95 | 51/7/42 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.058 | 5.751 | 3.873 | 5.141 | — | — | — |
| v.source | 1.513 (-62.72%) | 2.446 (-57.47%) | 1.440 (-62.81%) | 2.453 (-52.28%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.532 (-62.25%) | 2.140 (-62.79%) | 1.465 (-62.17%) | 2.652 (-48.40%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 5.287 (+30.27%) | 7.942 (+38.09%) | 5.210 (+34.51%) | 6.053 (+17.74%) | 7/0/93 | 7/0/93 | 0/0/100 |
| expo.source | 6.062 (+49.37%) | 8.612 (+49.73%) | 6.022 (+55.49%) | 5.145 (+0.08%) | 7/0/93 | 1/0/99 | 50/6/44 |
| node | 27.693 (+582.34%) | 33.600 (+484.21%) | 30.562 (+689.10%) | 50.168 (+875.91%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.224 | 3.000 | 2.138 | 3.703 | — | — | — |
| v.vib | 1.383 (-37.82%) | 2.121 (-29.31%) | 1.321 (-38.21%) | 2.352 (-36.50%) | 94/0/6 | 95/0/5 | 100/0/0 |
| previous.vib | 1.476 (-33.63%) | 2.159 (-28.04%) | 1.393 (-34.87%) | 2.402 (-35.13%) | 95/0/5 | 99/0/1 | 100/0/0 |
| linked.ibc | 2.969 (+33.50%) | 4.569 (+52.31%) | 2.889 (+35.10%) | 5.805 (+56.75%) | 7/0/93 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.577 (+60.83%) | 4.548 (+51.62%) | 3.519 (+64.59%) | 3.688 (-0.42%) | 2/0/98 | 4/0/96 | 49/6/45 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 180.627 | 259.584 |
| v | 14.391 (-92.03%) | 14.512 (-94.41%) |
| v.no-memo | 34.165 (-81.09%) | 97.765 (-62.34%) |
| linked | 243.775 (+34.96%) | 391.369 (+50.77%) |
| node | 11.858 (-93.44%) | 39.989 (-84.59%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 16.133 | 48.101 | — |
| vCli | 10,000 | 19.869 (+23.16%) | 61.911 (+28.71%) | 10/0/90 |
| linkedMcp | 10,000 | 93.443 | 165.865 | — |
| vMcp | 10,000 | 41.596 (-55.49%) | 106.688 (-35.68%) | 100/0/0 |
| expoMiss | 100 | 6,460.757 | 7,718.813 | — |
| vMiss | 100 | 3,338.291 (-48.33%) | 4,631.848 (-39.99%) | 100/0/0 |
| expoHit | 100 | 3,261.798 | 4,405.814 | — |
| vHit | 100 | 351.608 (-89.22%) | 820.002 (-81.39%) | 100/0/0 |
| expoReplay | 100 | 3,247.166 | 4,005.182 | — |
| vReplay | 100 | 270.664 (-91.66%) | 527.520 (-86.83%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
