#!/usr/bin/env python3
"""Reproducible Linux benchmarks for the Ibex V release and its MCP server."""
import argparse
import csv
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import random
import shutil
import statistics
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
HERE = ROOT / 'bench'
V = ROOT / 'bin/ibex-v'
EXPO = ROOT / 'bin/ibex3'
EXPOC = ROOT / 'bin/ibex3c'
POLICY = HERE / 'workloads/policy.js'
QUOTE = 5080
SEED = 8053
FLAGS = ['--fuel', '1000000', '--seed', '1', '--now-ms', '0', '--max-heap-mb', '32']


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def run(*args):
    p = subprocess.run([str(a) for a in args], stdin=subprocess.DEVNULL, capture_output=True,
                       text=True, timeout=180)
    if p.returncode:
        raise RuntimeError(f'{args} exited {p.returncode}\n{p.stdout[-700:]}\n{p.stderr[-1200:]}')
    return p.stdout.strip()


def observe(observer, command, expected):
    p = subprocess.run([observer, *command], stdin=subprocess.DEVNULL, capture_output=True,
                       text=True, timeout=60)
    if p.returncode or p.stdout.strip() != expected:
        raise RuntimeError(f'{command} exited {p.returncode}. Expected {expected!r}, '
                           f'got {p.stdout[:240]!r}\n{p.stderr[-600:]}')
    label, wall_ns, cpu_us, rss_kib = p.stderr.strip().splitlines()[-1].split()
    if label != 'OBSERVE' or int(wall_ns) <= 0:
        raise RuntimeError('Missing process counters')
    return int(wall_ns), int(cpu_us), int(rss_kib)


def workloads(tmp):
    base = HERE / 'workloads'
    sources = {
        'minimal': ('console.log(42);\n', '42'),
        'quote': (POLICY.read_text() + '\nconsole.log(quote());\n', str(QUOTE)),
        'batch': (POLICY.read_text() + '\n' + (base/'batch.js').read_text(), str(QUOTE * 500)),
        'arithmetic': ((base/'arithmetic.js').read_text(), '254854'),
        'json': ((base/'json.js').read_text(), '43000'),
    }
    for name, (body, expected) in sources.items():
        path = tmp / (name + '.js')
        path.write_text(body)
        yield name, path, expected
    yield 'routes', ROOT / 'examples/routes.ts', 'Take Pines (15 min)'


def read_limit(file):
    path = Path('/sys/fs/cgroup') / file
    return path.read_text().strip() if path.exists() else 'unknown'


def summarize(rows):
    groups = {}
    for r in rows:
        groups.setdefault((r['phase'], r['work'], r['mode']), []).append(r)
    for (phase, work, mode), group in groups.items():
        ns = sorted(r['wall_ns'] / r['operations'] for r in group)
        middle = statistics.median(ns)
        yield dict(phase=phase, work=work, mode=mode, n=len(ns),
                   operations_per_round=group[0]['operations'], median_ms=middle/1e6,
                   p95_ms=ns[math.ceil(len(ns)*0.95)-1]/1e6,
                   min_ms=ns[0]/1e6, max_ms=ns[-1]/1e6,
                   median_abs_deviation_ms=statistics.median(abs(x-middle) for x in ns)/1e6,
                   median_cpu_ms=statistics.median(r['cpu_us'] for r in group)/1e3 if group[0]['cpu_us'] != '' else '',
                   median_peak_mib=statistics.median(r['rss_kib'] for r in group)/1024 if group[0]['rss_kib'] != '' else '')


