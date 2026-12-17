# Ibex V 0.5.0 benchmark comparison

Measured 2026-12-14T02:08:30.738481+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.4.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 486/0/14 | 4/0/1 × 14, 5/0/0 × 86 |
| previous.source | expo.pipeline | 4/0/1 | 5/0/0 | 4/0/1 | 4/0/1 | 403/0/97 | 2/0/3 × 1, 3/0/2 × 11, 4/0/1 × 72, 5/0/0 × 16 |
| linked.source | expo.pipeline | 0/0/5 | 1/0/4 | 0/0/5 | 0/0/5 | 57/0/443 | 0/0/5 × 55, 1/0/4 × 36, 2/0/3 × 7, 3/0/2 × 1, 4/0/1 × 1 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 5/0/0 | 31/0/469 | 0/0/5 × 74, 1/0/4 × 23, 2/0/3 × 1, 3/0/2 × 2 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 394/0/106 | 1/0/4 × 2, 2/0/3 × 2, 3/0/2 × 25, 4/0/1 × 42, 5/0/0 × 29 |
| previous.vib | expo.direct | 1/0/4 | 3/0/2 | 1/0/4 | 0/0/5 | 130/0/370 | 0/0/5 × 14, 1/0/4 × 49, 2/0/3 × 31, 3/0/2 × 5, 4/0/1 × 1 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 39/0/461 | 0/0/5 × 65, 1/0/4 × 31, 2/0/3 × 4 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/3/2 | 19/0/481 | 0/0/5 × 82, 1/0/4 × 17, 2/0/3 × 1 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.387 | 5.177 | 3.184 | 5.555 | — | — | — |
| v.source | 1.568 (-53.70%) | 2.697 (-47.90%) | 1.477 (-53.62%) | 2.459 (-55.73%) | 98/0/2 | 97/0/3 | 100/0/0 |
| previous.source | 2.043 (-39.66%) | 3.600 (-30.46%) | 1.952 (-38.72%) | 4.168 (-24.96%) | 95/0/5 | 94/0/6 | 100/0/0 |
| linked.source | 4.530 (+33.75%) | 7.277 (+40.56%) | 4.503 (+41.42%) | 6.230 (+12.17%) | 8/0/92 | 8/0/92 | 0/0/100 |
| expo.source | 5.298 (+56.43%) | 7.336 (+41.69%) | 5.255 (+65.02%) | 5.494 (-1.09%) | 4/0/96 | 4/0/96 | 71/6/23 |
| node | 27.766 (+719.83%) | 36.653 (+607.95%) | 27.799 (+772.96%) | 42.289 (+661.32%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.570 | 2.791 | 1.488 | 3.887 | — | — | — |
| v.vib | 1.465 (-6.68%) | 2.773 (-0.66%) | 1.389 (-6.72%) | 2.184 (-43.82%) | 65/0/35 | 66/0/34 | 100/0/0 |
| previous.vib | 1.927 (+22.76%) | 3.397 (+21.72%) | 1.859 (+24.89%) | 3.988 (+2.61%) | 18/0/82 | 17/0/83 | 17/0/83 |
| linked.ibc | 2.352 (+49.81%) | 4.211 (+50.86%) | 2.264 (+52.10%) | 5.955 (+53.22%) | 8/0/92 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.061 (+94.99%) | 5.263 (+88.57%) | 2.993 (+101.07%) | 3.887 (+0.00%) | 4/0/96 | 3/0/97 | 46/8/46 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.539 | 5.554 | 3.387 | 5.551 | — | — | — |
| v.source | 1.605 (-54.65%) | 2.581 (-53.53%) | 1.526 (-54.96%) | 2.566 (-53.76%) | 97/0/3 | 96/0/4 | 100/0/0 |
| previous.source | 2.062 (-41.73%) | 3.099 (-44.20%) | 1.978 (-41.60%) | 4.176 (-24.77%) | 96/0/4 | 93/0/7 | 100/0/0 |
| linked.source | 4.614 (+30.38%) | 6.307 (+13.57%) | 4.584 (+35.34%) | 6.229 (+12.21%) | 9/0/91 | 6/0/94 | 0/0/100 |
| expo.source | 5.322 (+50.37%) | 7.243 (+30.42%) | 5.280 (+55.89%) | 5.500 (-0.91%) | 6/0/94 | 4/0/96 | 67/2/31 |
| node | 27.478 (+676.40%) | 35.536 (+539.85%) | 28.195 (+732.46%) | 44.566 (+702.89%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.647 | 3.210 | 1.584 | 3.887 | — | — | — |
| v.vib | 1.523 (-7.52%) | 2.443 (-23.91%) | 1.451 (-8.40%) | 2.289 (-41.11%) | 66/0/34 | 69/0/31 | 100/0/0 |
| previous.vib | 1.985 (+20.54%) | 2.950 (-8.12%) | 1.905 (+20.30%) | 3.992 (+2.71%) | 18/0/82 | 16/0/84 | 22/0/78 |
| linked.ibc | 2.518 (+52.89%) | 4.119 (+28.32%) | 2.412 (+52.24%) | 5.961 (+53.37%) | 7/0/93 | 7/0/93 | 0/0/100 |
| expo.ibc | 3.157 (+91.67%) | 4.506 (+40.37%) | 3.098 (+95.55%) | 3.887 (+0.00%) | 5/0/95 | 4/0/96 | 43/10/47 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.847 | 6.692 | 3.657 | 5.500 | — | — | — |
| v.source | 1.649 (-57.13%) | 3.997 (-40.27%) | 1.573 (-56.99%) | 2.379 (-56.75%) | 95/0/5 | 95/0/5 | 100/0/0 |
| previous.source | 2.721 (-29.25%) | 3.991 (-40.36%) | 2.618 (-28.41%) | 4.059 (-26.21%) | 94/0/6 | 91/0/9 | 100/0/0 |
| linked.source | 4.978 (+29.41%) | 7.115 (+6.33%) | 4.897 (+33.92%) | 6.215 (+13.00%) | 13/0/87 | 9/0/91 | 0/0/100 |
| expo.source | 5.795 (+50.66%) | 8.338 (+24.60%) | 5.766 (+57.66%) | 5.461 (-0.71%) | 9/0/91 | 9/0/91 | 66/3/31 |
| node | 27.500 (+614.91%) | 33.350 (+398.38%) | 29.561 (+708.34%) | 50.039 (+809.80%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.280 | 3.798 | 2.158 | 3.904 | — | — | — |
| v.vib | 1.615 (-29.20%) | 2.903 (-23.56%) | 1.540 (-28.62%) | 2.164 (-44.57%) | 89/0/11 | 89/0/11 | 100/0/0 |
| previous.vib | 2.662 (+16.74%) | 3.730 (-1.78%) | 2.571 (+19.17%) | 3.988 (+2.15%) | 22/0/78 | 19/0/81 | 21/0/79 |
| linked.ibc | 3.122 (+36.92%) | 5.462 (+43.84%) | 3.063 (+41.97%) | 5.961 (+52.68%) | 8/0/92 | 6/0/94 | 0/0/100 |
| expo.ibc | 3.764 (+65.04%) | 5.787 (+52.40%) | 3.731 (+72.91%) | 3.930 (+0.65%) | 5/0/95 | 3/0/97 | 40/6/54 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.750 | 7.839 | 3.612 | 5.637 | — | — | — |
| v.source | 1.535 (-59.07%) | 2.335 (-70.21%) | 1.470 (-59.29%) | 2.727 (-51.63%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 4.343 (+15.81%) | 6.749 (-13.90%) | 4.245 (+17.51%) | 5.754 (+2.08%) | 20/0/80 | 15/0/85 | 13/0/87 |
| linked.source | 4.973 (+32.63%) | 6.954 (-11.29%) | 4.843 (+34.09%) | 6.309 (+11.92%) | 13/0/87 | 11/0/89 | 0/0/100 |
| expo.source | 5.682 (+51.53%) | 9.217 (+17.58%) | 5.609 (+55.27%) | 5.621 (-0.28%) | 7/0/93 | 5/0/95 | 60/3/37 |
| node | 27.730 (+639.52%) | 44.399 (+466.41%) | 28.459 (+687.90%) | 44.754 (+693.97%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.884 | 2.903 | 1.804 | 4.119 | — | — | — |
| v.vib | 1.543 (-18.10%) | 2.115 (-27.16%) | 1.456 (-19.24%) | 2.668 (-35.23%) | 84/0/16 | 83/0/17 | 100/0/0 |
| previous.vib | 4.349 (+130.82%) | 5.711 (+96.70%) | 4.274 (+136.96%) | 5.738 (+39.31%) | 3/0/97 | 3/0/97 | 0/0/100 |
| linked.ibc | 2.765 (+46.78%) | 3.861 (+32.98%) | 2.671 (+48.13%) | 6.176 (+49.93%) | 9/0/91 | 9/0/91 | 0/0/100 |
| expo.ibc | 3.430 (+82.06%) | 5.974 (+105.76%) | 3.358 (+86.22%) | 4.119 (+0.00%) | 2/0/98 | 3/0/97 | 40/15/45 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 4.116 | 5.936 | 3.931 | 5.555 | — | — | — |
| v.source | 1.609 (-60.92%) | 2.218 (-62.63%) | 1.516 (-61.43%) | 2.566 (-53.80%) | 98/0/2 | 99/0/1 | 100/0/0 |
| previous.source | 2.117 (-48.57%) | 3.306 (-44.31%) | 2.035 (-48.22%) | 4.184 (-24.68%) | 98/0/2 | 98/0/2 | 100/0/0 |
| linked.source | 5.318 (+29.20%) | 7.717 (+30.01%) | 5.207 (+32.47%) | 6.219 (+11.95%) | 14/0/86 | 4/0/96 | 0/0/100 |
| expo.source | 6.023 (+46.31%) | 8.000 (+34.76%) | 5.921 (+50.64%) | 5.494 (-1.09%) | 5/0/95 | 5/0/95 | 70/1/29 |
| node | 28.069 (+581.88%) | 34.245 (+476.89%) | 31.095 (+691.02%) | 50.195 (+803.66%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.168 | 3.074 | 2.095 | 3.918 | — | — | — |
| v.vib | 1.557 (-28.19%) | 2.328 (-24.28%) | 1.476 (-29.55%) | 2.289 (-41.58%) | 90/0/10 | 93/0/7 | 100/0/0 |
| previous.vib | 2.019 (-6.88%) | 2.981 (-3.03%) | 1.927 (-7.97%) | 3.986 (+1.74%) | 69/0/31 | 70/0/30 | 28/0/72 |
| linked.ibc | 2.983 (+37.58%) | 4.233 (+37.69%) | 2.906 (+38.74%) | 5.973 (+52.44%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.ibc | 3.687 (+70.08%) | 5.033 (+63.71%) | 3.635 (+73.57%) | 3.922 (+0.10%) | 3/0/97 | 4/0/96 | 45/8/47 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 173.707 | 316.308 |
| v | 14.051 (-91.91%) | 23.014 (-92.72%) |
| v.no-memo | 121.660 (-29.96%) | 254.426 (-19.56%) |
| linked | 234.802 (+35.17%) | 348.104 (+10.05%) |
| node | 20.124 (-88.41%) | 47.320 (-85.04%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 23.735 | 94.520 | — |
| vCli | 10,000 | 21.262 (-10.42%) | 72.427 (-23.37%) | 39/0/61 |
| linkedMcp | 10,000 | 86.623 | 219.123 | — |
| vMcp | 10,000 | 76.588 (-11.58%) | 222.288 (+1.44%) | 80/0/20 |
| expoMiss | 100 | 7,557.053 | 10,276.602 | — |
| vMiss | 100 | 4,150.757 (-45.07%) | 5,608.542 (-45.42%) | 99/0/1 |
| expoHit | 100 | 3,906.183 | 5,059.407 | — |
| vHit | 100 | 420.716 (-89.23%) | 783.658 (-84.51%) | 100/0/0 |
| expoReplay | 100 | 3,829.335 | 5,048.496 | — |
| vReplay | 100 | 370.051 (-90.34%) | 762.716 (-84.89%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
