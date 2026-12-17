# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:16:52.073356+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 484/0/16 | 3/0/2 × 2, 4/0/1 × 12, 5/0/0 × 86 |
| previous.source | expo.pipeline | 4/0/1 | 4/0/1 | 4/0/1 | 4/0/1 | 391/0/109 | 2/0/3 × 5, 3/0/2 × 14, 4/0/1 × 66, 5/0/0 × 15 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 47/0/453 | 0/0/5 × 62, 1/0/4 × 31, 2/0/3 × 6, 4/0/1 × 1 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 19/0/481 | 0/0/5 × 82, 1/0/4 × 17, 2/0/3 × 1 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 419/0/81 | 2/0/3 × 2, 3/0/2 × 16, 4/0/1 × 43, 5/0/0 × 39 |
| previous.vib | expo.direct | 1/0/4 | 2/0/3 | 1/0/4 | 0/0/5 | 138/0/362 | 0/0/5 × 13, 1/0/4 × 48, 2/0/3 × 29, 3/0/2 × 8, 4/0/1 × 2 |
| linked.ibc | expo.direct | 0/0/5 | 1/0/4 | 0/0/5 | 0/0/5 | 39/0/461 | 0/0/5 × 70, 1/0/4 × 22, 2/0/3 × 7, 3/0/2 × 1 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 2/1/2 | 27/0/473 | 0/0/5 × 79, 1/0/4 × 15, 2/0/3 × 6 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.241 | 5.172 | 3.064 | 5.539 | — | — | — |
| v.source | 1.499 (-53.76%) | 2.343 (-54.71%) | 1.421 (-53.62%) | 2.355 (-57.48%) | 98/0/2 | 97/0/3 | 100/0/0 |
| previous.source | 1.992 (-38.53%) | 3.400 (-34.26%) | 1.923 (-37.26%) | 4.191 (-24.33%) | 94/0/6 | 94/0/6 | 100/0/0 |
| linked.source | 4.484 (+38.38%) | 6.177 (+19.42%) | 4.430 (+44.58%) | 6.160 (+11.21%) | 11/0/89 | 3/0/97 | 0/0/100 |
| expo.source | 5.247 (+61.92%) | 7.200 (+39.21%) | 5.108 (+66.71%) | 5.496 (-0.78%) | 4/0/96 | 2/0/98 | 74/4/22 |
| node | 27.032 (+734.13%) | 38.430 (+643.02%) | 27.433 (+795.33%) | 42.289 (+663.47%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.543 | 2.674 | 1.478 | 3.887 | — | — | — |
| v.vib | 1.439 (-6.76%) | 2.137 (-20.09%) | 1.361 (-7.92%) | 2.207 (-43.22%) | 67/0/33 | 65/0/35 | 100/0/0 |
| previous.vib | 1.835 (+18.94%) | 3.359 (+25.60%) | 1.768 (+19.65%) | 3.994 (+2.76%) | 20/0/80 | 18/1/81 | 18/1/81 |
| linked.ibc | 2.320 (+50.32%) | 4.124 (+54.23%) | 2.248 (+52.06%) | 5.926 (+52.46%) | 9/0/91 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.044 (+97.22%) | 4.848 (+81.28%) | 2.983 (+101.86%) | 3.902 (+0.40%) | 5/0/95 | 5/0/95 | 44/13/43 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.306 | 5.462 | 3.161 | 5.551 | — | — | — |
| v.source | 1.541 (-53.38%) | 3.361 (-38.48%) | 1.480 (-53.16%) | 2.584 (-53.45%) | 95/0/5 | 93/0/7 | 100/0/0 |
| previous.source | 2.019 (-38.94%) | 3.038 (-44.38%) | 1.946 (-38.42%) | 4.188 (-24.56%) | 95/0/5 | 92/0/8 | 100/0/0 |
| linked.source | 4.549 (+37.59%) | 6.862 (+25.63%) | 4.478 (+41.66%) | 6.160 (+10.98%) | 7/0/93 | 3/0/97 | 0/0/100 |
| expo.source | 5.335 (+61.37%) | 7.791 (+42.64%) | 5.279 (+66.99%) | 5.512 (-0.70%) | 4/0/96 | 2/0/98 | 60/9/31 |
| node | 27.411 (+729.16%) | 34.326 (+528.43%) | 27.645 (+774.58%) | 44.568 (+702.92%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.603 | 2.783 | 1.536 | 3.887 | — | — | — |
| v.vib | 1.389 (-13.36%) | 1.910 (-31.37%) | 1.315 (-14.36%) | 2.309 (-40.60%) | 79/0/21 | 81/0/19 | 100/0/0 |
| previous.vib | 1.969 (+22.85%) | 2.763 (-0.73%) | 1.882 (+22.57%) | 4.000 (+2.91%) | 24/0/76 | 20/0/80 | 12/0/88 |
| linked.ibc | 2.389 (+49.06%) | 5.058 (+81.74%) | 2.331 (+51.81%) | 5.908 (+52.01%) | 6/0/94 | 4/0/96 | 0/0/100 |
| expo.ibc | 3.101 (+93.47%) | 4.628 (+66.28%) | 3.050 (+98.60%) | 3.887 (+0.00%) | 4/0/96 | 4/0/96 | 45/9/46 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.728 | 5.134 | 3.586 | 5.500 | — | — | — |
| v.source | 1.558 (-58.20%) | 2.835 (-44.78%) | 1.498 (-58.21%) | 2.379 (-56.75%) | 97/0/3 | 96/0/4 | 100/0/0 |
| previous.source | 2.626 (-29.55%) | 4.325 (-15.76%) | 2.564 (-28.49%) | 4.066 (-26.07%) | 90/0/10 | 88/0/12 | 100/0/0 |
| linked.source | 4.901 (+31.46%) | 7.978 (+55.41%) | 4.885 (+36.22%) | 6.160 (+12.00%) | 9/0/91 | 6/0/94 | 0/0/100 |
| expo.source | 5.780 (+55.05%) | 7.771 (+51.37%) | 5.636 (+57.15%) | 5.461 (-0.71%) | 3/0/97 | 4/0/96 | 61/4/35 |
| node | 27.175 (+628.96%) | 45.325 (+782.93%) | 29.276 (+716.40%) | 50.039 (+809.80%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.235 | 3.442 | 2.157 | 3.914 | — | — | — |
| v.vib | 1.620 (-27.51%) | 2.765 (-19.68%) | 1.542 (-28.54%) | 2.199 (-43.81%) | 94/0/6 | 95/0/5 | 100/0/0 |
| previous.vib | 2.596 (+16.15%) | 4.290 (+24.64%) | 2.518 (+16.76%) | 3.992 (+2.00%) | 21/0/79 | 22/0/78 | 19/0/81 |
| linked.ibc | 2.988 (+33.71%) | 5.020 (+45.84%) | 2.918 (+35.28%) | 5.900 (+50.75%) | 5/0/95 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.805 (+70.23%) | 5.570 (+61.82%) | 3.736 (+73.20%) | 3.924 (+0.25%) | 3/0/97 | 3/0/97 | 47/6/47 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.519 | 5.507 | 3.350 | 5.629 | — | — | — |
| v.source | 1.560 (-55.67%) | 3.567 (-35.24%) | 1.470 (-56.10%) | 2.605 (-53.71%) | 95/0/5 | 95/0/5 | 100/0/0 |
| previous.source | 4.320 (+22.74%) | 7.359 (+33.62%) | 4.212 (+25.73%) | 5.754 (+2.22%) | 16/0/84 | 13/0/87 | 16/0/84 |
| linked.source | 4.891 (+38.98%) | 6.762 (+22.78%) | 4.808 (+43.51%) | 6.238 (+10.83%) | 8/0/92 | 6/0/94 | 0/0/100 |
| expo.source | 5.590 (+58.85%) | 9.117 (+65.55%) | 5.509 (+64.45%) | 5.598 (-0.56%) | 3/0/97 | 2/0/98 | 54/5/41 |
| node | 26.958 (+665.99%) | 42.710 (+675.51%) | 27.690 (+726.57%) | 44.785 (+695.63%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.947 | 3.573 | 1.853 | 4.123 | — | — | — |
| v.vib | 1.498 (-23.03%) | 3.080 (-13.79%) | 1.429 (-22.85%) | 2.547 (-38.23%) | 86/0/14 | 86/0/14 | 100/0/0 |
| previous.vib | 4.382 (+125.12%) | 8.047 (+125.23%) | 4.288 (+131.41%) | 5.746 (+39.37%) | 2/0/98 | 2/0/98 | 0/0/100 |
| linked.ibc | 2.708 (+39.10%) | 3.556 (-0.47%) | 2.598 (+40.18%) | 6.119 (+48.41%) | 10/0/90 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.278 (+68.41%) | 6.083 (+70.25%) | 3.220 (+73.75%) | 4.117 (-0.14%) | 6/0/94 | 5/0/95 | 54/9/37 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.972 | 5.905 | 3.813 | 5.535 | — | — | — |
| v.source | 1.566 (-60.58%) | 2.715 (-54.02%) | 1.486 (-61.02%) | 2.586 (-53.28%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.source | 2.146 (-45.98%) | 3.235 (-45.22%) | 2.071 (-45.69%) | 4.178 (-24.52%) | 96/0/4 | 96/0/4 | 100/0/0 |
| linked.source | 5.142 (+29.45%) | 7.416 (+25.60%) | 5.062 (+32.74%) | 6.160 (+11.29%) | 12/0/88 | 10/0/90 | 0/0/100 |
| expo.source | 5.742 (+44.56%) | 7.063 (+19.61%) | 5.723 (+50.09%) | 5.494 (-0.74%) | 5/0/95 | 4/0/96 | 64/4/32 |
| node | 27.839 (+600.89%) | 40.391 (+584.02%) | 30.573 (+701.72%) | 50.195 (+806.85%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.193 | 4.447 | 2.134 | 3.947 | — | — | — |
| v.vib | 1.465 (-33.19%) | 2.826 (-36.45%) | 1.393 (-34.68%) | 2.309 (-41.51%) | 93/0/7 | 94/0/6 | 100/0/0 |
| previous.vib | 2.005 (-8.56%) | 2.983 (-32.92%) | 1.929 (-9.61%) | 3.992 (+1.14%) | 71/0/29 | 69/0/31 | 33/0/67 |
| linked.ibc | 2.918 (+33.04%) | 4.890 (+9.96%) | 2.862 (+34.15%) | 5.900 (+49.48%) | 9/0/91 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.612 (+64.73%) | 4.524 (+1.73%) | 3.568 (+67.26%) | 3.922 (-0.64%) | 9/0/91 | 7/0/93 | 58/4/38 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 174.933 | 242.628 |
| v | 13.851 (-92.08%) | 14.001 (-94.23%) |
| v.no-memo | 71.411 (-59.18%) | 152.941 (-36.96%) |
| linked | 240.045 (+37.22%) | 449.053 (+85.08%) |
| node | 11.953 (-93.17%) | 67.149 (-72.32%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 29.553 | 79.227 | — |
| vCli | 10,000 | 20.901 (-29.28%) | 53.940 (-31.92%) | 97/0/3 |
| linkedMcp | 10,000 | 85.917 | 223.580 | — |
| vMcp | 10,000 | 38.367 (-55.34%) | 123.453 (-44.78%) | 100/0/0 |
| expoMiss | 100 | 7,536.096 | 13,429.282 | — |
| vMiss | 100 | 4,163.936 (-44.75%) | 8,509.861 (-36.63%) | 96/0/4 |
| expoHit | 100 | 3,742.537 | 8,020.337 | — |
| vHit | 100 | 401.394 (-89.27%) | 895.044 (-88.84%) | 100/0/0 |
| expoReplay | 100 | 3,798.278 | 8,041.663 | — |
| vReplay | 100 | 346.011 (-90.89%) | 739.979 (-90.80%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
