# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:09:17.879442+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 493/0/7 | 3/0/2 × 1, 4/0/1 × 5, 5/0/0 × 94 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 400/0/100 | 2/0/3 × 3, 3/0/2 × 9, 4/0/1 × 73, 5/0/0 × 15 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 40/0/460 | 0/0/5 × 67, 1/0/4 × 26, 2/0/3 × 7 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 16/0/484 | 0/0/5 × 84, 1/0/4 × 16 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 1/0/499 | 0/0/5 × 99, 1/0/4 × 1 |
| v.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 397/0/103 | 1/0/4 × 1, 2/0/3 × 4, 3/0/2 × 25, 4/0/1 × 37, 5/0/0 × 33 |
| previous.vib | expo.direct | 1/0/4 | 1/0/4 | 1/0/4 | 0/0/5 | 111/0/389 | 0/0/5 × 23, 1/0/4 × 51, 2/0/3 × 19, 3/0/2 × 6, 4/0/1 × 1 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 35/0/465 | 0/0/5 × 71, 1/0/4 × 24, 2/0/3 × 4, 3/0/2 × 1 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 2/0/3 | 14/0/486 | 0/0/5 × 88, 1/0/4 × 10, 2/0/3 × 2 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.422 | 4.940 | 3.220 | 5.547 | — | — | — |
| v.source | 1.612 (-52.89%) | 2.142 (-56.64%) | 1.540 (-52.15%) | 2.488 (-55.14%) | 98/0/2 | 100/0/0 | 100/0/0 |
| previous.source | 2.027 (-40.77%) | 2.787 (-43.59%) | 1.944 (-39.62%) | 4.174 (-24.75%) | 97/0/3 | 95/0/5 | 100/0/0 |
| linked.source | 4.663 (+36.28%) | 6.292 (+27.37%) | 4.620 (+43.49%) | 6.203 (+11.83%) | 8/0/92 | 6/0/94 | 0/0/100 |
| expo.source | 5.459 (+59.52%) | 7.359 (+48.98%) | 5.388 (+67.37%) | 5.488 (-1.06%) | 2/0/98 | 1/0/99 | 75/1/24 |
| node | 27.533 (+704.59%) | 35.845 (+625.65%) | 27.279 (+747.31%) | 42.289 (+662.39%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.561 | 2.105 | 1.478 | 3.887 | — | — | — |
| v.vib | 1.485 (-4.90%) | 2.075 (-1.41%) | 1.396 (-5.58%) | 2.188 (-43.72%) | 62/0/38 | 67/0/33 | 100/0/0 |
| previous.vib | 1.881 (+20.44%) | 2.628 (+24.85%) | 1.805 (+22.08%) | 4.004 (+3.02%) | 14/0/86 | 12/0/88 | 13/0/87 |
| linked.ibc | 2.389 (+52.97%) | 3.557 (+69.01%) | 2.314 (+56.54%) | 5.961 (+53.37%) | 3/0/97 | 3/0/97 | 0/0/100 |
| expo.ibc | 3.107 (+98.96%) | 4.540 (+115.71%) | 3.063 (+107.20%) | 3.910 (+0.60%) | 0/0/100 | 1/0/99 | 52/8/40 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.463 | 5.136 | 3.273 | 5.547 | — | — | — |
| v.source | 1.622 (-53.17%) | 2.092 (-59.28%) | 1.548 (-52.70%) | 2.570 (-53.66%) | 99/0/1 | 98/0/2 | 100/0/0 |
| previous.source | 2.024 (-41.54%) | 2.915 (-43.24%) | 1.921 (-41.31%) | 4.180 (-24.65%) | 99/0/1 | 98/0/2 | 100/0/0 |
| linked.source | 4.817 (+39.10%) | 7.199 (+40.16%) | 4.794 (+46.47%) | 6.223 (+12.18%) | 6/0/94 | 5/0/95 | 0/0/100 |
| expo.source | 5.627 (+62.48%) | 7.714 (+50.19%) | 5.617 (+71.63%) | 5.504 (-0.77%) | 4/0/96 | 3/0/97 | 69/4/27 |
| node | 27.498 (+694.03%) | 40.398 (+686.52%) | 28.155 (+760.24%) | 44.566 (+703.45%) | 1/0/99 | 1/0/99 | 0/0/100 |
| **expo.direct** | 1.657 | 2.794 | 1.595 | 3.887 | — | — | — |
| v.vib | 1.504 (-9.24%) | 2.328 (-16.69%) | 1.438 (-9.87%) | 2.309 (-40.60%) | 66/0/34 | 69/0/31 | 100/0/0 |
| previous.vib | 2.049 (+23.65%) | 4.099 (+46.70%) | 1.982 (+24.26%) | 3.988 (+2.61%) | 14/0/86 | 14/0/86 | 18/1/81 |
| linked.ibc | 2.481 (+49.73%) | 4.135 (+47.99%) | 2.397 (+50.28%) | 5.973 (+53.67%) | 8/0/92 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.157 (+90.53%) | 4.677 (+67.39%) | 3.092 (+93.86%) | 3.889 (+0.05%) | 4/0/96 | 4/0/96 | 46/6/48 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.888 | 5.256 | 3.725 | 5.510 | — | — | — |
| v.source | 1.690 (-56.54%) | 2.736 (-47.94%) | 1.620 (-56.52%) | 2.363 (-57.11%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 2.722 (-30.00%) | 4.801 (-8.66%) | 2.653 (-28.79%) | 4.045 (-26.59%) | 89/0/11 | 91/0/9 | 100/0/0 |
| linked.source | 5.166 (+32.87%) | 7.591 (+44.43%) | 5.104 (+37.00%) | 6.223 (+12.94%) | 7/0/93 | 6/0/94 | 0/0/100 |
| expo.source | 5.962 (+53.36%) | 8.851 (+68.39%) | 5.889 (+58.07%) | 5.457 (-0.96%) | 2/0/98 | 3/0/97 | 66/1/33 |
| node | 28.680 (+637.67%) | 53.862 (+924.76%) | 30.220 (+711.15%) | 50.039 (+808.19%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.290 | 3.257 | 2.187 | 3.924 | — | — | — |
| v.vib | 1.626 (-29.00%) | 3.453 (+6.00%) | 1.552 (-29.00%) | 2.164 (-44.85%) | 91/0/9 | 93/0/7 | 100/0/0 |
| previous.vib | 2.688 (+17.36%) | 3.891 (+19.45%) | 2.586 (+18.27%) | 3.988 (+1.64%) | 21/0/79 | 18/0/82 | 24/0/76 |
| linked.ibc | 3.071 (+34.09%) | 4.185 (+28.48%) | 2.969 (+35.79%) | 5.957 (+51.82%) | 10/0/90 | 8/0/92 | 0/0/100 |
| expo.ibc | 3.826 (+67.07%) | 5.900 (+81.13%) | 3.715 (+69.91%) | 3.928 (+0.10%) | 2/0/98 | 1/0/99 | 44/10/46 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.765 | 5.761 | 3.599 | 5.637 | — | — | — |
| v.source | 1.617 (-57.05%) | 2.465 (-57.21%) | 1.513 (-57.96%) | 2.734 (-51.49%) | 100/0/0 | 100/0/0 | 100/0/0 |
| previous.source | 4.419 (+17.36%) | 5.914 (+2.64%) | 4.314 (+19.85%) | 5.754 (+2.08%) | 16/0/84 | 14/0/86 | 21/1/78 |
| linked.source | 5.149 (+36.76%) | 8.252 (+43.23%) | 5.039 (+40.01%) | 6.340 (+12.47%) | 10/0/90 | 8/0/92 | 0/0/100 |
| expo.source | 5.643 (+49.87%) | 8.620 (+49.62%) | 5.583 (+55.13%) | 5.613 (-0.42%) | 5/0/95 | 5/0/95 | 69/2/29 |
| node | 27.694 (+635.59%) | 47.269 (+720.44%) | 28.163 (+682.51%) | 44.785 (+694.53%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.902 | 3.045 | 1.836 | 4.133 | — | — | — |
| v.vib | 1.529 (-19.61%) | 2.331 (-23.46%) | 1.467 (-20.10%) | 2.668 (-35.44%) | 82/0/18 | 84/0/16 | 100/0/0 |
| previous.vib | 4.426 (+132.70%) | 5.852 (+92.17%) | 4.309 (+134.69%) | 5.742 (+38.94%) | 2/0/98 | 2/0/98 | 0/0/100 |
| linked.ibc | 2.733 (+43.67%) | 3.883 (+27.51%) | 2.652 (+44.44%) | 6.156 (+48.96%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.408 (+79.19%) | 4.464 (+46.59%) | 3.356 (+82.79%) | 4.121 (-0.28%) | 4/0/96 | 2/0/98 | 47/13/40 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.984 | 5.476 | 3.825 | 5.531 | — | — | — |
| v.source | 1.592 (-60.04%) | 2.214 (-59.57%) | 1.514 (-60.43%) | 2.570 (-53.53%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 2.093 (-47.45%) | 2.699 (-50.71%) | 2.004 (-47.60%) | 4.191 (-24.22%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 5.465 (+37.18%) | 7.990 (+45.90%) | 5.417 (+41.63%) | 6.229 (+12.61%) | 9/0/91 | 7/0/93 | 0/0/100 |
| expo.source | 6.178 (+55.08%) | 8.181 (+49.39%) | 6.130 (+60.27%) | 5.492 (-0.71%) | 3/0/97 | 4/0/96 | 69/3/28 |
| node | 27.812 (+598.11%) | 39.720 (+625.32%) | 30.564 (+699.16%) | 50.119 (+806.11%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.172 | 3.404 | 2.080 | 3.941 | — | — | — |
| v.vib | 1.592 (-26.73%) | 2.072 (-39.15%) | 1.476 (-29.03%) | 2.289 (-41.92%) | 96/0/4 | 97/0/3 | 100/0/0 |
| previous.vib | 2.084 (-4.04%) | 3.313 (-2.69%) | 1.994 (-4.13%) | 3.988 (+1.19%) | 60/0/40 | 58/0/42 | 31/1/68 |
| linked.ibc | 3.005 (+38.32%) | 3.992 (+17.27%) | 2.910 (+39.89%) | 5.947 (+50.89%) | 7/0/93 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.718 (+71.14%) | 4.598 (+35.05%) | 3.660 (+75.94%) | 3.934 (-0.20%) | 4/0/96 | 3/0/97 | 47/5/48 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 174.243 | 242.849 |
| v | 13.760 (-92.10%) | 21.151 (-91.29%) |
| v.no-memo | 112.757 (-35.29%) | 230.731 (-4.99%) |
| linked | 236.349 (+35.64%) | 367.853 (+51.47%) |
| node | 11.838 (-93.21%) | 16.825 (-93.07%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 24.206 | 90.393 | — |
| vCli | 10,000 | 20.325 (-16.03%) | 70.294 (-22.24%) | 68/0/32 |
| linkedMcp | 10,000 | 87.129 | 178.774 | — |
| vMcp | 10,000 | 77.885 (-10.61%) | 202.079 (+13.04%) | 75/0/25 |
| expoMiss | 100 | 7,200.849 | 12,323.431 | — |
| vMiss | 100 | 4,008.353 (-44.33%) | 5,746.402 (-53.37%) | 100/0/0 |
| expoHit | 100 | 3,643.529 | 6,896.882 | — |
| vHit | 100 | 393.126 (-89.21%) | 796.818 (-88.45%) | 100/0/0 |
| expoReplay | 100 | 3,659.780 | 6,237.468 | — |
| vReplay | 100 | 330.654 (-90.97%) | 807.584 (-87.05%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
