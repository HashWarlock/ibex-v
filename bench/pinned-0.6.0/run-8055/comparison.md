# Ibex V 0.6.0 benchmark comparison

Measured 2026-12-14T04:19:45.643806+00:00 on AMD EPYC 9V74 80-Core Processor with V 0.5.3 c53fad0, Node v24.22.3 and ibex3 0.1.0 (ibc v2). Previous Ibex V was 0.5.0.

Verified 5,500 CLI launches or pipelines, 500 embedded batches and 40,600 worker requests against their summaries. Worker binary hashes, policy and checksums match the recorded run.

## CLI across workloads

The four metrics count workload wins/ties/losses against the named reference. Wall pairs count all observations across workloads. The last column groups the 100 measured rounds by wall-time W/T/L across 5 workloads. Each cell shows W/T/L × rounds.

| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| v.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 494/0/6 | 4/0/1 × 6, 5/0/0 × 94 |
| previous.source | expo.pipeline | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 495/0/5 | 4/0/1 × 5, 5/0/0 × 95 |
| linked.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 33/0/467 | 0/0/5 × 72, 1/0/4 × 24, 2/0/3 × 3, 3/0/2 × 1 |
| expo.source | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 3/2/0 | 20/0/480 | 0/0/5 × 80, 1/0/4 × 20 |
| node | expo.pipeline | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/500 | 0/0/5 × 100 |
| v.vib | expo.direct | 5/0/0 | 5/0/0 | 5/0/0 | 5/0/0 | 459/0/41 | 2/0/3 × 1, 3/0/2 × 8, 4/0/1 × 22, 5/0/0 × 69 |
| previous.vib | expo.direct | 5/0/0 | 4/0/1 | 5/0/0 | 5/0/0 | 453/0/47 | 2/0/3 × 1, 3/0/2 × 8, 4/0/1 × 28, 5/0/0 × 63 |
| linked.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 0/0/5 | 40/0/460 | 0/0/5 × 66, 1/0/4 × 28, 2/0/3 × 6 |
| expo.ibc | expo.direct | 0/0/5 | 0/0/5 | 0/0/5 | 2/2/1 | 26/0/474 | 0/0/5 × 77, 1/0/4 × 20, 2/0/3 × 3 |

## CLI per launch

5 warmups, then 100 rounds. Ibex flags were `--fuel 1000000 --seed 1 --now-ms 0 --max-heap-mb 32`. The first row of each group is its reference. Negative percentages mean a lower cost. CPU and peak RSS are medians. The final three columns count paired rounds.

