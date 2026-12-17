# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:26:43.560842+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 489/0/11 | 4/0/1 × 11, 5/0/0 × 89 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 405/0/95 | 3/0/2 × 13, 4/0/1 × 69, 5/0/0 × 18 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 49/0/451 | 0/0/5 × 60, 1/0/4 × 34, 2/0/3 × 4, 3/0/2 × 1, 4/0/1 × 1 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 24/0/476 | 0/0/5 × 81, 1/0/4 × 15, 2/0/3 × 3, 3/0/2 × 1 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 3/0/2 | 5/0/0 | 5/0/0 | 404/0/96 | 2/0/3 × 4, 3/0/2 × 25, 4/0/1 × 34, 5/0/0 × 37 |
| previous.vib | expo.direct | 1/0/4 | 3/0/2 | 1/0/4 | 1/0/4 | 130/0/370 | 0/0/5 × 18, 1/0/4 × 44, 2/0/3 × 28, 3/0/2 × 10 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 38/0/462 | 0/0/5 × 71, 1/0/4 × 22, 2/0/3 × 5, 3/0/2 × 2 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 2/1/2 | 15/0/485 | 0/0/5 × 88, 1/0/4 × 10, 2/0/3 × 1, 3/0/2 × 1 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.442 | 5.494 | 3.270 | 5.551 | — | — | — |
| v.source | 1.591 (-53.80%) | 2.186 (-60.20%) | 1.522 (-53.44%) | 2.336 (-57.92%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 2.169 (-37.00%) | 3.462 (-36.99%) | 2.102 (-35.73%) | 4.129 (-25.62%) | 94/0/6 | 95/0/5 | 100/0/0 |
| linked.source | 4.717 (+37.03%) | 7.195 (+30.97%) | 4.681 (+43.17%) | 6.160 (+10.98%) | 9/0/91 | 7/0/93 | 0/0/100 |
| expo.source | 5.431 (+57.77%) | 8.463 (+54.04%) | 5.410 (+65.43%) | 5.494 (-1.02%) | 6/0/94 | 3/0/97 | 71/6/23 |
| node | 28.745 (+734.99%) | 43.024 (+683.13%) | 28.951 (+785.34%) | 42.289 (+661.86%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.713 | 3.079 | 1.636 | 3.889 | — | — | — |
| v.vib | 1.508 (-11.98%) | 2.355 (-23.52%) | 1.429 (-12.65%) | 2.209 (-43.19%) | 67/0/33 | 66/0/34 | 100/0/0 |
| previous.vib | 1.965 (+14.74%) | 2.980 (-3.22%) | 1.883 (+15.07%) | 3.951 (+1.61%) | 20/0/80 | 17/0/83 | 34/1/65 |
| linked.ibc | 2.513 (+46.73%) | 3.599 (+16.88%) | 2.411 (+47.37%) | 5.898 (+51.68%) | 7/0/93 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.257 (+90.12%) | 4.934 (+60.25%) | 3.162 (+93.25%) | 3.887 (-0.05%) | 5/0/95 | 5/0/95 | 52/7/41 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.628 | 5.253 | 3.485 | 5.521 | — | — | — |
| v.source | 1.592 (-56.10%) | 3.225 (-38.61%) | 1.508 (-56.72%) | 2.586 (-53.17%) | 96/0/4 | 98/0/2 | 100/0/0 |
| previous.source | 2.139 (-41.04%) | 3.208 (-38.93%) | 2.031 (-41.71%) | 4.160 (-24.66%) | 98/0/2 | 98/0/2 | 100/0/0 |
| linked.source | 4.860 (+33.97%) | 6.897 (+31.29%) | 4.827 (+38.54%) | 6.160 (+11.57%) | 3/0/97 | 1/0/99 | 0/0/100 |
| expo.source | 5.836 (+60.86%) | 8.113 (+54.44%) | 5.704 (+63.70%) | 5.496 (-0.46%) | 2/0/98 | 1/0/99 | 63/3/34 |
| node | 28.832 (+694.72%) | 39.513 (+652.23%) | 29.524 (+747.31%) | 44.566 (+707.15%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.718 | 2.311 | 1.612 | 3.887 | — | — | — |
| v.vib | 1.548 (-9.86%) | 2.540 (+9.87%) | 1.472 (-8.68%) | 2.316 (-40.40%) | 68/0/32 | 65/0/35 | 100/0/0 |
| previous.vib | 2.048 (+19.21%) | 3.379 (+46.19%) | 1.992 (+23.54%) | 3.910 (+0.60%) | 18/0/82 | 21/0/79 | 39/4/57 |
| linked.ibc | 2.643 (+53.90%) | 4.477 (+93.69%) | 2.537 (+57.38%) | 5.912 (+52.11%) | 3/0/97 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.270 (+90.37%) | 4.718 (+104.11%) | 3.193 (+98.11%) | 3.887 (+0.00%) | 1/0/99 | 1/0/99 | 47/12/41 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.057 | 6.351 | 3.833 | 5.504 | — | — | — |
| v.source | 1.706 (-57.96%) | 2.988 (-52.96%) | 1.625 (-57.61%) | 2.375 (-56.85%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 2.772 (-31.66%) | 3.998 (-37.06%) | 2.697 (-29.65%) | 4.004 (-27.25%) | 95/0/5 | 92/0/8 | 100/0/0 |
| linked.source | 5.386 (+32.75%) | 7.159 (+12.72%) | 5.288 (+37.94%) | 6.160 (+11.92%) | 15/0/85 | 10/0/90 | 0/0/100 |
| expo.source | 6.011 (+48.16%) | 10.002 (+57.48%) | 5.877 (+53.29%) | 5.465 (-0.71%) | 4/0/96 | 4/0/96 | 65/4/31 |
| node | 29.684 (+631.68%) | 47.960 (+655.10%) | 31.918 (+732.59%) | 50.039 (+809.16%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.375 | 4.144 | 2.285 | 3.887 | — | — | — |
| v.vib | 1.658 (-30.19%) | 2.494 (-39.81%) | 1.562 (-31.64%) | 2.203 (-43.32%) | 93/0/7 | 93/0/7 | 100/0/0 |
| previous.vib | 2.737 (+15.25%) | 3.873 (-6.54%) | 2.671 (+16.89%) | 3.902 (+0.40%) | 26/0/74 | 22/0/78 | 45/4/51 |
| linked.ibc | 3.173 (+33.60%) | 5.687 (+37.24%) | 3.089 (+35.19%) | 5.902 (+51.86%) | 13/0/87 | 13/0/87 | 0/0/100 |
| expo.ibc | 3.957 (+66.60%) | 6.973 (+68.27%) | 3.860 (+68.91%) | 3.926 (+1.01%) | 4/0/96 | 2/0/98 | 31/11/58 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.860 | 6.133 | 3.691 | 5.637 | — | — | — |
| v.source | 1.651 (-57.23%) | 3.257 (-46.89%) | 1.572 (-57.41%) | 2.609 (-53.71%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 4.604 (+19.27%) | 6.811 (+11.06%) | 4.513 (+22.26%) | 5.754 (+2.08%) | 22/0/78 | 15/0/85 | 29/0/71 |
| linked.source | 5.240 (+35.75%) | 8.552 (+39.45%) | 5.162 (+39.87%) | 6.270 (+11.23%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.source | 5.848 (+51.50%) | 9.035 (+47.33%) | 5.811 (+57.45%) | 5.600 (-0.66%) | 8/0/92 | 6/0/94 | 62/3/35 |
| node | 29.529 (+665.01%) | 42.341 (+590.41%) | 30.189 (+717.91%) | 44.785 (+694.53%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.947 | 2.814 | 1.877 | 4.121 | — | — | — |
| v.vib | 1.605 (-17.58%) | 3.133 (+11.32%) | 1.498 (-20.20%) | 2.551 (-38.10%) | 79/0/21 | 84/0/16 | 100/0/0 |
| previous.vib | 4.715 (+142.14%) | 7.588 (+169.66%) | 4.590 (+144.58%) | 5.660 (+37.35%) | 4/0/96 | 3/0/97 | 0/0/100 |
| linked.ibc | 2.871 (+47.42%) | 4.551 (+61.74%) | 2.800 (+49.24%) | 6.131 (+48.77%) | 6/0/94 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.593 (+84.53%) | 5.555 (+97.40%) | 3.536 (+88.44%) | 4.105 (-0.38%) | 2/0/98 | 2/0/98 | 47/9/44 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.215 | 6.864 | 4.043 | 5.514 | — | — | — |
| v.source | 1.718 (-59.25%) | 3.035 (-55.79%) | 1.631 (-59.68%) | 2.586 (-53.10%) | 98/0/2 | 96/0/4 | 100/0/0 |
| previous.source | 2.232 (-47.05%) | 3.380 (-50.75%) | 2.153 (-46.75%) | 4.129 (-25.12%) | 96/0/4 | 95/0/5 | 100/0/0 |
| linked.source | 5.460 (+29.52%) | 9.114 (+32.78%) | 5.382 (+33.10%) | 6.160 (+11.73%) | 15/0/85 | 10/0/90 | 0/0/100 |
| expo.source | 6.223 (+47.63%) | 12.420 (+80.94%) | 6.152 (+52.13%) | 5.500 (-0.25%) | 4/0/96 | 5/0/95 | 55/9/36 |
| node | 29.652 (+603.44%) | 40.981 (+497.04%) | 31.959 (+690.37%) | 50.168 (+809.88%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.315 | 3.469 | 2.215 | 3.938 | — | — | — |
| v.vib | 1.559 (-32.66%) | 2.279 (-34.31%) | 1.450 (-34.51%) | 2.309 (-41.37%) | 97/0/3 | 97/0/3 | 100/0/0 |
| previous.vib | 2.182 (-5.75%) | 3.358 (-3.19%) | 2.091 (-5.62%) | 3.904 (-0.84%) | 62/0/38 | 61/0/39 | 48/1/51 |
| linked.ibc | 3.115 (+34.58%) | 4.348 (+25.35%) | 3.045 (+37.47%) | 5.900 (+49.85%) | 9/0/91 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.885 (+67.84%) | 6.330 (+82.48%) | 3.821 (+72.53%) | 3.949 (+0.30%) | 3/0/97 | 4/0/96 | 46/5/49 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 177.017 | 422.224 |
| v | 13.721 (-92.25%) | 14.371 (-96.60%) |
| v.no-memo | 66.423 (-62.48%) | 158.454 (-62.47%) |
| linked | 232.739 (+31.48%) | 361.484 (-14.39%) |
| node | 11.873 (-93.29%) | 22.063 (-94.77%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 30.320 | 90.854 | — |
| vCli | 10,000 | 26.880 (-11.35%) | 63.574 (-30.03%) | 63/0/37 |
| linkedMcp | 10,000 | 102.145 | 276.438 | — |
| vMcp | 10,000 | 52.122 (-48.97%) | 134.138 (-51.48%) | 100/0/0 |
| expoMiss | 100 | 7,132.499 | 9,762.515 | — |
| vMiss | 100 | 4,005.032 (-43.85%) | 5,988.759 (-38.66%) | 99/0/1 |
| expoHit | 100 | 3,607.050 | 4,780.604 | — |
| vHit | 100 | 407.517 (-88.70%) | 662.479 (-86.14%) | 100/0/0 |
| expoReplay | 100 | 3,669.863 | 4,769.773 | — |
| vReplay | 100 | 353.036 (-90.38%) | 630.542 (-86.78%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
