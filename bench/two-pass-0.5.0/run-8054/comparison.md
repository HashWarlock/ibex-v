# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:17:39.676388+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 490/0/10 | 3/0/2 × 2, 4/0/1 × 6, 5/0/0 × 92 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 404/0/96 | 3/0/2 × 12, 4/0/1 × 72, 5/0/0 × 16 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 46/0/454 | 0/0/5 × 67, 1/0/4 × 23, 2/0/3 × 7, 3/0/2 × 3 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 24/0/476 | 0/0/5 × 80, 1/0/4 × 16, 2/0/3 × 4 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 402/0/98 | 2/0/3 × 4, 3/0/2 × 22, 4/0/1 × 42, 5/0/0 × 32 |
| previous.vib | expo.direct | 1/0/4 | 1/0/4 | 1/0/4 | 0/0/5 | 116/0/384 | 0/0/5 × 26, 1/0/4 × 39, 2/0/3 × 28, 3/0/2 × 7 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 41/0/459 | 0/0/5 × 68, 1/0/4 × 25, 2/0/3 × 5, 3/0/2 × 2 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 1/2/2 | 9/0/491 | 0/0/5 × 91, 1/0/4 × 9 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.208 | 4.315 | 3.050 | 5.545 | — | — | — |
| v.source | 1.514 (-52.81%) | 2.196 (-49.09%) | 1.443 (-52.69%) | 2.355 (-57.52%) | 99/0/1 | 100/0/0 | 100/0/0 |
| previous.source | 1.987 (-38.05%) | 3.020 (-30.02%) | 1.911 (-37.33%) | 4.176 (-24.69%) | 98/0/2 | 97/0/3 | 100/0/0 |
| linked.source | 4.374 (+36.37%) | 7.784 (+80.40%) | 4.330 (+41.95%) | 6.160 (+11.10%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.source | 5.120 (+59.60%) | 7.313 (+69.47%) | 5.085 (+66.72%) | 5.492 (-0.95%) | 2/0/98 | 1/0/99 | 74/1/25 |
| node | 26.684 (+731.88%) | 40.337 (+834.84%) | 26.861 (+780.69%) | 42.289 (+662.66%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.560 | 2.546 | 1.490 | 3.887 | — | — | — |
| v.vib | 1.486 (-4.72%) | 2.977 (+16.95%) | 1.375 (-7.72%) | 2.211 (-43.12%) | 64/0/36 | 66/0/34 | 100/0/0 |
| previous.vib | 1.906 (+22.15%) | 3.483 (+36.83%) | 1.827 (+22.58%) | 3.996 (+2.81%) | 14/0/86 | 14/0/86 | 14/0/86 |
| linked.ibc | 2.260 (+44.84%) | 3.248 (+27.60%) | 2.207 (+48.09%) | 5.957 (+53.27%) | 6/0/94 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.075 (+97.14%) | 6.700 (+163.21%) | 3.030 (+103.36%) | 3.910 (+0.60%) | 1/0/99 | 0/0/100 | 36/14/50 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.366 | 4.500 | 3.208 | 5.535 | — | — | — |
| v.source | 1.602 (-52.40%) | 2.536 (-43.64%) | 1.516 (-52.74%) | 2.580 (-53.39%) | 97/0/3 | 96/0/4 | 100/0/0 |
| previous.source | 2.033 (-39.60%) | 3.290 (-26.89%) | 1.944 (-39.42%) | 4.170 (-24.66%) | 93/0/7 | 95/0/5 | 100/0/0 |
| linked.source | 4.592 (+36.45%) | 6.466 (+43.70%) | 4.492 (+40.02%) | 6.160 (+11.29%) | 5/0/95 | 3/0/97 | 0/0/100 |
| expo.source | 5.209 (+54.76%) | 7.502 (+66.71%) | 5.171 (+61.21%) | 5.488 (-0.85%) | 2/0/98 | 2/0/98 | 67/5/28 |
| node | 26.962 (+701.12%) | 38.849 (+763.30%) | 27.586 (+759.91%) | 44.566 (+705.15%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.610 | 2.974 | 1.522 | 3.887 | — | — | — |
| v.vib | 1.438 (-10.70%) | 2.707 (-8.97%) | 1.365 (-10.35%) | 2.297 (-40.90%) | 69/0/31 | 69/0/31 | 100/0/0 |
| previous.vib | 1.897 (+17.79%) | 3.332 (+12.02%) | 1.829 (+20.17%) | 3.994 (+2.76%) | 20/0/80 | 17/0/83 | 13/0/87 |
| linked.ibc | 2.444 (+51.74%) | 4.562 (+53.38%) | 2.380 (+56.34%) | 5.902 (+51.86%) | 10/0/90 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.077 (+91.04%) | 4.567 (+53.56%) | 3.021 (+98.46%) | 3.887 (+0.00%) | 2/0/98 | 2/0/98 | 49/6/45 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.805 | 6.081 | 3.609 | 5.512 | — | — | — |
| v.source | 1.598 (-58.02%) | 3.005 (-50.58%) | 1.512 (-58.12%) | 2.375 (-56.91%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 2.602 (-31.63%) | 3.911 (-35.68%) | 2.499 (-30.76%) | 4.041 (-26.68%) | 96/0/4 | 95/0/5 | 100/0/0 |
| linked.source | 4.896 (+28.67%) | 6.937 (+14.08%) | 4.853 (+34.47%) | 6.160 (+11.76%) | 12/0/88 | 11/0/89 | 0/0/100 |
| expo.source | 5.533 (+45.40%) | 7.641 (+25.66%) | 5.503 (+52.48%) | 5.488 (-0.43%) | 8/0/92 | 8/0/92 | 67/5/28 |
| node | 27.174 (+614.16%) | 42.462 (+598.26%) | 28.808 (+698.21%) | 50.039 (+807.87%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.216 | 3.322 | 2.088 | 3.891 | — | — | — |
| v.vib | 1.516 (-31.58%) | 2.380 (-28.37%) | 1.452 (-30.46%) | 2.195 (-43.57%) | 92/0/8 | 91/0/9 | 100/0/0 |
| previous.vib | 2.537 (+14.46%) | 4.467 (+34.46%) | 2.485 (+18.99%) | 3.996 (+2.71%) | 19/0/81 | 16/0/84 | 16/0/84 |
| linked.ibc | 2.891 (+30.47%) | 4.211 (+26.77%) | 2.816 (+34.87%) | 5.918 (+52.11%) | 10/0/90 | 8/0/92 | 0/0/100 |
| expo.ibc | 3.692 (+66.59%) | 5.654 (+70.20%) | 3.602 (+72.51%) | 3.908 (+0.45%) | 2/0/98 | 4/0/96 | 45/5/50 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.554 | 5.789 | 3.417 | 5.637 | — | — | — |
| v.source | 1.516 (-57.33%) | 3.017 (-47.89%) | 1.449 (-57.59%) | 2.598 (-53.92%) | 99/0/1 | 98/0/2 | 100/0/0 |
| previous.source | 4.257 (+19.79%) | 5.884 (+1.64%) | 4.179 (+22.30%) | 5.754 (+2.08%) | 21/0/79 | 14/0/86 | 15/0/85 |
| linked.source | 4.792 (+34.86%) | 8.283 (+43.08%) | 4.748 (+38.95%) | 6.242 (+10.74%) | 10/0/90 | 9/0/91 | 0/0/100 |
| expo.source | 5.416 (+52.41%) | 7.642 (+32.01%) | 5.368 (+57.10%) | 5.604 (-0.59%) | 7/0/93 | 6/0/94 | 64/5/31 |
| node | 26.690 (+651.07%) | 37.918 (+555.02%) | 27.196 (+695.90%) | 44.750 (+693.90%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.868 | 2.877 | 1.763 | 4.121 | — | — | — |
| v.vib | 1.458 (-21.93%) | 2.025 (-29.62%) | 1.365 (-22.58%) | 2.559 (-37.91%) | 89/0/11 | 87/0/13 | 100/0/0 |
| previous.vib | 4.344 (+132.58%) | 10.639 (+269.82%) | 4.250 (+141.07%) | 5.746 (+39.43%) | 0/0/100 | 0/0/100 | 0/0/100 |
| linked.ibc | 2.661 (+42.50%) | 4.117 (+43.10%) | 2.558 (+45.12%) | 6.146 (+49.15%) | 7/0/93 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.292 (+76.26%) | 5.061 (+75.93%) | 3.226 (+82.98%) | 4.121 (+0.00%) | 2/0/98 | 4/0/96 | 37/15/48 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.837 | 5.926 | 3.688 | 5.539 | — | — | — |
| v.source | 1.591 (-58.53%) | 2.987 (-49.60%) | 1.513 (-58.98%) | 2.576 (-53.49%) | 96/0/4 | 96/0/4 | 100/0/0 |
| previous.source | 2.090 (-45.54%) | 3.624 (-38.85%) | 1.986 (-46.14%) | 4.189 (-24.37%) | 96/0/4 | 93/0/7 | 100/0/0 |
| linked.source | 4.988 (+29.98%) | 8.208 (+38.50%) | 4.964 (+34.58%) | 6.131 (+10.68%) | 12/0/88 | 7/0/93 | 0/0/100 |
| expo.source | 5.807 (+51.33%) | 9.777 (+64.99%) | 5.753 (+55.97%) | 5.496 (-0.78%) | 5/0/95 | 3/0/97 | 60/5/35 |
| node | 27.682 (+621.42%) | 37.731 (+536.68%) | 29.776 (+707.25%) | 50.168 (+805.71%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.183 | 3.301 | 2.115 | 3.949 | — | — | — |
| v.vib | 1.463 (-32.97%) | 3.018 (-8.57%) | 1.382 (-34.67%) | 2.318 (-41.30%) | 88/0/12 | 92/0/8 | 100/0/0 |
| previous.vib | 2.038 (-6.62%) | 2.973 (-9.95%) | 1.955 (-7.59%) | 4.002 (+1.34%) | 63/0/37 | 63/0/37 | 25/1/74 |
| linked.ibc | 2.947 (+35.00%) | 5.390 (+63.27%) | 2.857 (+35.03%) | 5.936 (+50.30%) | 8/0/92 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.582 (+64.10%) | 4.813 (+45.81%) | 3.537 (+67.17%) | 3.908 (-1.04%) | 2/0/98 | 2/0/98 | 47/8/45 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 174.909 | 317.359 |
| v | 13.750 (-92.14%) | 42.042 (-86.75%) |
| v.no-memo | 66.784 (-61.82%) | 162.441 (-48.81%) |
| linked | 248.833 (+42.26%) | 562.632 (+77.29%) |
| node | 17.396 (-90.05%) | 18.457 (-94.18%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 25.808 | 102.041 | — |
| vCli | 10,000 | 20.270 (-21.46%) | 58.166 (-43.00%) | 75/0/25 |
| linkedMcp | 10,000 | 98.315 | 176.061 | — |
| vMcp | 10,000 | 52.397 (-46.70%) | 135.170 (-23.23%) | 99/0/1 |
| expoMiss | 100 | 7,060.343 | 10,199.078 | — |
| vMiss | 100 | 4,047.348 (-42.67%) | 7,171.142 (-29.69%) | 96/0/4 |
| expoHit | 100 | 3,561.365 | 4,546.892 | — |
| vHit | 100 | 385.325 (-89.18%) | 915.904 (-79.86%) | 99/0/1 |
| expoReplay | 100 | 3,699.139 | 5,596.384 | — |
| vReplay | 100 | 322.121 (-91.29%) | 757.490 (-86.46%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
