# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:07:40.099437+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 483/0/17 | 3/0/2 × 1, 4/0/1 × 15, 5/0/0 × 84 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 389/0/111 | 1/0/4 × 1, 2/0/3 × 1, 3/0/2 × 17, 4/0/1 × 70, 5/0/0 × 11 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 48/0/452 | 0/0/5 × 61, 1/0/4 × 30, 2/0/3 × 9 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 29/0/471 | 0/0/5 × 75, 1/0/4 × 22, 2/0/3 × 2, 3/0/2 × 1 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 2/0/3 | 5/0/0 | 5/0/0 | 381/0/119 | 1/0/4 × 1, 2/0/3 × 10, 3/0/2 × 22, 4/0/1 × 41, 5/0/0 × 26 |
| previous.vib | expo.direct | 1/0/4 | 0/0/5 | 1/0/4 | 0/0/5 | 122/0/378 | 0/0/5 × 20, 1/0/4 × 46, 2/0/3 × 27, 3/0/2 × 6, 4/0/1 × 1 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 27/0/473 | 0/0/5 × 75, 1/0/4 × 23, 2/0/3 × 2 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 3/0/2 | 17/0/483 | 0/0/5 × 85, 1/0/4 × 14, 3/0/2 × 1 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.372 | 6.199 | 3.232 | 5.549 | — | — | — |
| v.source | 1.626 (-51.78%) | 2.161 (-65.15%) | 1.538 (-52.43%) | 2.488 (-55.16%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 2.061 (-38.87%) | 4.424 (-28.63%) | 1.986 (-38.55%) | 4.180 (-24.67%) | 91/0/9 | 91/0/9 | 100/0/0 |
| linked.source | 4.769 (+41.44%) | 7.661 (+23.58%) | 4.709 (+45.70%) | 6.215 (+12.00%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.source | 5.406 (+60.34%) | 8.123 (+31.04%) | 5.378 (+66.38%) | 5.504 (-0.81%) | 6/0/94 | 5/0/95 | 69/3/28 |
| node | 27.485 (+715.18%) | 58.598 (+845.25%) | 27.499 (+750.84%) | 42.289 (+662.13%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.635 | 2.535 | 1.538 | 3.910 | — | — | — |
| v.vib | 1.554 (-4.97%) | 3.824 (+50.86%) | 1.452 (-5.56%) | 2.195 (-43.86%) | 61/0/39 | 59/0/41 | 100/0/0 |
| previous.vib | 1.874 (+14.63%) | 3.584 (+41.40%) | 1.812 (+17.82%) | 4.004 (+2.40%) | 26/0/74 | 26/0/74 | 19/1/80 |
| linked.ibc | 2.474 (+51.33%) | 5.087 (+100.70%) | 2.376 (+54.50%) | 5.973 (+52.75%) | 6/0/94 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.153 (+92.85%) | 7.084 (+179.50%) | 3.103 (+101.85%) | 3.887 (-0.60%) | 2/0/98 | 3/0/97 | 46/8/46 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.462 | 5.404 | 3.297 | 5.551 | — | — | — |
| v.source | 1.702 (-50.84%) | 2.923 (-45.90%) | 1.609 (-51.20%) | 2.566 (-53.76%) | 95/0/5 | 93/0/7 | 100/0/0 |
| previous.source | 2.080 (-39.90%) | 3.743 (-30.73%) | 1.987 (-39.73%) | 4.178 (-24.74%) | 93/0/7 | 87/0/13 | 100/0/0 |
| linked.source | 4.741 (+36.97%) | 10.851 (+100.80%) | 4.662 (+41.40%) | 6.219 (+12.03%) | 9/0/91 | 9/0/91 | 0/0/100 |
| expo.source | 5.788 (+67.19%) | 9.709 (+79.69%) | 5.617 (+70.38%) | 5.494 (-1.02%) | 6/0/94 | 2/0/98 | 74/3/23 |
| node | 28.750 (+730.54%) | 55.530 (+927.65%) | 29.462 (+793.60%) | 44.566 (+702.89%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.633 | 2.527 | 1.571 | 3.891 | — | — | — |
| v.vib | 1.495 (-8.46%) | 2.209 (-12.60%) | 1.423 (-9.39%) | 2.289 (-41.16%) | 63/0/37 | 63/0/37 | 100/0/0 |
| previous.vib | 2.059 (+26.14%) | 5.431 (+114.92%) | 1.982 (+26.23%) | 3.992 (+2.61%) | 15/0/85 | 14/0/86 | 14/1/85 |
| linked.ibc | 2.605 (+59.55%) | 3.854 (+52.50%) | 2.519 (+60.43%) | 5.961 (+53.21%) | 4/0/96 | 3/0/97 | 0/0/100 |
| expo.ibc | 3.344 (+104.82%) | 4.820 (+90.73%) | 3.260 (+107.58%) | 3.887 (-0.10%) | 3/0/97 | 3/0/97 | 52/13/35 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.943 | 5.923 | 3.792 | 5.512 | — | — | — |
| v.source | 1.723 (-56.31%) | 2.859 (-51.73%) | 1.649 (-56.51%) | 2.410 (-56.27%) | 97/0/3 | 98/0/2 | 100/0/0 |
| previous.source | 2.742 (-30.47%) | 4.170 (-29.59%) | 2.662 (-29.81%) | 4.062 (-26.29%) | 93/0/7 | 90/0/10 | 100/0/0 |
| linked.source | 5.164 (+30.97%) | 7.283 (+22.97%) | 5.115 (+34.87%) | 6.223 (+12.90%) | 11/0/89 | 7/0/93 | 0/0/100 |
| expo.source | 5.966 (+51.30%) | 8.641 (+45.89%) | 5.865 (+54.66%) | 5.467 (-0.82%) | 4/0/96 | 2/0/98 | 65/1/34 |
| node | 28.647 (+626.54%) | 43.791 (+639.33%) | 30.955 (+716.22%) | 50.039 (+807.87%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.297 | 3.880 | 2.233 | 3.914 | — | — | — |
| v.vib | 1.693 (-26.27%) | 2.302 (-40.66%) | 1.620 (-27.47%) | 2.164 (-44.71%) | 92/0/8 | 93/0/7 | 100/0/0 |
| previous.vib | 2.789 (+21.43%) | 6.616 (+70.53%) | 2.648 (+18.56%) | 3.988 (+1.90%) | 15/0/85 | 16/0/84 | 18/1/81 |
| linked.ibc | 3.179 (+38.40%) | 8.760 (+125.78%) | 3.095 (+38.57%) | 5.949 (+52.00%) | 6/0/94 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.804 (+65.62%) | 5.793 (+49.31%) | 3.764 (+68.55%) | 3.930 (+0.40%) | 6/0/94 | 5/0/95 | 44/6/50 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.861 | 6.162 | 3.706 | 5.637 | — | — | — |
| v.source | 1.628 (-57.83%) | 3.592 (-41.70%) | 1.544 (-58.35%) | 2.734 (-51.49%) | 96/0/4 | 96/0/4 | 100/0/0 |
| previous.source | 4.586 (+18.78%) | 8.157 (+32.39%) | 4.468 (+20.55%) | 5.754 (+2.08%) | 17/0/83 | 15/0/85 | 11/1/88 |
| linked.source | 5.337 (+38.21%) | 8.404 (+36.39%) | 5.190 (+40.04%) | 6.320 (+12.13%) | 11/0/89 | 7/0/93 | 0/0/100 |
| expo.source | 6.009 (+55.62%) | 10.331 (+67.67%) | 5.929 (+59.98%) | 5.594 (-0.76%) | 7/0/93 | 5/0/95 | 69/3/28 |
| node | 28.577 (+640.12%) | 43.821 (+611.19%) | 29.186 (+687.53%) | 44.725 (+693.45%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.896 | 2.842 | 1.802 | 4.117 | — | — | — |
| v.vib | 1.614 (-14.90%) | 3.197 (+12.48%) | 1.507 (-16.37%) | 2.668 (-35.20%) | 77/0/23 | 82/0/18 | 100/0/0 |
| previous.vib | 4.429 (+133.57%) | 6.411 (+125.56%) | 4.348 (+141.26%) | 5.750 (+39.66%) | 2/0/98 | 2/0/98 | 0/0/100 |
| linked.ibc | 2.836 (+49.58%) | 5.613 (+97.49%) | 2.716 (+50.69%) | 6.172 (+49.91%) | 5/0/95 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.454 (+82.15%) | 4.488 (+57.91%) | 3.421 (+89.87%) | 4.121 (+0.09%) | 4/0/96 | 5/0/95 | 38/12/50 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.049 | 7.189 | 3.881 | 5.543 | — | — | — |
| v.source | 1.650 (-59.24%) | 4.093 (-43.07%) | 1.576 (-59.39%) | 2.566 (-53.70%) | 96/0/4 | 96/0/4 | 100/0/0 |
| previous.source | 2.157 (-46.73%) | 3.573 (-50.29%) | 2.071 (-46.65%) | 4.168 (-24.81%) | 95/0/5 | 95/0/5 | 100/0/0 |
| linked.source | 5.348 (+32.09%) | 14.947 (+107.91%) | 5.271 (+35.82%) | 6.227 (+12.33%) | 10/0/90 | 6/0/94 | 0/0/100 |
| expo.source | 6.133 (+51.48%) | 9.278 (+29.06%) | 6.085 (+56.78%) | 5.488 (-0.99%) | 6/0/94 | 6/0/94 | 77/2/21 |
| node | 29.414 (+626.48%) | 41.384 (+475.67%) | 32.354 (+733.65%) | 50.168 (+805.07%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.220 | 2.986 | 2.128 | 3.932 | — | — | — |
| v.vib | 1.601 (-27.85%) | 3.468 (+16.15%) | 1.502 (-29.42%) | 2.285 (-41.88%) | 88/0/12 | 90/0/10 | 100/0/0 |
| previous.vib | 2.133 (-3.90%) | 4.094 (+37.12%) | 2.018 (-5.17%) | 3.986 (+1.39%) | 64/0/36 | 66/0/34 | 26/2/72 |
| linked.ibc | 3.140 (+41.46%) | 4.410 (+47.72%) | 3.022 (+42.01%) | 5.961 (+51.61%) | 6/0/94 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.895 (+75.48%) | 6.170 (+106.67%) | 3.819 (+79.46%) | 3.930 (-0.05%) | 2/0/98 | 2/0/98 | 48/7/45 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 174.793 | 299.021 |
| v | 13.730 (-92.15%) | 14.471 (-95.16%) |
| v.no-memo | 112.837 (-35.45%) | 277.861 (-7.08%) |
| linked | 257.315 (+47.21%) | 363.977 (+21.72%) |
| node | 11.818 (-93.24%) | 23.294 (-92.21%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 28.923 | 107.820 | — |
| vCli | 10,000 | 19.619 (-32.17%) | 52.328 (-51.47%) | 89/0/11 |
| linkedMcp | 10,000 | 85.226 | 199.214 | — |
| vMcp | 10,000 | 82.732 (-2.93%) | 206.305 (+3.56%) | 55/0/45 |
| expoMiss | 100 | 6,727.884 | 8,673.617 | — |
| vMiss | 100 | 3,836.665 (-42.97%) | 5,709.271 (-34.18%) | 98/0/2 |
| expoHit | 100 | 3,420.119 | 4,236.585 | — |
| vHit | 100 | 382.664 (-88.81%) | 781.724 (-81.55%) | 100/0/0 |
| expoReplay | 100 | 3,413.555 | 4,357.014 | — |
| vReplay | 100 | 317.094 (-90.71%) | 702.908 (-83.87%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
