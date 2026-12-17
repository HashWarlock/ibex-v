#!/usr/bin/env python3
"""Compare two scheduling policies without pooling samples across them."""
import argparse
import csv
import json
from pathlib import Path
import sys

if __package__:
    from .targets import audit, require
else:
    from targets import audit, require

LABELS = {'v.source': 'Source', 'v.vib': 'Bytecode', 'embedded': 'Fixed calls',
          'varying': 'Changing inputs', 'mcp': 'MCP'}
UNIT = {'wall': 'ns', 'cpu': 'us', 'rss': 'KiB'}


def fixtures(env):
    # Bytecode embeds the absolute source path from the per-run scratch
    # directory. Compare source bytes and expected output across processes.
    return {k: (row['source'], row['expected']) for k, row in env['fixtures'].items()}


def verified(folder):
    runs = sorted(folder.glob("run-*"))
    require(len(runs) == 3, 'Expected three runs')
    result = audit(runs)
    saved = json.loads((folder / 'targets.json').read_text())
    require(all(saved[k] == v for k, v in result.items()), 'Score changed since aggregation')
    envs = [json.loads((d / 'environment.json').read_text()) for d in runs]
    require(all(e['allowed_cpus'] == envs[0]['allowed_cpus'] for e in envs), 'CPU sets differ')
    require(all(fixtures(e) == fixtures(envs[0]) for e in envs), 'Guest source or output changed')
    require(len({e['seed'] for e in envs}) == len(runs), 'Launch order repeated')
    return result, envs


def compare(normal, single):
    results, full = verified(normal)
    control, fixed = verified(single)
    require(len(full[0]['allowed_cpus']) > 1 and len(fixed[0]['allowed_cpus']) == 1,
            'Expected a multi-CPU default and single-CPU control')
    require(fixed[0]['allowed_cpus'][0] in full[0]['allowed_cpus'], 'Invalid CPU for control')
    for a, b in zip(full, fixed, strict=True):
        require(fixtures(a) == fixtures(b), 'Guest source or output differs across schedules')
        for field in ('seed','binaries','cpu','cpu_max','memory_max','scripts','policy_sha256',
                      'rounds','warmups','cli_flags','embedded_iterations','embedded_warmups'):
            require(a[field] == b[field], f'Unexpected change in {field}')
    for run in results['runs']:
        for file, key in [('varying.json', 'metadata'), ('sessions.json', None)]:
            a, b = (json.loads((d / run / file).read_text()) for d in (normal, single))
            if key:
                a, b = a[key], b[key]
            require(a['sha256'] == b['sha256'], f'Hosts or workload changed for {file}')
    rows = []
    for label, suite in [('default', results), ('single_cpu', control)]:
        for run, data in [*suite['runs'].items(), ('pooled', suite['pooled'])]:
            print(f"{label} {run}   {data['met']}/{data['total']} primary   "
                  f"{data['distribution_met']}/{data['distribution_total']} with spread   "
                  f"strict {data['strict']}", file=sys.stderr)
            for entry in data['metrics']:
                row = dict(schedule=label, run=run, test=LABELS[entry['mode']],
                           primary=entry['metric'] in ('median','p95'), unit=UNIT[entry['channel']])
                row.update(entry)
                rows.append(row)
    return rows


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('default', type=Path)
    parser.add_argument('single_cpu', type=Path)
    args = parser.parse_args()
    entries = compare(args.default, args.single_cpu)
    writer = csv.DictWriter(sys.stdout, fieldnames=list(entries[0]))
    writer.writeheader()
    writer.writerows(entries)
