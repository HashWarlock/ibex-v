# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:25:53.009988+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 484/0/16 | 3/0/2 × 1, 4/0/1 × 14, 5/0/0 × 85 |
| previous.source | expo.pipeline | 4/0/1 | 5/0/0 | 4/0/1 | 4/0/1 | 402/0/98 | 2/0/3 × 2, 3/0/2 × 10, 4/0/1 × 72, 5/0/0 × 16 |
| linked.source | expo.pipeline | 0/0/5 | 1/0/4 | 0/0/5 | 0/0/5 | 67/0/433 | 0/0/5 × 51, 1/0/4 × 34, 2/0/3 × 12, 3/0/2 × 3 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 38/0/462 | 0/0/5 × 67, 1/0/4 × 28, 2/0/3 × 5 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 1/0/499 | 0/0/5 × 99, 1/0/4 × 1 |
| v.vib | expo.direct | 5/0/0 | 3/0/2 | 5/0/0 | 5/0/0 | 397/0/103 | 2/0/3 × 8, 3/0/2 × 19, 4/0/1 × 41, 5/0/0 × 32 |
| previous.vib | expo.direct | 1/0/4 | 0/0/5 | 1/0/4 | 1/0/4 | 119/0/381 | 0/0/5 × 22, 1/0/4 × 48, 2/0/3 × 20, 3/0/2 × 9, 4/0/1 × 1 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 48/0/452 | 0/0/5 × 62, 1/0/4 × 28, 2/0/3 × 10 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 1/3/1 | 28/0/472 | 0/0/5 × 74, 1/0/4 × 24, 2/0/3 × 2 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.541 | 5.535 | 3.376 | 5.545 | — | — | — |
| v.source | 1.647 (-53.50%) | 3.767 (-31.94%) | 1.536 (-54.50%) | 2.355 (-57.52%) | 93/0/7 | 95/0/5 | 100/0/0 |
| previous.source | 2.111 (-40.39%) | 3.467 (-37.36%) | 2.037 (-39.67%) | 4.129 (-25.54%) | 96/0/4 | 95/0/5 | 100/0/0 |
| linked.source | 4.634 (+30.87%) | 8.676 (+56.76%) | 4.527 (+34.10%) | 6.160 (+11.10%) | 13/0/87 | 10/0/90 | 0/0/100 |
| expo.source | 5.542 (+56.50%) | 11.069 (+99.99%) | 5.425 (+60.70%) | 5.492 (-0.95%) | 5/0/95 | 3/0/97 | 69/3/28 |
| node | 27.983 (+690.17%) | 42.150 (+661.57%) | 28.131 (+733.37%) | 42.289 (+662.66%) | 1/0/99 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.671 | 2.118 | 1.573 | 3.887 | — | — | — |
| v.vib | 1.429 (-14.48%) | 3.231 (+52.61%) | 1.373 (-12.72%) | 2.205 (-43.27%) | 68/0/32 | 67/0/33 | 100/0/0 |
| previous.vib | 2.025 (+21.19%) | 3.472 (+63.95%) | 1.923 (+22.26%) | 3.943 (+1.46%) | 15/0/85 | 15/1/84 | 29/2/69 |
| linked.ibc | 2.381 (+42.49%) | 3.542 (+67.26%) | 2.305 (+46.58%) | 5.910 (+52.06%) | 2/0/98 | 2/0/98 | 0/0/100 |
| expo.ibc | 3.107 (+85.90%) | 4.532 (+114.04%) | 3.072 (+95.36%) | 3.887 (+0.00%) | 0/0/100 | 0/0/100 | 41/10/49 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.555 | 6.369 | 3.333 | 5.551 | — | — | — |
| v.source | 1.584 (-55.45%) | 3.224 (-49.38%) | 1.516 (-54.49%) | 2.576 (-53.59%) | 98/0/2 | 96/0/4 | 100/0/0 |
| previous.source | 2.167 (-39.04%) | 4.220 (-33.75%) | 2.054 (-38.36%) | 4.082 (-26.46%) | 91/0/9 | 91/0/9 | 100/0/0 |
| linked.source | 4.882 (+37.31%) | 7.790 (+22.32%) | 4.817 (+44.55%) | 6.158 (+10.94%) | 11/0/89 | 6/0/94 | 0/0/100 |
| expo.source | 5.503 (+54.79%) | 8.823 (+38.53%) | 5.452 (+63.62%) | 5.492 (-1.06%) | 6/0/94 | 5/0/95 | 67/6/27 |
| node | 29.203 (+721.41%) | 45.630 (+616.47%) | 29.832 (+795.18%) | 44.566 (+702.89%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.726 | 3.424 | 1.620 | 3.887 | — | — | — |
| v.vib | 1.535 (-11.08%) | 3.482 (+1.71%) | 1.464 (-9.63%) | 2.301 (-40.80%) | 66/0/34 | 67/0/33 | 100/0/0 |
| previous.vib | 2.086 (+20.83%) | 4.204 (+22.78%) | 1.992 (+22.96%) | 3.949 (+1.61%) | 23/0/77 | 21/0/79 | 34/2/64 |
| linked.ibc | 2.453 (+42.11%) | 4.257 (+24.33%) | 2.349 (+45.03%) | 5.904 (+51.91%) | 13/0/87 | 11/0/89 | 0/0/100 |
| expo.ibc | 3.308 (+91.64%) | 10.684 (+212.06%) | 3.240 (+100.03%) | 3.887 (+0.00%) | 5/0/95 | 3/0/97 | 42/11/47 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.946 | 6.992 | 3.773 | 5.523 | — | — | — |
| v.source | 1.651 (-58.16%) | 3.052 (-56.35%) | 1.579 (-58.17%) | 2.412 (-56.33%) | 96/0/4 | 96/0/4 | 100/0/0 |
| previous.source | 2.890 (-26.77%) | 3.868 (-44.67%) | 2.784 (-26.21%) | 3.967 (-28.18%) | 97/0/3 | 93/0/7 | 100/0/0 |
| linked.source | 5.256 (+33.17%) | 7.348 (+5.10%) | 5.143 (+36.29%) | 6.156 (+11.46%) | 14/0/86 | 9/0/91 | 0/0/100 |
| expo.source | 6.055 (+53.44%) | 10.767 (+54.00%) | 5.947 (+57.61%) | 5.486 (-0.67%) | 5/0/95 | 5/0/95 | 69/5/26 |
| node | 29.031 (+635.63%) | 52.051 (+644.47%) | 30.875 (+718.22%) | 50.039 (+805.94%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.246 | 4.599 | 2.148 | 3.934 | — | — | — |
| v.vib | 1.651 (-26.50%) | 2.492 (-45.81%) | 1.567 (-27.05%) | 2.207 (-43.89%) | 89/0/11 | 90/0/10 | 100/0/0 |
| previous.vib | 2.711 (+20.70%) | 8.671 (+88.55%) | 2.634 (+22.60%) | 3.906 (-0.70%) | 20/0/80 | 18/0/82 | 50/1/49 |
| linked.ibc | 3.108 (+38.38%) | 7.088 (+54.11%) | 3.018 (+40.50%) | 5.912 (+50.30%) | 13/0/87 | 12/0/88 | 0/0/100 |
| expo.ibc | 3.905 (+73.85%) | 6.144 (+33.58%) | 3.825 (+78.05%) | 3.920 (-0.35%) | 10/0/90 | 10/0/90 | 50/9/41 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.852 | 9.256 | 3.632 | 5.637 | — | — | — |
| v.source | 1.594 (-58.61%) | 2.717 (-70.65%) | 1.520 (-58.16%) | 2.605 (-53.78%) | 100/0/0 | 100/0/0 | 100/0/0 |
| previous.source | 4.653 (+20.80%) | 9.045 (-2.28%) | 4.482 (+23.39%) | 5.707 (+1.25%) | 20/0/80 | 18/0/82 | 26/0/74 |
| linked.source | 5.206 (+35.15%) | 8.594 (-7.15%) | 5.120 (+40.94%) | 6.250 (+10.88%) | 16/0/84 | 15/0/85 | 0/0/100 |
| expo.source | 5.884 (+52.76%) | 11.404 (+23.21%) | 5.848 (+60.99%) | 5.619 (-0.31%) | 13/0/87 | 10/0/90 | 60/5/35 |
| node | 28.472 (+639.22%) | 42.193 (+355.86%) | 28.750 (+691.45%) | 44.752 (+693.94%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.894 | 3.892 | 1.830 | 4.121 | — | — | — |
| v.vib | 1.547 (-18.30%) | 3.465 (-10.98%) | 1.478 (-19.21%) | 2.551 (-38.10%) | 84/0/16 | 84/0/16 | 100/0/0 |
| previous.vib | 4.497 (+137.40%) | 8.875 (+128.03%) | 4.399 (+140.41%) | 5.676 (+37.73%) | 2/0/98 | 2/0/98 | 0/0/100 |
| linked.ibc | 2.845 (+50.19%) | 5.133 (+31.87%) | 2.716 (+48.42%) | 6.141 (+49.00%) | 11/0/89 | 11/0/89 | 0/0/100 |
| expo.ibc | 3.513 (+85.47%) | 5.757 (+47.91%) | 3.447 (+88.36%) | 4.121 (+0.00%) | 7/0/93 | 6/0/94 | 45/5/50 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.092 | 6.732 | 3.911 | 5.516 | — | — | — |
| v.source | 1.644 (-59.82%) | 2.752 (-59.12%) | 1.581 (-59.58%) | 2.582 (-53.19%) | 97/0/3 | 97/0/3 | 100/0/0 |
| previous.source | 2.237 (-45.34%) | 3.793 (-43.66%) | 2.112 (-45.99%) | 4.133 (-25.07%) | 98/0/2 | 98/0/2 | 100/0/0 |
| linked.source | 5.334 (+30.36%) | 8.506 (+26.35%) | 5.261 (+34.51%) | 6.160 (+11.69%) | 13/0/87 | 11/0/89 | 0/0/100 |
| expo.source | 5.934 (+45.03%) | 8.398 (+24.74%) | 5.878 (+50.29%) | 5.500 (-0.28%) | 9/0/91 | 6/0/94 | 55/1/44 |
| node | 29.933 (+631.53%) | 58.865 (+774.40%) | 33.031 (+744.55%) | 50.195 (+810.06%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.271 | 3.774 | 2.183 | 3.910 | — | — | — |
| v.vib | 1.521 (-33.03%) | 3.602 (-4.55%) | 1.455 (-33.35%) | 2.301 (-41.16%) | 90/0/10 | 91/0/9 | 100/0/0 |
| previous.vib | 2.109 (-7.15%) | 3.842 (+1.81%) | 2.046 (-6.28%) | 3.945 (+0.90%) | 59/0/41 | 60/0/40 | 41/3/56 |
| linked.ibc | 3.124 (+37.55%) | 6.002 (+59.03%) | 3.051 (+39.78%) | 5.957 (+52.35%) | 9/0/91 | 8/0/92 | 0/0/100 |
| expo.ibc | 3.848 (+69.41%) | 7.230 (+91.59%) | 3.738 (+71.23%) | 3.918 (+0.20%) | 6/0/94 | 5/0/95 | 49/8/43 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 176.982 | 461.572 |
| v | 15.122 (-91.46%) | 83.092 (-82.00%) |
| v.no-memo | 75.116 (-57.56%) | 126.808 (-72.53%) |
| linked | 241.166 (+36.27%) | 455.022 (-1.42%) |
| node | 20.355 (-88.50%) | 42.623 (-90.77%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 25.027 | 91.605 | — |
| vCli | 10,000 | 23.384 (-6.56%) | 59.037 (-35.55%) | 55/0/45 |
| linkedMcp | 10,000 | 98.045 | 232.674 | — |
| vMcp | 10,000 | 54.085 (-44.84%) | 129.361 (-44.40%) | 100/0/0 |
| expoMiss | 100 | 7,057.926 | 8,751.340 | — |
| vMiss | 100 | 3,841.981 (-45.57%) | 4,978.448 (-43.11%) | 99/0/1 |
| expoHit | 100 | 3,532.272 | 4,511.607 | — |
| vHit | 100 | 408.709 (-88.43%) | 768.416 (-82.97%) | 99/0/1 |
| expoReplay | 100 | 3,536.222 | 4,844.675 | — |
| vReplay | 100 | 371.526 (-89.49%) | 751.170 (-84.49%) | 99/0/1 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