### quote

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.033 | 4.644 | 2.887 | 5.141 | — | — | — |
| v.source | 1.303 (-57.04%) | 2.515 (-45.84%) | 1.177 (-59.23%) | 2.348 (-54.33%) | 98/0/2 | 98/0/2 | 100/0/0 |
| previous.source | 1.330 (-56.16%) | 1.724 (-62.87%) | 1.252 (-56.63%) | 2.402 (-53.27%) | 99/0/1 | 99/0/1 | 100/0/0 |
| linked.source | 4.406 (+45.25%) | 5.750 (+23.80%) | 4.301 (+48.96%) | 6.055 (+17.78%) | 5/0/95 | 3/0/97 | 0/0/100 |
| expo.source | 4.832 (+59.30%) | 6.103 (+31.41%) | 4.583 (+58.76%) | 5.133 (-0.15%) | 3/0/97 | 2/0/98 | 46/8/46 |
| node | 25.780 (+749.95%) | 34.239 (+637.24%) | 25.113 (+769.86%) | 42.574 (+728.19%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.444 | 2.747 | 1.377 | 3.684 | — | — | — |
| v.vib | 1.182 (-18.17%) | 1.516 (-44.81%) | 1.100 (-20.09%) | 2.168 (-41.15%) | 87/0/13 | 91/0/9 | 100/0/0 |
| previous.vib | 1.282 (-11.24%) | 1.615 (-41.23%) | 1.196 (-13.11%) | 2.277 (-38.18%) | 82/0/18 | 84/0/16 | 100/0/0 |
| linked.ibc | 2.220 (+53.75%) | 3.245 (+18.12%) | 2.138 (+55.29%) | 5.828 (+58.22%) | 8/0/92 | 2/0/98 | 0/0/100 |
| expo.ibc | 2.739 (+89.66%) | 3.889 (+41.55%) | 2.618 (+90.19%) | 3.680 (-0.11%) | 8/0/92 | 1/0/99 | 51/9/40 |

### batch

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.242 | 4.614 | 3.045 | 5.143 | — | — | — |
| v.source | 1.319 (-59.33%) | 2.139 (-53.64%) | 1.212 (-60.19%) | 2.469 (-51.99%) | 98/0/2 | 99/0/1 | 100/0/0 |
| previous.source | 1.375 (-57.60%) | 2.010 (-56.43%) | 1.290 (-57.63%) | 2.652 (-48.42%) | 96/0/4 | 98/0/2 | 100/0/0 |
| linked.source | 4.449 (+37.23%) | 6.689 (+44.97%) | 4.351 (+42.90%) | 6.051 (+17.66%) | 7/0/93 | 3/0/97 | 0/0/100 |
| expo.source | 4.919 (+51.73%) | 7.030 (+52.36%) | 4.771 (+56.69%) | 5.129 (-0.27%) | 5/0/95 | 2/0/98 | 48/9/43 |
| node | 26.683 (+723.12%) | 33.387 (+623.61%) | 26.143 (+758.70%) | 44.949 (+774.06%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.515 | 2.061 | 1.442 | 3.688 | — | — | — |
| v.vib | 1.202 (-20.64%) | 1.580 (-23.34%) | 1.113 (-22.84%) | 2.359 (-36.02%) | 87/0/13 | 88/0/12 | 100/0/0 |
| previous.vib | 1.318 (-13.01%) | 2.193 (+6.39%) | 1.228 (-14.90%) | 2.402 (-34.85%) | 85/0/15 | 87/0/13 | 100/0/0 |
| linked.ibc | 2.276 (+50.23%) | 3.116 (+51.17%) | 2.179 (+51.02%) | 5.824 (+57.94%) | 5/0/95 | 2/0/98 | 0/0/100 |
| expo.ibc | 2.762 (+82.38%) | 4.164 (+102.01%) | 2.634 (+82.60%) | 3.688 (+0.00%) | 2/0/98 | 0/0/100 | 45/7/48 |

### arithmetic

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.586 | 5.202 | 3.442 | 5.016 | — | — | — |
| v.source | 1.358 (-62.13%) | 2.120 (-59.25%) | 1.281 (-62.79%) | 2.352 (-53.12%) | 100/0/0 | 100/0/0 | 100/0/0 |
| previous.source | 1.407 (-60.77%) | 2.203 (-57.65%) | 1.324 (-61.54%) | 2.527 (-49.61%) | 100/0/0 | 99/0/1 | 100/0/0 |
| linked.source | 4.936 (+37.63%) | 7.498 (+44.15%) | 4.748 (+37.92%) | 6.062 (+20.87%) | 7/0/93 | 5/0/95 | 0/0/100 |
| expo.source | 5.356 (+49.35%) | 8.730 (+67.83%) | 5.192 (+50.84%) | 5.016 (+0.00%) | 4/0/96 | 1/0/99 | 48/7/45 |
| node | 27.158 (+657.27%) | 34.885 (+570.65%) | 26.643 (+673.94%) | 45.074 (+798.68%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.185 | 3.527 | 2.034 | 3.602 | — | — | — |
| v.vib | 1.278 (-41.51%) | 1.803 (-48.88%) | 1.202 (-40.88%) | 2.109 (-41.43%) | 99/0/1 | 99/0/1 | 100/0/0 |
| previous.vib | 1.411 (-35.41%) | 2.538 (-28.04%) | 1.313 (-35.45%) | 2.277 (-36.77%) | 94/0/6 | 99/0/1 | 100/0/0 |
| linked.ibc | 2.850 (+30.43%) | 4.797 (+36.02%) | 2.759 (+35.64%) | 5.828 (+61.82%) | 9/0/91 | 3/0/97 | 0/0/100 |
| expo.ibc | 3.277 (+49.99%) | 4.904 (+39.06%) | 3.158 (+55.26%) | 3.652 (+1.41%) | 6/0/94 | 0/0/100 | 37/11/52 |

### json

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.335 | 4.482 | 3.209 | 5.195 | — | — | — |
| v.source | 1.338 (-59.87%) | 2.345 (-47.67%) | 1.265 (-60.58%) | 2.590 (-50.15%) | 98/0/2 | 99/0/1 | 100/0/0 |
| previous.source | 1.400 (-58.02%) | 1.768 (-60.56%) | 1.321 (-58.82%) | 2.652 (-48.95%) | 100/0/0 | 100/0/0 | 100/0/0 |
| linked.source | 4.821 (+44.58%) | 7.258 (+61.93%) | 4.577 (+42.65%) | 6.188 (+19.10%) | 7/0/93 | 4/0/96 | 0/0/100 |
| expo.source | 5.126 (+53.72%) | 6.898 (+53.89%) | 5.005 (+55.98%) | 5.195 (+0.00%) | 3/0/97 | 1/0/99 | 51/6/43 |
| node | 26.459 (+693.47%) | 30.810 (+587.38%) | 25.870 (+706.17%) | 44.949 (+765.19%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 1.759 | 3.224 | 1.667 | 3.959 | — | — | — |
| v.vib | 1.219 (-30.66%) | 2.199 (-31.79%) | 1.151 (-30.97%) | 2.570 (-35.08%) | 94/0/6 | 96/0/4 | 100/0/0 |
| previous.vib | 1.294 (-26.42%) | 1.834 (-43.11%) | 1.212 (-27.29%) | 2.652 (-33.00%) | 95/0/5 | 95/0/5 | 100/0/0 |
| linked.ibc | 2.556 (+45.36%) | 3.577 (+10.95%) | 2.465 (+47.83%) | 6.070 (+53.33%) | 14/0/86 | 7/0/93 | 0/0/100 |
| expo.ibc | 2.999 (+70.55%) | 4.701 (+45.82%) | 2.876 (+72.47%) | 3.957 (-0.05%) | 6/0/94 | 2/0/98 | 47/12/41 |

### batch5000

| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **expo.pipeline** | 3.687 | 5.699 | 3.522 | 5.129 | — | — | — |
| v.source | 1.346 (-63.50%) | 1.717 (-69.88%) | 1.242 (-64.76%) | 2.461 (-52.02%) | 100/0/0 | 100/0/0 | 100/0/0 |
| previous.source | 1.371 (-62.82%) | 2.819 (-50.54%) | 1.281 (-63.63%) | 2.652 (-48.29%) | 100/0/0 | 100/0/0 | 100/0/0 |
| linked.source | 5.075 (+37.64%) | 7.768 (+36.32%) | 4.849 (+37.66%) | 6.059 (+18.13%) | 7/0/93 | 4/0/96 | 0/0/100 |
| expo.source | 5.413 (+46.81%) | 7.348 (+28.94%) | 5.321 (+51.04%) | 5.125 (-0.08%) | 5/0/95 | 4/0/96 | 53/2/45 |
| node | 28.868 (+683.04%) | 43.498 (+663.28%) | 28.032 (+695.81%) | 45.199 (+781.26%) | 0/0/100 | 0/0/100 | 0/0/100 |
| **expo.direct** | 2.028 | 3.037 | 1.931 | 3.688 | — | — | — |
| v.vib | 1.233 (-39.17%) | 2.434 (-19.85%) | 1.155 (-40.23%) | 2.355 (-36.12%) | 92/0/8 | 93/0/7 | 100/0/0 |
| previous.vib | 1.304 (-35.70%) | 1.825 (-39.92%) | 1.222 (-36.73%) | 2.402 (-34.85%) | 97/0/3 | 98/0/2 | 100/0/0 |
| linked.ibc | 2.924 (+44.22%) | 4.637 (+52.67%) | 2.773 (+43.57%) | 5.801 (+57.31%) | 4/0/96 | 1/0/99 | 0/0/100 |
| expo.ibc | 3.361 (+65.74%) | 4.936 (+62.53%) | 3.251 (+68.31%) | 3.688 (+0.00%) | 4/0/96 | 2/0/98 | 52/4/44 |

## Embedded quote

Against direct Expo in Rust, after 10 warmup batches. Each of 100 measured batches contains 1,000 calls.

| Host | Median ns/call | p95 ns/call |
| --- | ---: | ---: |
| expo | 182.525 | 306.984 |
| v | 15.152 (-91.70%) | 36.033 (-88.26%) |
| v.no-memo | 35.192 (-80.72%) | 60.920 (-80.16%) |
| linked | 242.253 (+32.72%) | 437.597 (+42.55%) |
| node | 15.058 (-91.75%) | 19.168 (-93.76%) |

## Worker quote

100 rounds after 5 warmups. Each V mode uses the reference directly above it. CLI and MCP use persistent processes. Hit and miss refer to the MCP bytecode cache.

| Worker | Requests | Median µs | p95 µs | Round W/T/L |
| --- | ---: | ---: | ---: | ---: |
| nodeCli | 10,000 | 15.934 | 46.188 | — |
| vCli | 10,000 | 9.214 (-42.17%) | 20.471 (-55.68%) | 100/0/0 |
| linkedMcp | 10,000 | 48.852 | 149.120 | — |
| vMcp | 10,000 | 22.704 (-53.52%) | 75.011 (-49.70%) | 100/0/0 |
| expoMiss | 100 | 5,723.898 | 7,486.920 | — |
| vMiss | 100 | 3,316.544 (-42.06%) | 4,178.799 (-44.19%) | 100/0/0 |
| expoHit | 100 | 2,979.380 | 4,037.179 | — |
| vHit | 100 | 228.568 (-92.33%) | 480.541 (-88.10%) | 100/0/0 |
| expoReplay | 100 | 2,984.247 | 3,967.567 | — |
| vReplay | 100 | 194.657 (-93.48%) | 337.279 (-91.50%) | 100/0/0 |

## Interpretation

- Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.
- Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. The p95 compares two nearest-rank percentiles, so it has no per-round win count.
- Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.
- RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.
- Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.
- Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.
- These descriptive results cover one host and workload set. Round order, scheduling and reuse can affect timing. Small differences and tail percentiles do not establish a repeatable lead.
