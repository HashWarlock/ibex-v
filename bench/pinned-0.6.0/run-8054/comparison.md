# Ibex V 0.6.0 benchmark comparison

Measured 2026-12-14T04:19:01.939496+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.5.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 493/0/7 | 3/0/2 × 1, 4/0/1 × 5, 5/0/0 × 94 |
| previous.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 3/0/2 × 1, 4/0/1 × 4, 5/0/0 × 95 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 46/0/454 | 0/0/5 × 62, 1/0/4 × 31, 2/0/3 × 6, 3/0/2 × 1 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 3/1/1 | 24/0/476 | 0/0/5 × 78, 1/0/4 × 20, 2/0/3 × 2 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 458/0/42 | 3/0/2 × 5, 4/0/1 × 32, 5/0/0 × 63 |
| previous.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 447/0/53 | 3/0/2 × 7, 4/0/1 × 39, 5/0/0 × 54 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 37/0/463 | 0/0/5 × 69, 1/0/4 × 27, 2/0/3 × 2, 3/0/2 × 2 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 2/1/2 | 17/0/483 | 0/0/5 × 86, 1/0/4 × 12, 2/0/3 × 1, 3/0/2 × 1 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 2.996 | 3.894 | 2.860 | 5.139 | — | — | — |
| v.source | 1.246 (-58.41%) | 1.688 (-56.64%) | 1.156 (-59.58%) | 2.348 (-54.31%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.336 (-55.39%) | 1.797 (-53.86%) | 1.236 (-56.78%) | 2.402 (-53.25%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.298 (+43.48%) | 5.609 (+44.05%) | 4.108 (+43.64%) | 6.062 (+17.98%) | 5/0/95 | 1/0/99 | 0/0/100 |
| expo.source | 4.633 (+54.66%) | 7.572 (+94.47%) | 4.514 (+57.85%) | 5.129 (-0.19%) | 2/0/98 | 1/0/99 | 49/3/48 |
| node | 26.005 (+768.11%) | 33.849 (+769.27%) | 24.953 (+772.50%) | 42.574 (+728.51%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.436 | 2.065 | 1.345 | 3.695 | — | — | — |
| v.vib | 1.210 (-15.71%) | 1.770 (-14.27%) | 1.123 (-16.47%) | 2.191 (-40.70%) | 83/0/17 | 86/0/14 | 100/0/0 |
| previous.vib | 1.240 (-13.62%) | 1.910 (-7.47%) | 1.161 (-13.68%) | 2.340 (-36.68%) | 82/0/18 | 82/0/18 | 100/0/0 |
| linked.ibc | 2.179 (+51.78%) | 3.603 (+74.49%) | 2.080 (+54.68%) | 5.820 (+57.51%) | 4/0/96 | 2/0/98 | 0/0/100 |
| expo.ibc | 2.656 (+84.97%) | 4.084 (+97.82%) | 2.572 (+91.23%) | 3.688 (-0.21%) | 0/0/100 | 0/0/100 | 56/3/41 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.208 | 4.586 | 3.047 | 5.137 | — | — | — |
| v.source | 1.321 (-58.83%) | 1.831 (-60.07%) | 1.215 (-60.13%) | 2.469 (-51.94%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.327 (-58.62%) | 1.833 (-60.02%) | 1.250 (-59.00%) | 2.652 (-48.37%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.215 (+31.40%) | 5.735 (+25.06%) | 4.045 (+32.73%) | 6.047 (+17.72%) | 7/0/93 | 2/0/98 | 0/0/100 |
| expo.source | 4.864 (+51.64%) | 7.729 (+68.54%) | 4.689 (+53.88%) | 5.133 (-0.08%) | 4/0/96 | 1/0/99 | 51/5/44 |
| node | 26.294 (+719.69%) | 31.484 (+586.57%) | 25.498 (+736.69%) | 44.949 (+775.06%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.506 | 2.191 | 1.446 | 3.688 | — | — | — |
| v.vib | 1.190 (-20.95%) | 2.399 (+9.46%) | 1.105 (-23.61%) | 2.359 (-36.02%) | 83/0/17 | 88/0/12 | 100/0/0 |
| previous.vib | 1.282 (-14.85%) | 1.748 (-20.22%) | 1.199 (-17.11%) | 2.402 (-34.85%) | 81/0/19 | 85/0/15 | 100/0/0 |
| linked.ibc | 2.269 (+50.68%) | 3.280 (+49.68%) | 2.188 (+51.26%) | 5.824 (+57.94%) | 8/0/92 | 7/0/93 | 0/0/100 |
| expo.ibc | 2.668 (+77.18%) | 3.820 (+74.33%) | 2.591 (+79.16%) | 3.688 (+0.00%) | 3/0/97 | 2/0/98 | 43/7/50 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.520 | 5.187 | 3.317 | 5.016 | — | — | — |
| v.source | 1.312 (-62.72%) | 1.900 (-63.38%) | 1.227 (-63.01%) | 2.352 (-53.12%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.410 (-59.95%) | 2.422 (-53.31%) | 1.321 (-60.17%) | 2.527 (-49.61%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.696 (+33.38%) | 6.503 (+25.37%) | 4.509 (+35.94%) | 6.051 (+20.64%) | 13/0/87 | 6/0/94 | 0/0/100 |
| expo.source | 5.209 (+47.98%) | 7.210 (+38.99%) | 5.040 (+51.94%) | 4.988 (-0.55%) | 5/0/95 | 2/0/98 | 56/2/42 |
| node | 26.565 (+654.60%) | 31.842 (+513.82%) | 25.700 (+674.78%) | 45.074 (+798.68%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.091 | 3.748 | 1.994 | 3.633 | — | — | — |
| v.vib | 1.253 (-40.08%) | 1.704 (-54.53%) | 1.175 (-41.09%) | 2.109 (-41.94%) | 100/0/0 | 100/0/0 | 100/0/0 |
| previous.vib | 1.381 (-33.98%) | 1.899 (-49.33%) | 1.308 (-34.39%) | 2.277 (-37.31%) | 97/0/3 | 98/0/2 | 100/0/0 |
| linked.ibc | 2.799 (+33.82%) | 4.801 (+28.10%) | 2.686 (+34.67%) | 5.809 (+59.89%) | 8/0/92 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.299 (+57.74%) | 4.816 (+28.51%) | 3.154 (+58.11%) | 3.570 (-1.72%) | 7/0/93 | 3/0/97 | 47/9/44 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.281 | 4.806 | 3.145 | 5.195 | — | — | — |
| v.source | 1.289 (-60.70%) | 1.726 (-64.08%) | 1.209 (-61.56%) | 2.592 (-50.11%) | 99/0/1 | 100/0/0 | 100/0/0 |
| previous.source | 1.347 (-58.93%) | 1.941 (-59.62%) | 1.274 (-59.49%) | 2.652 (-48.95%) | 97/0/3 | 97/0/3 | 100/0/0 |
| linked.source | 4.581 (+39.61%) | 6.685 (+39.10%) | 4.427 (+40.76%) | 6.176 (+18.87%) | 7/0/93 | 3/0/97 | 0/0/100 |
| expo.source | 5.133 (+56.45%) | 7.572 (+57.55%) | 4.905 (+55.96%) | 5.195 (+0.00%) | 5/0/95 | 1/0/99 | 51/4/45 |
| node | 26.579 (+710.07%) | 35.179 (+631.98%) | 26.141 (+731.19%) | 44.949 (+765.19%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.739 | 2.342 | 1.658 | 3.963 | — | — | — |
| v.vib | 1.246 (-28.34%) | 1.536 (-34.41%) | 1.159 (-30.13%) | 2.572 (-35.09%) | 95/0/5 | 97/0/3 | 100/0/0 |
| previous.vib | 1.251 (-28.06%) | 1.882 (-19.67%) | 1.174 (-29.19%) | 2.609 (-34.15%) | 94/0/6 | 96/0/4 | 100/0/0 |
| linked.ibc | 2.544 (+46.27%) | 4.204 (+79.46%) | 2.433 (+46.77%) | 6.076 (+53.33%) | 5/0/95 | 4/0/96 | 0/0/100 |
| expo.ibc | 2.908 (+67.21%) | 3.862 (+64.86%) | 2.833 (+70.84%) | 3.973 (+0.25%) | 5/0/95 | 2/0/98 | 39/10/51 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.671 | 6.516 | 3.505 | 5.129 | — | — | — |
| v.source | 1.312 (-64.27%) | 1.765 (-72.92%) | 1.241 (-64.59%) | 2.469 (-51.87%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 1.379 (-62.44%) | 2.062 (-68.36%) | 1.298 (-62.95%) | 2.652 (-48.29%) | 100/0/0 | 100/0/0 | 100/0/0 |
| linked.source | 4.974 (+35.47%) | 7.380 (+13.25%) | 4.756 (+35.69%) | 6.051 (+17.97%) | 14/0/86 | 9/0/91 | 0/0/100 |
| expo.source | 5.488 (+49.49%) | 7.465 (+14.56%) | 5.289 (+50.90%) | 5.135 (+0.11%) | 8/0/92 | 7/0/93 | 45/6/49 |
| node | 27.571 (+650.95%) | 37.696 (+478.51%) | 27.040 (+671.47%) | 45.199 (+781.26%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.089 | 3.219 | 2.004 | 3.680 | — | — | — |
| v.vib | 1.259 (-39.72%) | 1.881 (-41.56%) | 1.173 (-41.49%) | 2.357 (-35.93%) | 97/0/3 | 99/0/1 | 100/0/0 |
| previous.vib | 1.284 (-38.56%) | 2.275 (-29.34%) | 1.211 (-39.57%) | 2.430 (-33.97%) | 93/0/7 | 97/0/3 | 100/0/0 |
| linked.ibc | 2.770 (+32.59%) | 4.480 (+39.16%) | 2.676 (+33.53%) | 5.824 (+58.28%) | 12/0/88 | 8/0/92 | 0/0/100 |
| expo.ibc | 3.211 (+53.72%) | 5.568 (+72.96%) | 3.119 (+55.61%) | 3.684 (+0.11%) | 2/0/98 | 1/0/99 | 38/9/53 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 177.061 | 349.967 |
| v | 14.551 (-91.78%) | 14.612 (-95.82%) |
| v.no-memo | 34.120 (-80.73%) | 47.119 (-86.54%) |
| linked | 231.848 (+30.94%) | 310.789 (-11.19%) |
| node | 15.774 (-91.09%) | 16.664 (-95.24%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 16.134 | 42.282 | — |
| vCli | 10,000 | 9.073 (-43.76%) | 17.916 (-57.63%) | 100/0/0 |
| linkedMcp | 10,000 | 49.433 | 143.092 | — |
| vMcp | 10,000 | 22.779 (-53.92%) | 76.563 (-46.49%) | 100/0/0 |
| expoMiss | 100 | 6,555.712 | 9,488.379 | — |
| vMiss | 100 | 3,663.747 (-44.11%) | 5,211.315 (-45.08%) | 100/0/0 |
| expoHit | 100 | 3,398.169 | 4,488.402 | — |
| vHit | 100 | 248.186 (-92.70%) | 467.812 (-89.58%) | 100/0/0 |
| expoReplay | 100 | 3,331.981 | 5,039.811 | — |
| vReplay | 100 | 210.982 (-93.67%) | 792.882 (-84.27%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
