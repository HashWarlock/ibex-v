#!/usr/bin/env python3
"""Pool raw samples only after validating all runs and executable identities."""
import json
from pathlib import Path
import sys
from statistics import median

from run import save_csv, summarize
from compare import read_csv, p95
from targets import audit


def aggregate(folder):
    runs = sorted(folder.glob('run-*'))
    if not runs:
        raise ValueError('Expected run directories')
    summary = audit(runs)
    rows, worker, varying = [], {}, {}
    for path in runs:
        for row in read_csv(path / 'samples.csv'):
            for key in ('sample','operations','wall_ns','cpu_us','rss_kib'):
                if row[key] != '':
                    row[key] = int(row[key])
            row['run'] = path.name
            rows.append(row)
        s = json.loads((path / 'sessions.json').read_text())
        for mode, data in s['measurements'].items():
            worker.setdefault(mode, []).extend(t for batch in data['elapsedNs'] for t in batch)
        v = json.loads((path / 'varying.json').read_text())
        for mode, data in v['samples'].items():
            for name in ['coldNs','firstNs','hotNs']:
                n = v['metadata']['callsPerBatch'] if name == 'hotNs' else 1
                varying.setdefault(mode, {}).setdefault(name, []).extend(t / n for t in data[name])
    save_csv(folder / 'samples.csv', rows)
    save_csv(folder / 'summary.csv', sorted(summarize(rows),
             key=lambda row: (row['phase'], row['work'], row['mode'])))

    def stats(values):
        return dict(samples=len(values), medianNs=median(values), p95Ns=p95(values))

    summary['workers'] = {k: stats(t) for k, t in worker.items()}
    summary['changing'] = {k:{name:stats(t) for name,t in times.items()} for k,times in varying.items()}
    # Preserve the units of the raw observer, even for very small differences.
    detail = []
    for run, item in [*summary['runs'].items(), ('pooled', summary['pooled'])]:
        for row in item['metrics']:
            mode = row['mode']
            reference = {'v.source':'Expo compiler + VM', 'v.vib':'Expo VM',
                         'embedded':'Expo Rust host', 'varying':'Expo Rust host',
                         'mcp':'Expo linked VM' if row['workload']=='vMcp' else 'Expo via MCP'}[mode]
            unit = {'wall':'ns','cpu':'us','rss':'KiB'}[row['channel']]
            detail.append(dict(run=run, comparison=reference, unit=unit,
                               primary=row['metric'] in ('median','p95'), **row))
    save_csv(folder / 'targets.csv', detail)
    save_csv(folder / 'consistency.csv', [
        dict(run=run, unit={'wall':'ns', 'cpu':'us', 'rss':'KiB'}[p['channel']], **p)
        for run,item in [*summary['runs'].items(), ('pooled',summary['pooled'])]
        for p in item['paired']])
    (folder / 'targets.json').write_text(json.dumps(summary,indent=2)+'\n')
    for label, item in [*summary['runs'].items(),('pooled',summary['pooled'])]:
        print(f"{label} met {item['met']}/{item['total']} latency, CPU and RSS targets. Every observation passed: {item['strict']}")
        for m in item['metrics']:
            if not m['met'] and m['metric'] in ('p95','median'):
                print('   ', m['mode'],m['workload'],m['channel'],m['metric'], m['v'], 'vs', m['expo'])


if __name__ == '__main__':
    aggregate(Path(sys.argv[1]))
