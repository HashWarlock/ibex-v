# Ibex V 0.6.0 benchmark comparison

Measured 2026-12-14T04:16:07.387908+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.5.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 4/0/1 × 6, 5/0/0 × 94 |
| previous.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 3/0/2 × 1, 4/0/1 × 4, 5/0/0 × 95 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 28/0/472 | 0/0/5 × 72, 1/0/4 × 28 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 3/1/1 | 13/0/487 | 0/0/5 × 87, 1/0/4 × 13 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 451/0/49 | 3/0/2 × 5, 4/0/1 × 39, 5/0/0 × 56 |
| previous.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 436/0/64 | 2/0/3 × 2, 3/0/2 × 7, 4/0/1 × 44, 5/0/0 × 47 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 36/0/464 | 0/0/5 × 68, 1/0/4 × 28, 2/0/3 × 4 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 1/2/2 | 14/0/486 | 0/0/5 × 86, 1/0/4 × 14 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.261 | 4.502 | 3.131 | 5.125 | — | — | — |
| v.source | 1.368 (-58.04%) | 1.898 (-57.85%) | 1.298 (-58.57%) | 2.348 (-54.19%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.452 (-55.46%) | 1.868 (-58.51%) | 1.393 (-55.52%) | 2.402 (-53.12%) | 100/0/0 | 99/0/1 | 100/0/0 |
| linked.source | 4.628 (+41.93%) | 6.005 (+33.39%) | 4.577 (+46.18%) | 6.053 (+18.10%) | 6/0/94 | 4/0/96 | 0/0/100 |
| expo.source | 5.066 (+55.35%) | 6.767 (+50.30%) | 5.005 (+59.84%) | 5.129 (+0.08%) | 2/0/98 | 0/0/100 | 44/2/54 |
| node | 26.810 (+722.19%) | 34.540 (+667.20%) | 27.012 (+762.61%) | 42.289 (+725.15%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.548 | 2.727 | 1.486 | 3.684 | — | — | — |
| v.vib | 1.301 (-15.99%) | 2.253 (-17.40%) | 1.234 (-16.90%) | 2.176 (-40.93%) | 86/0/14 | 88/1/11 | 100/0/0 |
| previous.vib | 1.358 (-12.30%) | 1.800 (-33.99%) | 1.302 (-12.39%) | 2.338 (-36.53%) | 76/0/24 | 78/1/21 | 100/0/0 |
| linked.ibc | 2.313 (+49.38%) | 4.440 (+62.81%) | 2.251 (+51.53%) | 5.826 (+58.17%) | 8/0/92 | 8/0/92 | 0/0/100 |
| expo.ibc | 2.890 (+86.65%) | 4.463 (+63.66%) | 2.833 (+90.71%) | 3.684 (+0.00%) | 4/0/96 | 2/0/98 | 47/4/49 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.381 | 4.849 | 3.170 | 5.141 | — | — | — |
| v.source | 1.397 (-58.68%) | 1.920 (-60.40%) | 1.314 (-58.55%) | 2.457 (-52.20%) | 99/0/1 | 98/0/2 | 100/0/0 |
| previous.source | 1.471 (-56.48%) | 2.125 (-56.19%) | 1.397 (-55.95%) | 2.652 (-48.40%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.552 (+34.63%) | 6.683 (+37.82%) | 4.492 (+41.70%) | 6.059 (+17.86%) | 7/0/93 | 3/0/97 | 0/0/100 |
| expo.source | 5.290 (+56.47%) | 8.184 (+68.77%) | 5.239 (+65.25%) | 5.129 (-0.23%) | 4/0/96 | 1/0/99 | 47/4/49 |
| node | 26.328 (+678.71%) | 33.488 (+590.60%) | 27.041 (+753.03%) | 44.570 (+767.02%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.548 | 2.067 | 1.490 | 3.684 | — | — | — |
| v.vib | 1.302 (-15.89%) | 1.952 (-5.57%) | 1.228 (-17.62%) | 2.344 (-36.37%) | 85/0/15 | 87/0/13 | 100/0/0 |
| previous.vib | 1.399 (-9.62%) | 2.065 (-0.13%) | 1.304 (-12.52%) | 2.402 (-34.78%) | 77/0/23 | 80/0/20 | 100/0/0 |
| linked.ibc | 2.450 (+58.29%) | 4.160 (+101.20%) | 2.361 (+58.46%) | 5.824 (+58.11%) | 1/0/99 | 2/0/98 | 0/0/100 |
| expo.ibc | 2.954 (+90.86%) | 3.836 (+85.54%) | 2.893 (+94.16%) | 3.688 (+0.11%) | 1/0/99 | 2/0/98 | 50/6/44 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.692 | 4.867 | 3.557 | 5.020 | — | — | — |
| v.source | 1.450 (-60.72%) | 1.909 (-60.76%) | 1.379 (-61.25%) | 2.336 (-53.46%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.517 (-58.90%) | 2.645 (-45.65%) | 1.439 (-59.54%) | 2.527 (-49.65%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.949 (+34.05%) | 7.008 (+44.01%) | 4.901 (+37.78%) | 6.051 (+20.54%) | 4/0/96 | 3/0/97 | 0/0/100 |
| expo.source | 5.792 (+56.88%) | 7.804 (+60.35%) | 5.755 (+61.79%) | 4.992 (-0.54%) | 2/0/98 | 3/0/97 | 50/7/43 |
| node | 27.004 (+631.40%) | 36.356 (+647.06%) | 28.855 (+711.23%) | 49.955 (+895.21%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.186 | 3.427 | 2.067 | 3.570 | — | — | — |
| v.vib | 1.431 (-34.52%) | 2.169 (-36.70%) | 1.364 (-34.03%) | 2.111 (-40.86%) | 96/0/4 | 95/0/5 | 100/0/0 |
| previous.vib | 1.472 (-32.66%) | 2.043 (-40.39%) | 1.395 (-32.53%) | 2.277 (-36.21%) | 96/0/4 | 94/0/6 | 100/0/0 |
| linked.ibc | 2.896 (+32.52%) | 4.075 (+18.91%) | 2.833 (+37.03%) | 5.820 (+63.02%) | 11/0/89 | 10/0/90 | 0/0/100 |
| expo.ibc | 3.637 (+66.42%) | 5.183 (+51.25%) | 3.583 (+73.33%) | 3.652 (+2.30%) | 3/0/97 | 3/0/97 | 38/10/52 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.545 | 4.476 | 3.412 | 5.203 | — | — | — |
| v.source | 1.399 (-60.54%) | 2.134 (-52.32%) | 1.315 (-61.44%) | 2.602 (-50.00%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.463 (-58.72%) | 2.075 (-53.64%) | 1.399 (-59.01%) | 2.652 (-49.02%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.838 (+36.49%) | 6.894 (+54.01%) | 4.794 (+40.50%) | 6.174 (+18.66%) | 4/0/96 | 3/0/97 | 0/0/100 |
| expo.source | 5.461 (+54.05%) | 7.378 (+64.82%) | 5.378 (+57.62%) | 5.203 (+0.00%) | 1/0/99 | 4/0/96 | 48/10/42 |
| node | 26.686 (+652.86%) | 35.157 (+685.38%) | 27.500 (+705.99%) | 44.750 (+760.06%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.826 | 2.386 | 1.754 | 3.969 | — | — | — |
| v.vib | 1.358 (-25.62%) | 1.873 (-21.49%) | 1.281 (-26.95%) | 2.570 (-35.24%) | 90/0/10 | 90/0/10 | 100/0/0 |
| previous.vib | 1.421 (-22.16%) | 2.083 (-12.69%) | 1.346 (-23.24%) | 2.629 (-33.76%) | 89/0/11 | 91/0/9 | 100/0/0 |
| linked.ibc | 2.751 (+50.65%) | 4.742 (+98.78%) | 2.659 (+51.61%) | 6.055 (+52.56%) | 5/0/95 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.193 (+74.88%) | 4.978 (+108.65%) | 3.138 (+78.93%) | 3.969 (+0.00%) | 0/0/100 | 1/0/99 | 44/9/47 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.029 | 4.956 | 3.848 | 5.145 | — | — | — |
| v.source | 1.415 (-64.88%) | 1.841 (-62.86%) | 1.335 (-65.29%) | 2.469 (-52.01%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.509 (-62.54%) | 3.052 (-38.41%) | 1.438 (-62.63%) | 2.652 (-48.44%) | 97/0/3 | 98/0/2 | 100/0/0 |
| linked.source | 5.176 (+28.47%) | 7.715 (+55.66%) | 5.065 (+31.64%) | 6.062 (+17.84%) | 7/0/93 | 4/0/96 | 0/0/100 |
| expo.source | 5.597 (+38.94%) | 7.377 (+48.85%) | 5.543 (+44.08%) | 5.129 (-0.30%) | 4/0/96 | 3/0/97 | 53/6/41 |
| node | 27.272 (+576.95%) | 35.091 (+608.04%) | 29.849 (+675.80%) | 50.168 (+875.17%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.152 | 3.695 | 2.083 | 3.703 | — | — | — |
| v.vib | 1.367 (-36.49%) | 2.242 (-39.33%) | 1.284 (-38.37%) | 2.350 (-36.55%) | 94/0/6 | 96/0/4 | 100/0/0 |
| previous.vib | 1.404 (-34.75%) | 1.741 (-52.87%) | 1.341 (-35.64%) | 2.402 (-35.13%) | 98/0/2 | 98/0/2 | 100/0/0 |
| linked.ibc | 2.925 (+35.90%) | 4.901 (+32.63%) | 2.870 (+37.75%) | 5.824 (+57.28%) | 11/0/89 | 8/0/92 | 0/0/100 |
| expo.ibc | 3.478 (+61.62%) | 4.627 (+25.21%) | 3.413 (+63.79%) | 3.680 (-0.63%) | 6/0/94 | 5/0/95 | 50/13/37 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 176.040 | 303.759 |
| v | 14.541 (-91.74%) | 14.782 (-95.13%) |
| v.no-memo | 34.255 (-80.54%) | 144.174 (-52.54%) |
| linked | 231.923 (+31.74%) | 367.683 (+21.04%) |
| node | 11.867 (-93.26%) | 23.635 (-92.22%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 25.818 | 92.908 | — |
| vCli | 10,000 | 20.010 (-22.50%) | 51.666 (-44.39%) | 98/0/2 |
| linkedMcp | 10,000 | 68.942 | 173.807 | — |
| vMcp | 10,000 | 35.993 (-47.79%) | 113.568 (-34.66%) | 99/0/1 |
| expoMiss | 100 | 6,963.824 | 8,949.182 | — |
| vMiss | 100 | 3,457.497 (-50.35%) | 6,223.701 (-30.46%) | 98/0/2 |
| expoHit | 100 | 3,421.073 | 4,826.712 | — |
| vHit | 100 | 343.042 (-89.97%) | 668.078 (-86.16%) | 98/0/2 |
| expoReplay | 100 | 3,364.374 | 5,100.541 | — |
| vReplay | 100 | 273.780 (-91.86%) | 545.656 (-89.30%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