def save_csv(path, records):
    with path.open('w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=records[0].keys())
        w.writeheader()
        w.writerows(records)


def benchmark(tmp, opts):
    os.environ['IBEX3_FEEDBACK'] = 'off'
    for key in ('NODE_OPTIONS', 'NODE_COMPILE_CACHE'):
        os.environ.pop(key, None)
    node = shutil.which('node')
    if not node or not V.exists() or not EXPO.exists() or not EXPOC.exists():
        raise SystemExit('Requires Node 24 and the three binaries in bin/. See bench/README.md.')
    if not opts.no_aot and not shutil.which('clang'):
        raise SystemExit('Use --no-aot to skip builds that require Clang.')
    if not opts.no_embedded and not shutil.which('v'):
        raise SystemExit('Run through mise exec or pass --no-embedded.')
    rounds, warmups, compile_count, iters, embed_skip = (2, 1, 2, 100, 1) if opts.quick else (40, 5, 9, 1000, 10)
    rows = []
    def record(phase, work, mode, index, elapsed, cpu='', rss='', ops=1):
        if elapsed <= 0:
            raise RuntimeError('Nonpositive timing')
        rows.append(dict(phase=phase, work=work, mode=mode, sample=index+1,
                         operations=ops, wall_ns=elapsed, cpu_us=cpu, rss_kib=rss))
    start = datetime.now(timezone.utc)
    cpu = next(line.split(':', 1)[1].strip() for line in Path('/proc/cpuinfo').read_text().splitlines()
               if line.startswith(('model name', 'Hardware', 'Processor')))
    meta = dict(utc=start.isoformat(), platform=platform.platform(), cpu=cpu,
                allowed_cpus=sorted(os.sched_getaffinity(0)), cpu_max=read_limit('cpu.max'),
                memory_max=read_limit('memory.max'), python=platform.python_version(),
                node=run(node, '--version'), v=run('v', 'version') if not opts.no_embedded else None,
                compiler=run('cc', '--version').splitlines()[0],
                clang=run('clang', '--version').splitlines()[0] if not opts.no_aot else None,
                ibex_v=run(V, '--version'), ibex3=run(EXPO, '--version'), ibex3c=run(EXPOC, '--version'),
                binaries={p.name:dict(sha256=sha(p), bytes=p.stat().st_size) for p in [V,EXPO,EXPOC,Path(node)]},
                seed=SEED, warmups=warmups, rounds=rounds, compile_rounds=compile_count,
                embedded_iterations=iters, embedded_warmups=embed_skip, fixtures={},
                server_prlimit=Path('/usr/bin/prlimit').is_file(), quick=opts.quick)
    rng = random.Random(SEED)
    observer = tmp / 'observe'
    run('cc', '-O2', '-Wall', '-Wextra', HERE/'observe.c', '-o', observer)
    host = tmp / 'embedded'
    if not opts.no_embedded:
        run('v', '-prod', '-o', host, HERE/'embedded')
    cli = []
    compilation = []
    for name, source, expected in workloads(tmp):
        vib, ibc, aot = [tmp / (name + '.' + ext) for ext in ('vib', 'ibc', 'out')]
        builders = [
            ('v.vib', [V, 'compile', source, '-o', vib], str(vib)),
            ('expo.ibc', [EXPOC, source, '-o', ibc], ''),
        ]
        if not opts.no_aot:
            builders.append(('expo.aot', [EXPOC, '--aot', source, '-o', aot], ''))
        info = dict(source_bytes=source.stat().st_size, source_sha256=sha(source), expected=expected, bytes={})
        meta['fixtures'][name] = info
        for mode, command, answer in builders:
            observe(observer, command, answer)
            info['bytes'][mode] = command[-1].stat().st_size
            if name == 'quote':
                compilation.append((mode, command, answer))
        jobs = {
            'v.source': [V, '--engine', 'v', source],
            'v.vib': [V, '--engine', 'v', vib],
            'expo.source': [V, '--engine', 'expo', source],
            'expo.ibc': [V, '--engine', 'expo', ibc],
            'expo.direct': [EXPO, *FLAGS, ibc],
            'node': [node, source],
        }
        # Node 24's TS stripping needs WebAssembly and is unavailable with --jitless.
        if source.suffix == '.js':
            jobs['node.jitless'] = [node, '--jitless', source]
        if not opts.no_aot:
            jobs['expo.aot'] = [aot]
        cli.extend((name, mode, command, expected) for mode, command in jobs.items())

    print('Measuring compilation for the checkout policy', flush=True)
    for index in range(compile_count):
        rng.shuffle(compilation)
        for mode, command, expected in compilation:
            command[-1].unlink()
            timing = observe(observer, command, expected)
            if not command[-1].stat().st_size:
                raise RuntimeError('Missing bytecode or executable')
            record('compile', 'quote', mode, index, *timing)
    print(f'Measuring {len(cli)} fresh process cases in mixed order', flush=True)
    for index in range(-warmups, rounds):
        rng.shuffle(cli)
        for name, mode, command, expected in cli:
            timing = observe(observer, command, expected)
            if index >= 0:
                record('cli', name, mode, index, *timing)
        if (index + 1) % 10 == 0:
            print(f'CLI rounds complete: {index + 1}/{rounds}', flush=True)

    print('Measuring one connected MCP session', flush=True)
    mcp = json.loads(run(node, HERE/'mcp.mjs', POLICY, QUOTE, rounds, warmups))
    for mode, durations in mcp.items():
        if len(durations) != rounds:
            raise RuntimeError('Incomplete MCP measurements')
        for index, elapsed in enumerate(durations):
            record('mcp', 'quote', mode, index, elapsed)

    if not opts.no_embedded:
        print('Measuring repeated in-process calls', flush=True)
        for mode, command in [('v', [host]), ('node', [node, HERE/'embedded/node.mjs']),
                              ('node.jitless', [node, '--jitless', HERE/'embedded/node.mjs'])]:
            data = json.loads(run(*command, POLICY, iters, rounds, embed_skip))
            if data['checksums'] != [QUOTE * iters] * rounds or len(data['elapsedNs']) != rounds:
                raise RuntimeError(f'Wrong embedded checksum for {mode}')
            for index, elapsed in enumerate(data['elapsedNs']):
                record('embedded', 'quote', mode, index, elapsed, ops=iters)
    meta['end_utc'] = datetime.now(timezone.utc).isoformat()
    out = opts.out
    out.mkdir(parents=True, exist_ok=True)
    save_csv(out/'samples.csv', rows)
    save_csv(out/'summary.csv', list(summarize(rows)))
    (out/'environment.json').write_text(json.dumps(meta, indent=2)+'\n')
    print(f'Validated {len(rows)} timed samples. Results in {out}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, default=Path('benchmark-results'))
    parser.add_argument('--quick', action='store_true', help='Smoke test only')
    parser.add_argument('--no-aot', action='store_true')
    parser.add_argument('--no-embedded', action='store_true')
    options = parser.parse_args()
    options.out = options.out.resolve()
    if sys.platform != 'linux':
        raise SystemExit('This observer uses Linux wait4 RSS accounting.')
    os.chdir(ROOT)
    with TemporaryDirectory(prefix='ibex-benchmark-') as scratch:
        benchmark(Path(scratch), options)
