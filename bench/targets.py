#!/usr/bin/env python3
"""Audit a set of repeated runs. Use --strict to reject even one slower observation."""
import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
from statistics import median

if __package__:
    from .compare import compare, p95, read_samples, require
    from .varying.run import stats, make_tape
else:
    from compare import compare, p95, read_samples, require
    from varying.run import stats, make_tape
from tempfile import TemporaryDirectory

WORK = {'quote': 'One quote', 'batch': '500 quotes', 'batch5000': '5,000 quotes',
        'arithmetic': 'Arithmetic', 'json': 'JSON orders'}


def read(folder):
    checked = compare(folder)
    env = checked['environment']
    sessions = json.loads((folder / 'sessions.json').read_text())
    var = json.loads((folder / 'varying.json').read_text())
    require(not env['quick'] and not sessions['quick'], 'Need full runs')
    _, samples = read_samples(folder, env)
    data = {}
    for mode, base in [('v.source', 'expo.pipeline'), ('v.vib', 'expo.direct')]:
        for key in WORK:
            pair = [samples['cli', key, x] for x in (mode, base)]
            for i, kind in enumerate(['wall', 'cpu', 'rss']):
                data[mode, key, kind] = [list(row[i]) for row in pair]
    for mode in ['v', 'v.no-memo']:
        data['embedded', mode, 'wall'] = [list(samples['embedded', 'quote', k][0]) for k in (mode, 'expo')]
    for mode, base in [('vMcp','linkedMcp'),('vMiss','expoMiss'),('vHit','expoHit'),('vReplay','expoReplay')]:
        data['mcp',mode,'wall'] = [[v for batch in sessions['measurements'][k]['elapsedNs'] for v in batch]
                                  for k in (mode,base)]
    meta = var['metadata']
    rounds = env['rounds']
    require(meta['rounds'] == sessions['rounds'] == rounds, 'Run sizes differ')
    for key, exe in [('vCompiler','current'),('expoCompiler','ibex3c')]:
        require(meta['sha256'][key] == env['binaries'][exe]['sha256'], 'Varying compiler mismatch')
    with TemporaryDirectory() as tmp:
        tape = Path(tmp) / 'tape'
        calls = meta['callsPerBatch']
        prices = make_tape(tape, calls)
        require(hashlib.sha256(tape.read_bytes()).hexdigest() == meta['sha256']['tape'], 'Input tape changed')
        start = meta['warmups']
        require(meta['expectedChecksum'] == sum(prices), 'Invalid oracle checksum')
    for k, batch in var['samples'].items():
        require(batch['coldPrices'] == prices[start:start + rounds], 'First-call result mismatch')
        require(batch['checksums'] == [sum(prices)] * rounds, 'Varying checksum mismatch')
        for field, label, scale in [('firstNs','first',1),('coldNs','cold',1),('hotNs','hotPerCall',calls)]:
            times = batch[field]
            require(len(times) == rounds and all(type(t) is int and t > 0 for t in times), 'Invalid timings')
            require(var['summaryNs'][k][label] == stats(times,scale), 'Varying statistics mismatch')
    for label, field, scale in [('first','firstNs',1),('cold','coldNs',1),('hot','hotNs',calls)]:
        data['varying',label,'wall'] = [[v / scale for v in var['samples'][k][field]] for k in ('v','expo')]
    return data, env, meta['sha256']


def score(data):
    metrics, pairs = [], []
    for (mode, workload, channel), (native, expo) in data.items():
        checks = [('median',median)]
        if channel == 'wall':
            checks.append(('p95',p95))
            if mode in ('v.source','v.vib','embedded'):
                checks.extend([('min',min),('max',max)])
            if mode != 'mcp':
                def mad(times):
                    mid = median(times)
                    return median(abs(v-mid) for v in times)
                checks.append(('mad',mad))
        for name, calc in checks:
            v, ref = calc(native), calc(expo)
            metrics.append(dict(mode=mode, workload=workload, channel=channel, metric=name, v=v, expo=ref,
                                met=v <= ref, delta_pct=100*(v/ref-1) if ref else None))
        deltas = [a - b for a,b in zip(native,expo,strict=True)]
        losses = sum(delta > 0 for delta in deltas)
        worst = max(deltas)
        pairs.append(dict(mode=mode, workload=workload, channel=channel,
                          n=len(native), losses=losses, ties=deltas.count(0),
                          worst_index=deltas.index(worst), worst_delta=worst))
    # Check all observations, including unpaired hosts, without claiming
    # independent batches happened at the same time.
    primary = [m for m in metrics if m['metric'] in ('median','p95')]
    return dict(met=sum(m['met'] for m in primary), total=len(primary),
                strict=all(m['met'] for m in metrics) and
                all(p['losses'] == 0 for p in pairs),
                distribution_met=sum(m['met'] for m in metrics),distribution_total=len(metrics),
                metrics=metrics, paired=pairs)


def audit(paths):
    pooled = defaultdict(lambda: [[],[]])
    runs, baseline = {}, None
    for p in paths:
        data,env,hashes = read(p)
        identity = env['binaries'], env['policy_sha256'], env['cli_flags'], hashes
        require(baseline is None or baseline == identity, 'Cannot pool different binaries or inputs')
        baseline = identity
        require(p.name not in runs, 'Duplicate run')
        runs[p.name] = score(data)
        for key, pair in data.items():
            for bucket,values in zip(pooled[key],pair,strict=True):
                bucket.extend(values)
    return dict(runs=runs, pooled=score(pooled))


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dirs',type=Path,nargs='+')
    parser.add_argument('--strict',action='store_true',help='Fail on any sample or distribution loss')
    args=parser.parse_args()
    report=audit(args.dirs)
    print(json.dumps(report,indent=2))
    if args.strict and not all(x['strict'] for x in [*report['runs'].values(),report['pooled']]):
        raise SystemExit(1)
