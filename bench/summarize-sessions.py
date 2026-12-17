"""Pool comparable JSON samples from one or more fresh session benchmark runs."""
import csv
import json
import math
from pathlib import Path
from statistics import median
import sys

if len(sys.argv) < 2:
    raise SystemExit("Usage: python3 bench/summarize-sessions.py results/sessions*.json")

runs = [json.loads(Path(name).read_text()) for name in sys.argv[1:]]
first = runs[0]
for r in runs:
    for key in ('machine', 'node', 'sha256', 'sourceHash', 'rounds', 'warmups',
                'quick', 'callsPerSessionRound', 'expected', 'heapMiB'):
        if r[key] != first[key]:
            raise SystemExit(f"Incompatible runs for {key}")
    if r['measurements'].keys() != first['measurements'].keys():
        raise SystemExit("Different modes")

out = csv.writer(sys.stdout)
out.writerow(['mode', 'runs', 'calls', 'median_us', 'p95_us', 'min_run_median_us', 'max_run_median_us'])
for name in sorted(first['measurements']):
    samples, medians = [], []
    for run in runs:
        measurement = run['measurements'][name]
        rounds = measurement['elapsedNs']
        sums = measurement['checksums']
        count = measurement['callsPerRound']
        if len(rounds) != run['rounds'] or len(sums) != len(rounds):
            raise SystemExit(f"Incomplete rounds for {name}")
        for batch, checksum in zip(rounds, sums):
            if len(batch) != count or min(batch) <= 0 or checksum != count * run['expected']:
                raise SystemExit(f"Invalid round for {name}")
        times = [ns for batch in rounds for ns in batch]
        samples.extend(times)
        medians.append(median(times))
    samples.sort()
    p95 = samples[math.ceil(len(samples) * .95) - 1]
    out.writerow([name, len(runs), len(samples), median(samples)/1000, p95/1000,
                  min(medians)/1000, max(medians)/1000])
