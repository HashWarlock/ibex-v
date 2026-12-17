#!/usr/bin/env python3
"""Audit parity.py and session.mjs results without running the benchmark.

    python3 bench/compare.py bench/results-0.4.0 > comparison.md
    python3 bench/compare.py bench/results-0.4.0 --json > comparison.json

The input directory must contain samples.csv, summary.csv, environment.json
and sessions.json. Published statistics are checked against the raw timings.
"""
import argparse
import csv
import hashlib
import json
import math
from collections import Counter, defaultdict
from itertools import chain
from pathlib import Path
from statistics import median

CLI = {
    'expo.pipeline': ('v.source', 'previous.source', 'linked.source', 'expo.source', 'node'),
    'expo.direct': ('v.vib', 'previous.vib', 'linked.ibc', 'expo.ibc'),
}
EMBEDDED = ('expo', 'v', 'v.no-memo', 'linked', 'node')
WORKERS = {'nodeCli': 'vCli', 'linkedMcp': 'vMcp', 'expoMiss': 'vMiss', 'expoHit': 'vHit'}
METRICS = ('median_ms', 'p95_ms', 'median_cpu_ms', 'median_peak_mib')
NOTES = [
    'Deltas are (mode / reference − 1) × 100. Lower is better. W/T/L counts use exact unrounded values.',
    'Each CLI pair shares a workload and shuffled round. Wall, CPU and RSS compare individual launches. '
    'The p95 compares two nearest-rank percentiles, so it has no per-round win count.',
    'Source uses the bare Expo compiler plus VM as reference. Wall and CPU sum both processes and '
    'RSS takes the larger peak. Bytecode uses the bare VM on existing IBC. The wrappers include their own startup.',
    'RSS is the Linux process high-water mark in MiB. It cannot establish total concurrent memory or guest heap use.',
    'Embedded hosts ran in separate blocks. Each observation is a batch average for an identical input. '
    'V can reuse a result by default. v.no-memo executes each call. Host APIs and JIT behavior differ.',
    'Worker percentiles use individual serialized requests including JSON and IPC. Pair counts use round '
    'medians. Setup and cache clears are excluded. Each cache miss precedes its hit. Worker process reuse varies by release and engine.',
    'These descriptive results cover one host and workload set. Round order, scheduling and reuse can '
    'affect timing. Small differences and tail percentiles do not establish a repeatable lead.',
]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def p95(values):
    return sorted(values)[(95 * len(values) - 1) // 100]


def paired(values, reference):
    """Strictly compare matched observations, preserving exact ties."""
    outcomes = Counter((a > b) - (a < b) for a, b in zip(values, reference, strict=True))
    return dict(wins=outcomes[-1], ties=outcomes[0], losses=outcomes[1])


def delta(row, reference, metrics):
    return {k: (row[k] / reference[k] - 1) * 100 if reference[k] else None for k in metrics}


def verify_stats(name, expected, observed):
    for key, value in expected.items():
        actual = observed[key]
        valid = actual == '' if value is None else math.isclose(
            float(actual), value, rel_tol=1e-12, abs_tol=1e-15)
        require(valid, f'{name} {key} mismatch, computed {value}, recorded {actual}')


def read_csv(path):
    with path.open(newline='') as stream:
        yield from csv.DictReader(stream)


def read_samples(folder, env):
    groups = defaultdict(dict)
    rounds, calls = env['rounds'], env['embedded_iterations']
    require(rounds > 0 and calls > 0 and env['fixtures'], 'Empty benchmark')
    require(sorted(env['embedded_order']) == sorted(EMBEDDED), 'Unexpected embedded host order')
    expected = {('cli', work, mode) for work in env['fixtures']
                for ref, modes in CLI.items() for mode in (ref, *modes)}
    expected.update(('embedded', 'quote', mode) for mode in EMBEDDED)
    for r in read_csv(folder / 'samples.csv'):
        key = r['phase'], r['work'], r['mode']
        group, i = groups[key], int(r['sample'])
        require(key in expected, f'Unknown sample group {key}')
        require(1 <= i <= rounds and i not in group, f'Invalid or duplicate round {i} for {key}')
        cli = r['phase'] == 'cli'
        count = 1 if cli else calls
        wall = int(r['wall_ns'])
        require(int(r['operations']) == count and wall > 0, f'Invalid operations or latency for {key}')
        if cli:
            cpu, rss = int(r['cpu_us']), int(r['rss_kib'])
            require(cpu >= 0 and rss > 0, f'Invalid CPU or RSS for {key}')
            group[i] = (wall, cpu, rss)
        else:
            require(r['cpu_us'] == r['rss_kib'] == '', f'Unexpected embedded CPU or RSS for {key}')
            group[i] = (wall / count,)

    series, stats = {}, {}
    for key in sorted(expected):
        require(len(groups[key]) == rounds, f'Missing rounds for {key}')
        # Pair by the recorded sample index. File order is intentionally shuffled.
        series[key] = list(zip(*(groups[key][i] for i in range(1, rounds + 1))))
        wall, *resources = series[key]
        center = median(wall)
        stats[key] = dict(n=rounds, operations_per_round=1 if resources else calls,
                          median_ms=center / 1e6, p95_ms=p95(wall) / 1e6,
                          min_ms=min(wall) / 1e6, max_ms=max(wall) / 1e6,
                          median_abs_deviation_ms=median(abs(x - center) for x in wall) / 1e6,
                          median_cpu_ms=median(resources[0]) / 1000 if resources else None,
                          median_peak_mib=median(resources[1]) / 1024 if resources else None)
    for row in read_csv(folder / 'summary.csv'):
        key = row['phase'], row['work'], row['mode']
        require(key in expected, f'Unexpected or duplicate summary for {key}')
        expected.remove(key)
        verify_stats(str(key), stats[key], row)
    require(not expected, f'Missing summaries {sorted(expected)}')
    return stats, series


def compare_cli(stats, series, env):
    rows, totals = [], []
    works = list(env['fixtures'])
    for ref, modes in CLI.items():
        for mode in (ref, *modes):
            pairs = [(('cli', work, mode), ('cli', work, ref)) for work in works]
            for work, (key, base) in zip(works, pairs):
                row = dict(work=work, mode=mode, **stats[key])
                if mode != ref:
                    row.update(reference=ref, delta_pct=delta(row, stats[base], METRICS),
                               paired={label: paired(a, b) for label, a, b in
                                       zip(('wall', 'cpu', 'rss'), series[key], series[base])})
                rows.append(row)
            if mode == ref:
                continue
            workloads = {metric: paired([stats[k][metric] for k, _ in pairs],
                                          [stats[b][metric] for _, b in pairs]) for metric in METRICS}
            # Per-round workload sweep counts show whether a lead was consistent.
            counts = Counter()
            for i in range(env['rounds']):
                outcome = paired([series[k][0][i] for k, _ in pairs],
                                 [series[b][0][i] for _, b in pairs])
                counts[tuple(outcome.values())] += 1
            distribution = [dict(wins=w, ties=t, losses=l, rounds=n)
                            for (w, t, l), n in sorted(counts.items())]
            combined = {name: paired(chain.from_iterable(series[k][j] for k, _ in pairs),
                                     chain.from_iterable(series[b][j] for _, b in pairs))
                        for j, name in enumerate(('wall', 'cpu', 'rss'))}
            totals.append(dict(mode=mode, reference=ref, workload_outcomes=workloads, paired=combined,
                               wall_round_distribution=distribution))
    return rows, totals


def compare_workers(data, env):
    for label, file in [('current', 'ibex-v'), ('ibex3', 'ibex3'), ('ibex3c', 'ibex3c')]:
        require(data['sha256']['bin/' + file] == 'sha256:' + env['binaries'][label]['sha256'],
                f'Worker binary hash mismatch for {file}')
    require(data['sourceHash'] == 'sha256:' + env['policy_sha256']
            and data['expected'] == env['expected_quote'], 'Worker policy or output mismatch')
    require(data['node'] == env['versions']['node'] and data['machine']['cpu'] == env['cpu'],
            'Worker environment mismatch')
    workers = dict(WORKERS)
    if 'vReplay' in data['measurements'] or 'expoReplay' in data['measurements']:
        workers['expoReplay'] = 'vReplay'
    modes = [mode for pair in workers.items() for mode in pair]
    require(set(data['measurements']) == set(data['summary']) == set(modes), 'Worker mode mismatch')
    rows, medians = {}, {}
    for mode in modes:
        raw = data['measurements'][mode]
        times = raw['elapsedNs']
        calls = data['callsPerSessionRound'] if mode.endswith(('Mcp', 'Cli')) else data['cachePairsPerEnginePerRound']
        require(raw['callsPerRound'] == calls and len(times) == data['rounds'] > 0 and calls > 0
                and all(len(batch) == calls for batch in times), f'Worker sample count mismatch for {mode}')
        require(raw['checksums'] == [calls * data['expected']] * len(times), f'Bad checksum for {mode}')
        values = list(chain.from_iterable(times))
        require(all(type(x) is int and x > 0 for x in values), f'Invalid timing for {mode}')
        medians[mode] = [median(batch) for batch in times]
        stats = dict(samples=len(values), checksum=sum(raw['checksums']),
                     medianNs=median(values), p95Ns=p95(values))
        verify_stats(mode, stats, data['summary'][mode])
        rows[mode] = dict(mode=mode, **stats)
    for ref, mode in workers.items():
        rows[mode].update(reference=ref, delta_pct=delta(rows[mode], rows[ref], ('medianNs', 'p95Ns')),
                          paired=paired(medians[mode], medians[ref]))
    return list(rows.values())


def compare(folder):
    env = json.loads((folder / 'environment.json').read_text())
    sessions = json.loads((folder / 'sessions.json').read_text())
    stats, series = read_samples(folder, env)
    cli, totals = compare_cli(stats, series, env)
    embedded = []
    for mode in EMBEDDED:
        row = stats['embedded', 'quote', mode]
        item = dict(mode=mode, median_ns=row['median_ms'] * 1e6, p95_ns=row['p95_ms'] * 1e6)
        if embedded:
            item.update(reference='expo', delta_pct=delta(item, embedded[0], ('median_ns', 'p95_ns')))
        embedded.append(item)
    workers = compare_workers(sessions, env)
    inputs = {file: hashlib.sha256((folder / file).read_bytes()).hexdigest()
              for file in ('samples.csv', 'summary.csv', 'sessions.json', 'environment.json')}
    return dict(environment=env, inputs_sha256=inputs, cli=cli, by_mode=totals, embedded=embedded,
                worker_environment={k: v for k, v in sessions.items() if k not in ('measurements', 'summary')},
                workers=workers, notes=NOTES)


def wtl(counts):
    return f"{counts['wins']}/{counts['ties']}/{counts['losses']}"


def metric(row, key, scale=1):
    value = f'{row[key] / scale:,.3f}'
    if 'reference' not in row:
        return value
    change = row['delta_pct'][key]
    return f'{value} ({change:+.2f}%)' if change is not None else f'{value} (n/a)'


def markdown(report):
    env, workers = report['environment'], report['worker_environment']
    versions = env['versions']
    lines = [f"# Ibex V {versions['current']} benchmark comparison", '']
    if env['quick'] or workers['quick']:
        lines += ['**Smoke test only.** At least one harness used reduced counts.', '']
    lines += [
        f"Measured {env['utc']} on {env['cpu']} with {env['v']}, Node {versions['node']} and {versions['ibex3']}. "
        f"Previous Ibex V was {versions['previous']}.",
        '',
        f"Verified {len(report['cli']) * env['rounds']:,} CLI launches or pipelines, "
        f"{len(report['embedded']) * env['rounds']:,} embedded batches and "
        f"{sum(row['samples'] for row in report['workers']):,} worker requests against their summaries. "
        'Worker binary hashes, policy and checksums match the recorded run.',
        '', '## CLI across workloads', '',
        'The four metrics count workload wins/ties/losses against the named reference. '
        'Wall pairs count all observations across workloads. '
        f"The last column groups the {env['rounds']} measured rounds by wall-time W/T/L across "
        f"{len(env['fixtures'])} workloads. Each cell shows W/T/L × rounds.",
        '',
        '| Mode | Reference | Median | p95 | CPU | RSS | Wall pairs | Wall outcomes by round |',
        '| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |',
    ]
    for row in report['by_mode']:
        outcomes = ' | '.join(wtl(row['workload_outcomes'][k]) for k in METRICS)
        dist = ', '.join(f"{wtl(x)} × {x['rounds']}" for x in row['wall_round_distribution'])
        lines.append(f"| {row['mode']} | {row['reference']} | {outcomes} | {wtl(row['paired']['wall'])} | {dist} |")
    lines += [
        '', '## CLI per launch', '',
        f"{env['warmups']} warmups, then {env['rounds']} rounds. Ibex flags were "
        f"`{' '.join(env['cli_flags'])}`. The first row of each group is its reference. "
        'Negative percentages mean a lower cost. CPU and peak RSS are medians. '
        'The final three columns count paired rounds.',
    ]
    for work in env['fixtures']:
        lines += ['', f'### {work}', '',
                  '| Mode | Median ms | p95 ms | CPU ms | RSS MiB | Wall W/T/L | CPU W/T/L | RSS W/T/L |',
                  '| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |']
        for row in report['cli']:
            if row['work'] != work:
                continue
            values = ' | '.join(metric(row, k) for k in METRICS)
            pairs = ' | '.join(wtl(row['paired'][k]) for k in ('wall', 'cpu', 'rss')) if 'paired' in row else '— | — | —'
            mode = row['mode'] if 'reference' in row else f"**{row['mode']}**"
            lines.append(f"| {mode} | {values} | {pairs} |")
    lines += ['', '## Embedded quote', '',
              f"Against direct Expo in Rust, after {env['embedded_warmups']} warmup batches. "
              f"Each of {env['rounds']} measured batches contains {env['embedded_iterations']:,} calls.",
              '', '| Host | Median ns/call | p95 ns/call |', '| --- | ---: | ---: |']
    for row in report['embedded']:
        lines.append(f"| {row['mode']} | {metric(row, 'median_ns')} | {metric(row, 'p95_ns')} |")
    lines += ['', '## Worker quote', '',
              f"{workers['rounds']} rounds after {workers['warmups']} warmups. "
              'Each V mode uses the reference directly above it. CLI and MCP use persistent processes. '
              'Hit and miss refer to the MCP bytecode cache.',
              '', '| Worker | Requests | Median µs | p95 µs | Round W/T/L |',
              '| --- | ---: | ---: | ---: | ---: |']
    for row in report['workers']:
        count = wtl(row['paired']) if 'paired' in row else '—'
        lines.append(f"| {row['mode']} | {row['samples']:,} | {metric(row, 'medianNs', 1000)} | "
                     f"{metric(row, 'p95Ns', 1000)} | {count} |")
    lines += ['', '## Interpretation', '', *['- ' + note for note in report['notes']]]
    return '\n'.join(lines)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--json', action='store_true', help='Print machine-readable JSON instead of Markdown')
    options = parser.parse_args()
    try:
        result = compare(options.directory)
        print(json.dumps(result, indent=2, allow_nan=False) if options.json else markdown(result))
    except BrokenPipeError:
        pass
    except (OSError, ValueError, KeyError, TypeError, csv.Error) as error:
        parser.error(f'{options.directory} failed benchmark validation ({error})')
