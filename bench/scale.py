#!/usr/bin/env python3
"""Measure checkout work per launch across batch sizes using the same source."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import random
import shutil
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from run import EXPO, EXPOC, FLAGS, HERE, POLICY, QUOTE, ROOT, SEED, V, observe, run, save_csv, sha, summarize

SIZES = (1, 50, 100, 200, 300, 400, 500, 1000, 2500, 5000)


def sweep(out, quick=False):
    node = shutil.which('node')
    if not node:
        raise SystemExit('Node 24 required')
    os.environ['IBEX3_FEEDBACK'] = 'off'
    for key in ('NODE_OPTIONS', 'NODE_COMPILE_CACHE'):
        os.environ.pop(key, None)
    warmups, rounds = (1, 2) if quick else (5, 30)
    seed = SEED + 1
    order = random.Random(seed)
    rows, jobs = [], []
    meta = dict(utc=datetime.now(timezone.utc).isoformat(), seed=seed, warmups=warmups,
                rounds=rounds, sizes=SIZES, policy=sha(POLICY), template=sha(HERE/'workloads/batch.js'),
                binaries={p.name:sha(p) for p in [V, EXPOC, EXPO, Path(node)]})
    with TemporaryDirectory(prefix='ibex-scale-') as folder:
        tmp = Path(folder)
        observer = tmp / 'observe'
        run('cc', '-O2', '-Wall', '-Wextra', HERE/'observe.c', '-o', observer)
        template = (HERE/'workloads/batch.js').read_text()
        if template.count('i < 500;') != 1:
            raise ValueError('Check batch loop bound')
        for size in SIZES:
            source, ibc = tmp/f'batch-{size}.js', tmp/f'batch-{size}.ibc'
            source.write_text(POLICY.read_text() + '\n' + template.replace('i < 500;', f'i < {size};'))
            run(EXPOC, source, '-o', ibc)
            commands = {'v.source': [V, '--engine', 'v', source],
                        'expo.source': [V, '--engine', 'expo', source],
                        'expo.direct': [EXPO, *FLAGS, ibc],
                        'node': [node, source]}
            jobs.extend((size, mode, command) for mode, command in commands.items())
        for index in range(-warmups, rounds):
            order.shuffle(jobs)
            for size, mode, command in jobs:
                wall, cpu, rss = observe(observer, command, str(QUOTE * size))
                if index >= 0:
                    rows.append(dict(phase='scale', work=size, mode=mode, sample=index+1,
                                     operations=1, wall_ns=wall, cpu_us=cpu, rss_kib=rss))
            if index >= 0 and (index + 1) % 10 == 0:
                print(f'Batch rounds complete: {index+1}/{rounds}', flush=True)
    out.mkdir(parents=True, exist_ok=True)
    meta['end_utc'] = datetime.now(timezone.utc).isoformat()
    (out/'scale-environment.json').write_text(json.dumps(meta, indent=2)+'\n')
    save_csv(out/'scale-samples.csv', rows)
    save_csv(out/'scale-summary.csv', list(summarize(rows)))
    print(f'Validated {len(rows)} batch timings. Results in {out}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=Path('benchmark-results'))
    parser.add_argument('--quick', action='store_true')
    args = parser.parse_args()
    destination = args.out.resolve()
    os.chdir(ROOT)
    sweep(destination, args.quick)
