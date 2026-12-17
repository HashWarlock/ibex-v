# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:27:33.116017+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 490/0/10 | 4/0/1 × 10, 5/0/0 × 90 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 391/0/109 | 2/0/3 × 3, 3/0/2 × 18, 4/0/1 × 64, 5/0/0 × 15 |
| linked.source | expo.pipeline | 0/0/5 | 1/0/4 | 0/0/5 | 0/0/5 | 58/0/442 | 0/0/5 × 55, 1/0/4 × 34, 2/0/3 × 9, 3/0/2 × 2 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 32/0/468 | 0/0/5 × 72, 1/0/4 × 24, 2/0/3 × 4 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 406/0/94 | 1/0/4 × 1, 2/0/3 × 4, 3/0/2 × 15, 4/0/1 × 48, 5/0/0 × 32 |
| previous.vib | expo.direct | 1/0/4 | 2/0/3 | 1/0/4 | 0/0/5 | 140/0/360 | 0/0/5 × 14, 1/0/4 × 44, 2/0/3 × 30, 3/0/2 × 12 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 42/0/458 | 0/0/5 × 66, 1/0/4 × 27, 2/0/3 × 6, 3/0/2 × 1 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 1/1/3 | 22/0/478 | 0/0/5 × 82, 1/0/4 × 15, 2/0/3 × 2, 3/0/2 × 1 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.509 | 5.287 | 3.297 | 5.551 | — | — | — |
| v.source | 1.596 (-54.51%) | 2.858 (-45.93%) | 1.513 (-54.12%) | 2.355 (-57.57%) | 99/0/1 | 98/0/2 | 100/0/0 |
| previous.source | 2.078 (-40.76%) | 4.051 (-23.38%) | 2.004 (-39.23%) | 4.092 (-26.28%) | 89/0/11 | 90/0/10 | 100/0/0 |
| linked.source | 4.546 (+29.55%) | 6.600 (+24.83%) | 4.486 (+36.03%) | 6.160 (+10.98%) | 14/0/86 | 10/0/90 | 0/0/100 |
| expo.source | 5.298 (+50.98%) | 7.320 (+38.44%) | 5.268 (+59.74%) | 5.488 (-1.13%) | 4/0/96 | 4/0/96 | 73/4/23 |
| node | 27.341 (+679.24%) | 40.102 (+658.51%) | 27.555 (+735.65%) | 42.289 (+661.86%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.645 | 2.726 | 1.556 | 3.887 | — | — | — |
| v.vib | 1.450 (-11.83%) | 2.331 (-14.50%) | 1.376 (-11.60%) | 2.199 (-43.42%) | 76/0/24 | 72/2/26 | 100/0/0 |
| previous.vib | 1.882 (+14.39%) | 2.937 (+7.73%) | 1.794 (+15.26%) | 3.949 (+1.61%) | 27/0/73 | 21/1/78 | 35/2/63 |
| linked.ibc | 2.473 (+50.35%) | 5.077 (+86.24%) | 2.372 (+52.39%) | 5.906 (+51.96%) | 9/0/91 | 8/0/92 | 0/0/100 |
| expo.ibc | 3.142 (+91.00%) | 4.495 (+64.89%) | 3.078 (+97.72%) | 3.891 (+0.10%) | 4/0/96 | 3/0/97 | 38/14/48 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.468 | 5.495 | 3.296 | 5.549 | — | — | — |
| v.source | 1.670 (-51.83%) | 2.286 (-58.39%) | 1.576 (-52.18%) | 2.582 (-53.47%) | 100/0/0 | 97/0/3 | 100/0/0 |
| previous.source | 2.120 (-38.86%) | 3.563 (-35.17%) | 2.042 (-38.04%) | 4.123 (-25.70%) | 92/0/8 | 91/0/9 | 100/0/0 |
| linked.source | 4.786 (+38.01%) | 6.853 (+24.70%) | 4.758 (+44.39%) | 6.160 (+11.02%) | 8/0/92 | 9/0/91 | 0/0/100 |
| expo.source | 5.539 (+59.72%) | 8.802 (+60.18%) | 5.494 (+66.71%) | 5.500 (-0.88%) | 5/0/95 | 3/0/97 | 69/5/26 |
| node | 28.433 (+719.83%) | 36.258 (+559.80%) | 29.164 (+784.96%) | 44.566 (+703.17%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.661 | 3.732 | 1.585 | 3.887 | — | — | — |
| v.vib | 1.542 (-7.18%) | 3.292 (-11.79%) | 1.442 (-9.08%) | 2.309 (-40.60%) | 62/0/38 | 63/0/37 | 100/0/0 |
| previous.vib | 2.054 (+23.63%) | 3.420 (-8.37%) | 1.956 (+23.37%) | 3.949 (+1.61%) | 26/0/74 | 25/0/75 | 29/1/70 |
| linked.ibc | 2.487 (+49.67%) | 5.781 (+54.90%) | 2.404 (+51.62%) | 5.898 (+51.76%) | 10/0/90 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.213 (+93.36%) | 4.775 (+27.95%) | 3.139 (+97.98%) | 3.887 (+0.00%) | 6/0/94 | 7/0/93 | 40/12/48 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.958 | 7.731 | 3.784 | 5.512 | — | — | — |
| v.source | 1.643 (-58.47%) | 4.288 (-44.54%) | 1.567 (-58.60%) | 2.414 (-56.20%) | 94/0/6 | 96/0/4 | 100/0/0 |
| previous.source | 2.825 (-28.62%) | 4.189 (-45.82%) | 2.759 (-27.09%) | 3.998 (-27.46%) | 96/0/4 | 94/0/6 | 100/0/0 |
| linked.source | 5.120 (+29.37%) | 7.460 (-3.51%) | 5.096 (+34.68%) | 6.164 (+11.84%) | 17/0/83 | 13/0/87 | 0/0/100 |
| expo.source | 5.813 (+46.87%) | 8.793 (+13.73%) | 5.762 (+52.29%) | 5.457 (-0.99%) | 13/0/87 | 9/0/91 | 62/2/36 |
| node | 28.323 (+615.66%) | 41.405 (+435.54%) | 30.218 (+698.67%) | 50.039 (+807.87%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.279 | 2.973 | 2.184 | 3.910 | — | — | — |
| v.vib | 1.623 (-28.76%) | 2.922 (-1.71%) | 1.504 (-31.15%) | 2.203 (-43.66%) | 94/0/6 | 93/0/7 | 100/0/0 |
| previous.vib | 2.688 (+17.95%) | 4.385 (+47.47%) | 2.605 (+19.25%) | 3.945 (+0.90%) | 17/0/83 | 18/0/82 | 45/2/53 |
| linked.ibc | 3.082 (+35.26%) | 4.704 (+58.22%) | 2.992 (+36.96%) | 5.898 (+50.85%) | 5/0/95 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.759 (+64.95%) | 5.937 (+99.69%) | 3.687 (+68.76%) | 3.916 (+0.15%) | 1/0/99 | 2/0/98 | 44/8/48 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.734 | 6.089 | 3.606 | 5.650 | — | — | — |
| v.source | 1.610 (-56.88%) | 2.537 (-58.34%) | 1.502 (-58.36%) | 2.600 (-53.99%) | 98/0/2 | 99/0/1 | 100/0/0 |
| previous.source | 4.599 (+23.15%) | 8.786 (+44.29%) | 4.474 (+24.09%) | 5.676 (+0.45%) | 17/0/83 | 14/0/86 | 32/2/66 |
| linked.source | 4.998 (+33.84%) | 7.762 (+27.47%) | 4.947 (+37.19%) | 6.258 (+10.75%) | 11/0/89 | 9/0/91 | 0/0/100 |
| expo.source | 5.729 (+53.40%) | 9.299 (+52.70%) | 5.644 (+56.55%) | 5.604 (-0.83%) | 7/0/93 | 4/0/96 | 66/4/30 |
| node | 28.095 (+652.34%) | 41.948 (+588.89%) | 28.698 (+695.95%) | 44.754 (+692.05%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.899 | 3.847 | 1.835 | 4.094 | — | — | — |
| v.vib | 1.563 (-17.69%) | 3.916 (+1.78%) | 1.504 (-18.07%) | 2.547 (-37.79%) | 83/0/17 | 83/0/17 | 100/0/0 |
| previous.vib | 4.569 (+140.61%) | 9.020 (+134.45%) | 4.487 (+144.55%) | 5.658 (+38.22%) | 4/0/96 | 4/0/96 | 0/0/100 |
| linked.ibc | 2.806 (+47.77%) | 4.381 (+13.88%) | 2.692 (+46.68%) | 6.137 (+49.90%) | 7/0/93 | 10/0/90 | 0/0/100 |
| expo.ibc | 3.449 (+81.62%) | 6.566 (+70.68%) | 3.378 (+84.09%) | 4.121 (+0.67%) | 4/0/96 | 4/0/96 | 40/10/50 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.093 | 5.718 | 3.877 | 5.549 | — | — | — |
| v.source | 1.614 (-60.57%) | 2.202 (-61.49%) | 1.530 (-60.53%) | 2.578 (-53.54%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 2.180 (-46.73%) | 3.531 (-38.25%) | 2.092 (-46.03%) | 4.129 (-25.59%) | 97/0/3 | 97/0/3 | 100/0/0 |
| linked.source | 5.349 (+30.69%) | 8.087 (+41.43%) | 5.280 (+36.17%) | 6.160 (+11.02%) | 8/0/92 | 5/0/95 | 0/0/100 |
| expo.source | 6.206 (+51.62%) | 8.662 (+51.49%) | 6.086 (+56.96%) | 5.500 (-0.88%) | 3/0/97 | 2/0/98 | 70/3/27 |
| node | 28.976 (+607.96%) | 42.748 (+647.65%) | 31.518 (+712.86%) | 50.119 (+803.24%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.203 | 4.596 | 2.122 | 3.938 | — | — | — |
| v.vib | 1.527 (-30.70%) | 2.808 (-38.89%) | 1.439 (-32.17%) | 2.309 (-41.37%) | 91/0/9 | 91/0/9 | 100/0/0 |
| previous.vib | 2.058 (-6.57%) | 3.338 (-27.37%) | 2.000 (-5.73%) | 3.943 (+0.15%) | 66/0/34 | 65/0/35 | 41/2/57 |
| linked.ibc | 3.058 (+38.79%) | 4.864 (+5.84%) | 2.994 (+41.15%) | 5.934 (+50.69%) | 11/0/89 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.872 (+75.75%) | 5.482 (+19.28%) | 3.801 (+79.17%) | 3.910 (-0.69%) | 7/0/93 | 5/0/95 | 48/9/43 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 174.928 | 214.046 |
| v | 14.541 (-91.69%) | 41.691 (-80.52%) |
| v.no-memo | 67.950 (-61.16%) | 93.878 (-56.14%) |
| linked | 247.325 (+41.39%) | 701.196 (+227.59%) |
| node | 20.510 (-88.28%) | 52.227 (-75.60%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 23.544 | 64.785 | — |
| vCli | 10,000 | 19.499 (-17.18%) | 44.385 (-31.49%) | 41/0/59 |
| linkedMcp | 10,000 | 83.022 | 182.289 | — |
| vMcp | 10,000 | 41.837 (-49.61%) | 105.045 (-42.37%) | 100/0/0 |
| expoMiss | 100 | 6,560.365 | 9,890.576 | — |
| vMiss | 100 | 3,473.227 (-47.06%) | 4,140.309 (-58.14%) | 99/0/1 |
| expoHit | 100 | 3,288.619 | 4,392.341 | — |
| vHit | 100 | 351.103 (-89.32%) | 670.881 (-84.73%) | 100/0/0 |
| expoReplay | 100 | 3,332.484 | 3,926.994 | — |
| vReplay | 100 | 301.400 (-90.96%) | 547.819 (-86.05%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
