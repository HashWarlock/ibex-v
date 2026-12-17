# Ibex V 0.6.0 benchmark comparison

Measured 2026-12-14T04:17:33.495483+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.5.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 3/0/2 × 1, 4/0/1 × 4, 5/0/0 × 95 |
| previous.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 3/0/2 × 1, 4/0/1 × 4, 5/0/0 × 95 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 34/0/466 | 0/0/5 × 71, 1/0/4 × 25, 2/0/3 × 3, 3/0/2 × 1 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 2/0/3 | 16/0/484 | 0/0/5 × 86, 1/0/4 × 13, 3/0/2 × 1 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 459/0/41 | 3/0/2 × 3, 4/0/1 × 35, 5/0/0 × 62 |
| previous.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 445/0/55 | 2/0/3 × 2, 3/0/2 × 5, 4/0/1 × 39, 5/0/0 × 54 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 35/0/465 | 0/0/5 × 70, 1/0/4 × 25, 2/0/3 × 5 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 3/2/0 | 17/0/483 | 0/0/5 × 85, 1/0/4 × 13, 2/0/3 × 2 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.369 | 4.622 | 3.216 | 5.135 | — | — | — |
| v.source | 1.380 (-59.04%) | 1.971 (-57.35%) | 1.306 (-59.41%) | 2.348 (-54.28%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.440 (-57.25%) | 2.729 (-40.95%) | 1.361 (-57.70%) | 2.402 (-53.21%) | 98/0/2 | 98/0/2 | 100/0/0 |
| linked.source | 4.395 (+30.46%) | 5.507 (+19.13%) | 4.356 (+35.43%) | 6.078 (+18.37%) | 6/0/94 | 4/0/96 | 0/0/100 |
| expo.source | 5.091 (+51.10%) | 7.013 (+51.73%) | 5.018 (+55.99%) | 5.129 (-0.11%) | 3/0/97 | 0/0/100 | 47/3/50 |
| node | 26.726 (+693.26%) | 37.369 (+708.47%) | 26.962 (+738.22%) | 42.289 (+723.58%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.541 | 2.163 | 1.490 | 3.688 | — | — | — |
| v.vib | 1.274 (-17.31%) | 1.957 (-9.53%) | 1.209 (-18.89%) | 2.176 (-41.00%) | 85/0/15 | 86/0/14 | 100/0/0 |
| previous.vib | 1.349 (-12.46%) | 1.965 (-9.16%) | 1.274 (-14.56%) | 2.340 (-36.55%) | 79/0/21 | 79/0/21 | 100/0/0 |
| linked.ibc | 2.335 (+51.53%) | 3.036 (+40.38%) | 2.253 (+51.19%) | 5.828 (+58.05%) | 5/0/95 | 5/0/95 | 0/0/100 |
| expo.ibc | 2.896 (+87.94%) | 4.060 (+87.74%) | 2.849 (+91.18%) | 3.680 (-0.21%) | 2/0/98 | 1/0/99 | 59/6/35 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.361 | 5.031 | 3.212 | 5.143 | — | — | — |
| v.source | 1.401 (-58.31%) | 1.996 (-60.32%) | 1.327 (-58.69%) | 2.461 (-52.15%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.455 (-56.70%) | 1.924 (-61.76%) | 1.391 (-56.72%) | 2.652 (-48.42%) | 97/0/3 | 97/0/3 | 100/0/0 |
| linked.source | 4.627 (+37.66%) | 6.714 (+33.47%) | 4.571 (+42.29%) | 6.027 (+17.20%) | 7/0/93 | 4/0/96 | 0/0/100 |
| expo.source | 5.253 (+56.29%) | 7.144 (+42.02%) | 5.173 (+61.03%) | 5.145 (+0.04%) | 5/0/95 | 4/0/96 | 39/7/54 |
| node | 26.292 (+682.20%) | 37.226 (+640.00%) | 27.097 (+743.49%) | 44.566 (+766.62%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.608 | 2.362 | 1.534 | 3.688 | — | — | — |
| v.vib | 1.299 (-19.19%) | 1.995 (-15.55%) | 1.228 (-19.89%) | 2.352 (-36.23%) | 86/0/14 | 85/0/15 | 100/0/0 |
| previous.vib | 1.393 (-13.40%) | 1.909 (-19.16%) | 1.316 (-14.18%) | 2.402 (-34.85%) | 79/0/21 | 80/0/20 | 100/0/0 |
| linked.ibc | 2.463 (+53.15%) | 3.969 (+68.05%) | 2.386 (+55.62%) | 5.828 (+58.05%) | 6/0/94 | 3/0/97 | 0/0/100 |
| expo.ibc | 2.977 (+85.13%) | 4.101 (+73.63%) | 2.880 (+87.81%) | 3.688 (+0.00%) | 2/0/98 | 0/0/100 | 49/7/44 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.817 | 5.540 | 3.680 | 5.016 | — | — | — |
| v.source | 1.405 (-63.19%) | 2.061 (-62.79%) | 1.332 (-63.81%) | 2.357 (-53.00%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.562 (-59.09%) | 2.121 (-61.71%) | 1.464 (-60.22%) | 2.527 (-49.61%) | 100/0/0 | 99/0/1 | 100/0/0 |
| linked.source | 4.910 (+28.64%) | 6.680 (+20.59%) | 4.893 (+32.93%) | 6.051 (+20.64%) | 8/0/92 | 7/0/93 | 0/0/100 |
| expo.source | 5.611 (+47.00%) | 9.471 (+70.96%) | 5.488 (+49.11%) | 4.992 (-0.47%) | 3/0/97 | 2/0/98 | 54/8/38 |
| node | 26.172 (+585.67%) | 33.678 (+507.96%) | 28.346 (+670.17%) | 50.039 (+897.66%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.221 | 3.531 | 2.120 | 3.652 | — | — | — |
| v.vib | 1.342 (-39.57%) | 1.898 (-46.23%) | 1.272 (-39.99%) | 2.109 (-42.25%) | 97/0/3 | 97/0/3 | 100/0/0 |
| previous.vib | 1.486 (-33.12%) | 1.993 (-43.55%) | 1.415 (-33.25%) | 2.277 (-37.65%) | 97/0/3 | 96/0/4 | 100/0/0 |
| linked.ibc | 2.927 (+31.78%) | 4.022 (+13.92%) | 2.847 (+34.26%) | 5.828 (+59.57%) | 6/0/94 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.603 (+62.19%) | 5.971 (+69.10%) | 3.533 (+66.59%) | 3.652 (+0.00%) | 4/0/96 | 2/0/98 | 42/9/49 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.634 | 5.153 | 3.490 | 5.195 | — | — | — |
| v.source | 1.396 (-61.59%) | 1.943 (-62.29%) | 1.312 (-62.42%) | 2.574 (-50.45%) | 98/0/2 | 99/0/1 | 100/0/0 |
| previous.source | 1.439 (-60.41%) | 2.460 (-52.25%) | 1.363 (-60.93%) | 2.652 (-48.95%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.883 (+34.36%) | 6.548 (+27.07%) | 4.832 (+38.45%) | 6.205 (+19.44%) | 9/0/91 | 6/0/94 | 0/0/100 |
| expo.source | 5.250 (+44.45%) | 7.593 (+47.35%) | 5.223 (+49.66%) | 5.203 (+0.15%) | 3/0/97 | 5/0/95 | 44/8/48 |
| node | 26.747 (+635.94%) | 33.747 (+554.95%) | 27.213 (+679.76%) | 44.727 (+760.90%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.834 | 3.375 | 1.757 | 3.965 | — | — | — |
| v.vib | 1.350 (-26.40%) | 2.437 (-27.78%) | 1.284 (-26.95%) | 2.555 (-35.57%) | 92/0/8 | 91/0/9 | 100/0/0 |
| previous.vib | 1.410 (-23.12%) | 2.074 (-38.56%) | 1.351 (-23.11%) | 2.652 (-33.10%) | 93/0/7 | 93/0/7 | 100/0/0 |
| linked.ibc | 2.633 (+43.54%) | 3.623 (+7.35%) | 2.553 (+45.28%) | 6.055 (+52.71%) | 8/0/92 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.156 (+72.07%) | 4.860 (+43.98%) | 3.104 (+76.66%) | 3.957 (-0.20%) | 5/0/95 | 2/0/98 | 50/8/42 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.844 | 5.010 | 3.679 | 5.129 | — | — | — |
| v.source | 1.423 (-62.99%) | 2.104 (-58.00%) | 1.346 (-63.42%) | 2.469 (-51.87%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.528 (-60.26%) | 2.530 (-49.51%) | 1.461 (-60.29%) | 2.652 (-48.29%) | 100/0/0 | 100/0/0 | 100/0/0 |
| linked.source | 5.228 (+35.98%) | 7.130 (+42.30%) | 5.184 (+40.88%) | 6.055 (+18.05%) | 4/0/96 | 3/0/97 | 0/0/100 |
| expo.source | 5.799 (+50.84%) | 8.174 (+63.14%) | 5.744 (+56.09%) | 5.139 (+0.19%) | 2/0/98 | 3/0/97 | 41/6/53 |
| node | 27.317 (+610.56%) | 38.085 (+660.14%) | 29.204 (+693.69%) | 50.072 (+876.28%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.115 | 3.433 | 2.040 | 3.703 | — | — | — |
| v.vib | 1.322 (-37.48%) | 1.737 (-49.41%) | 1.248 (-38.80%) | 2.355 (-36.39%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.vib | 1.437 (-32.05%) | 1.926 (-43.89%) | 1.347 (-33.97%) | 2.402 (-35.13%) | 97/0/3 | 98/0/2 | 100/0/0 |
| linked.ibc | 2.894 (+36.85%) | 5.356 (+56.04%) | 2.826 (+38.53%) | 5.820 (+57.17%) | 10/0/90 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.523 (+66.60%) | 5.489 (+59.91%) | 3.469 (+70.02%) | 3.688 (-0.42%) | 4/0/96 | 2/0/98 | 51/7/42 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 176.180 | 435.995 |
| v | 14.411 (-91.82%) | 18.318 (-95.80%) |
| v.no-memo | 34.256 (-80.56%) | 86.388 (-80.19%) |
| linked | 235.353 (+33.59%) | 381.664 (-12.46%) |
| node | 11.848 (-93.28%) | 17.045 (-96.09%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 26.118 | 85.686 | — |
| vCli | 10,000 | 19.159 (-26.64%) | 44.796 (-47.72%) | 77/0/23 |
| linkedMcp | 10,000 | 79.463 | 186.216 | — |
| vMcp | 10,000 | 37.821 (-52.40%) | 111.515 (-40.12%) | 100/0/0 |
| expoMiss | 100 | 7,107.941 | 10,773.755 | — |
| vMiss | 100 | 3,609.873 (-49.21%) | 6,507.792 (-39.60%) | 97/0/3 |
| expoHit | 100 | 3,630.032 | 5,710.553 | — |
| vHit | 100 | 341.770 (-90.58%) | 585.616 (-89.75%) | 100/0/0 |
| expoReplay | 100 | 3,490.150 | 5,453.043 | — |
| vReplay | 100 | 281.236 (-91.94%) | 521.040 (-90.44%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
