# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:18:25.970865+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 4/0/1 × 6, 5/0/0 × 94 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 392/0/108 | 2/0/3 × 1, 3/0/2 × 22, 4/0/1 × 61, 5/0/0 × 16 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 58/0/442 | 0/0/5 × 55, 1/0/4 × 32, 2/0/3 × 13 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 32/0/468 | 0/0/5 × 70, 1/0/4 × 28, 2/0/3 × 2 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 390/0/110 | 2/0/3 × 6, 3/0/2 × 24, 4/0/1 × 44, 5/0/0 × 26 |
| previous.vib | expo.direct | 1/0/4 | 2/0/3 | 1/0/4 | 0/0/5 | 141/0/359 | 0/0/5 × 16, 1/0/4 × 43, 2/0/3 × 26, 3/0/2 × 14, 4/0/1 × 1 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 38/0/462 | 0/0/5 × 68, 1/0/4 × 27, 2/0/3 × 4, 3/0/2 × 1 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 4/0/1 | 15/0/485 | 0/0/5 × 88, 1/0/4 × 9, 2/0/3 × 3 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.546 | 6.024 | 3.345 | 5.555 | — | — | — |
| v.source | 1.585 (-55.30%) | 2.154 (-64.25%) | 1.508 (-54.90%) | 2.355 (-57.59%) | 100/0/0 | 99/0/1 | 100/0/0 |
| previous.source | 2.167 (-38.88%) | 3.585 (-40.48%) | 2.041 (-38.98%) | 4.176 (-24.82%) | 94/0/6 | 94/0/6 | 100/0/0 |
| linked.source | 4.815 (+35.79%) | 9.399 (+56.02%) | 4.785 (+43.06%) | 6.160 (+10.90%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.source | 5.463 (+54.06%) | 7.313 (+21.39%) | 5.430 (+62.33%) | 5.504 (-0.91%) | 5/0/95 | 4/0/96 | 73/2/25 |
| node | 28.291 (+697.85%) | 37.223 (+517.93%) | 28.060 (+738.86%) | 42.289 (+661.32%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.667 | 2.373 | 1.576 | 3.910 | — | — | — |
| v.vib | 1.481 (-11.13%) | 2.250 (-5.19%) | 1.414 (-10.28%) | 2.207 (-43.56%) | 66/0/34 | 66/0/34 | 100/0/0 |
| previous.vib | 1.931 (+15.87%) | 2.759 (+16.28%) | 1.859 (+17.96%) | 4.004 (+2.40%) | 28/0/72 | 24/0/76 | 23/0/77 |
| linked.ibc | 2.520 (+51.19%) | 4.069 (+71.50%) | 2.429 (+54.16%) | 5.943 (+52.00%) | 4/0/96 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.222 (+93.32%) | 4.472 (+88.46%) | 3.139 (+99.18%) | 3.887 (-0.60%) | 2/0/98 | 2/0/98 | 48/8/44 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.548 | 5.266 | 3.332 | 5.549 | — | — | — |
| v.source | 1.623 (-54.27%) | 2.348 (-55.41%) | 1.528 (-54.15%) | 2.582 (-53.47%) | 98/0/2 | 97/0/3 | 100/0/0 |
| previous.source | 2.114 (-40.43%) | 3.993 (-24.17%) | 2.033 (-38.98%) | 4.176 (-24.74%) | 93/0/7 | 96/0/4 | 100/0/0 |
| linked.source | 4.931 (+38.97%) | 7.086 (+34.57%) | 4.901 (+47.10%) | 6.109 (+10.10%) | 11/0/89 | 9/0/91 | 0/0/100 |
| expo.source | 5.771 (+62.64%) | 9.364 (+77.82%) | 5.702 (+71.17%) | 5.502 (-0.84%) | 6/0/94 | 5/0/95 | 63/8/29 |
| node | 29.298 (+725.71%) | 51.681 (+881.44%) | 29.919 (+798.05%) | 44.566 (+703.17%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.706 | 2.315 | 1.617 | 3.883 | — | — | — |
| v.vib | 1.551 (-9.07%) | 2.166 (-6.43%) | 1.468 (-9.21%) | 2.316 (-40.34%) | 65/0/35 | 67/0/33 | 100/0/0 |
| previous.vib | 2.026 (+18.78%) | 3.185 (+37.57%) | 1.960 (+21.21%) | 3.994 (+2.87%) | 22/0/78 | 20/0/80 | 15/0/85 |
| linked.ibc | 2.588 (+51.70%) | 5.073 (+119.18%) | 2.497 (+54.37%) | 5.902 (+52.01%) | 4/0/96 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.181 (+86.48%) | 5.389 (+132.83%) | 3.100 (+91.65%) | 3.887 (+0.10%) | 2/0/98 | 2/1/97 | 44/5/51 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.000 | 7.197 | 3.805 | 5.504 | — | — | — |
| v.source | 1.679 (-58.03%) | 2.537 (-64.75%) | 1.613 (-57.62%) | 2.379 (-56.78%) | 100/0/0 | 100/0/0 | 100/0/0 |
| previous.source | 2.903 (-27.43%) | 6.265 (-12.95%) | 2.752 (-27.69%) | 4.062 (-26.19%) | 89/0/11 | 90/0/10 | 100/0/0 |
| linked.source | 5.343 (+33.59%) | 11.239 (+56.15%) | 5.245 (+37.86%) | 6.152 (+11.78%) | 14/0/86 | 11/0/89 | 0/0/100 |
| expo.source | 6.109 (+52.74%) | 9.103 (+26.47%) | 6.028 (+58.42%) | 5.457 (-0.85%) | 7/0/93 | 5/0/95 | 59/7/34 |
| node | 29.465 (+636.64%) | 53.518 (+643.57%) | 31.380 (+724.69%) | 50.039 (+809.16%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.263 | 3.573 | 2.195 | 3.922 | — | — | — |
| v.vib | 1.633 (-27.83%) | 2.462 (-31.10%) | 1.527 (-30.42%) | 2.203 (-43.82%) | 91/0/9 | 92/0/8 | 100/0/0 |
| previous.vib | 2.621 (+15.85%) | 3.490 (-2.30%) | 2.558 (+16.56%) | 3.988 (+1.69%) | 20/0/80 | 20/0/80 | 20/2/78 |
| linked.ibc | 3.165 (+39.88%) | 4.558 (+27.58%) | 3.057 (+39.30%) | 5.908 (+50.65%) | 11/0/89 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.804 (+68.11%) | 6.109 (+70.98%) | 3.760 (+71.31%) | 3.904 (-0.45%) | 2/0/98 | 3/0/97 | 46/13/41 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.723 | 6.816 | 3.567 | 5.637 | — | — | — |
| v.source | 1.629 (-56.25%) | 2.662 (-60.94%) | 1.552 (-56.48%) | 2.602 (-53.85%) | 99/0/1 | 98/0/2 | 100/0/0 |
| previous.source | 4.624 (+24.19%) | 7.219 (+5.93%) | 4.527 (+26.91%) | 5.754 (+2.08%) | 20/0/80 | 19/0/81 | 15/0/85 |
| linked.source | 5.151 (+38.37%) | 7.061 (+3.60%) | 5.102 (+43.03%) | 6.258 (+11.02%) | 13/0/87 | 12/0/88 | 0/0/100 |
| expo.source | 5.704 (+53.20%) | 8.050 (+18.11%) | 5.658 (+58.62%) | 5.580 (-1.00%) | 8/0/92 | 8/1/91 | 65/5/30 |
| node | 28.189 (+657.15%) | 43.218 (+534.12%) | 28.883 (+709.73%) | 44.754 (+693.97%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.935 | 2.587 | 1.862 | 4.121 | — | — | — |
| v.vib | 1.610 (-16.80%) | 3.480 (+34.53%) | 1.516 (-18.61%) | 2.551 (-38.10%) | 74/0/26 | 76/0/24 | 100/0/0 |
| previous.vib | 4.658 (+140.67%) | 6.827 (+163.96%) | 4.524 (+142.94%) | 5.738 (+39.24%) | 2/0/98 | 2/0/98 | 0/0/100 |
| linked.ibc | 2.810 (+45.20%) | 4.633 (+79.12%) | 2.712 (+45.68%) | 6.135 (+48.86%) | 6/0/94 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.426 (+76.99%) | 4.912 (+89.92%) | 3.388 (+81.93%) | 4.113 (-0.19%) | 2/0/98 | 2/0/98 | 51/8/41 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.098 | 5.821 | 3.902 | 5.529 | — | — | — |
| v.source | 1.658 (-59.54%) | 2.513 (-56.84%) | 1.566 (-59.87%) | 2.578 (-53.37%) | 97/0/3 | 97/0/3 | 100/0/0 |
| previous.source | 2.241 (-45.31%) | 3.537 (-39.24%) | 2.114 (-45.84%) | 4.178 (-24.44%) | 96/0/4 | 96/0/4 | 100/0/0 |
| linked.source | 5.550 (+35.42%) | 8.139 (+39.83%) | 5.487 (+40.61%) | 6.158 (+11.37%) | 13/0/87 | 7/0/93 | 0/0/100 |
| expo.source | 6.320 (+54.21%) | 9.313 (+59.99%) | 6.287 (+61.10%) | 5.494 (-0.64%) | 6/0/94 | 4/0/96 | 63/5/32 |
| node | 29.786 (+626.83%) | 50.770 (+772.17%) | 32.009 (+720.22%) | 50.164 (+807.24%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.239 | 3.442 | 2.127 | 3.949 | — | — | — |
| v.vib | 1.542 (-31.10%) | 2.426 (-29.53%) | 1.462 (-31.26%) | 2.312 (-41.44%) | 94/0/6 | 94/0/6 | 100/0/0 |
| previous.vib | 2.085 (-6.85%) | 3.190 (-7.33%) | 1.988 (-6.54%) | 3.984 (+0.89%) | 69/0/31 | 69/0/31 | 40/0/60 |
| linked.ibc | 3.094 (+38.22%) | 6.395 (+85.77%) | 3.022 (+42.08%) | 5.902 (+49.46%) | 13/0/87 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.868 (+72.78%) | 6.615 (+92.18%) | 3.775 (+77.48%) | 3.910 (-0.99%) | 7/0/93 | 4/0/96 | 63/3/34 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 175.054 | 239.244 |
| v | 13.770 (-92.13%) | 13.860 (-94.21%) |
| v.no-memo | 70.414 (-59.78%) | 142.651 (-40.37%) |
| linked | 235.724 (+34.66%) | 330.708 (+38.23%) |
| node | 20.129 (-88.50%) | 31.256 (-86.94%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 26.279 | 97.484 | — |
| vCli | 10,000 | 19.689 (-25.08%) | 49.904 (-48.81%) | 93/0/7 |
| linkedMcp | 10,000 | 81.581 | 197.242 | — |
| vMcp | 10,000 | 38.017 (-53.40%) | 129.221 (-34.49%) | 100/0/0 |
| expoMiss | 100 | 6,612.100 | 8,197.529 | — |
| vMiss | 100 | 3,482.198 (-47.34%) | 4,466.092 (-45.52%) | 99/0/1 |
| expoHit | 100 | 3,317.655 | 4,054.725 | — |
| vHit | 100 | 372.110 (-88.78%) | 695.258 (-82.85%) | 100/0/0 |
| expoReplay | 100 | 3,318.461 | 4,504.048 | — |
| vReplay | 100 | 325.250 (-90.20%) | 571.575 (-87.31%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
