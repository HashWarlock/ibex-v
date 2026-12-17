#!/usr/bin/env python3
"""Run matched Linux CLI and in-process benchmarks.

Keep the previous release executable. Build bin/ibex-v with -prod -d ibex_linked,
bin/libibex_linked.a and matching ibex3/ibex3c siblings. Build the direct Rust
host as in bench/expo-embedded/README.md. From the project root with cc and
Node 24 on PATH, run:

    mise exec -- python3 bench/parity.py --previous /path/to/old/ibex-v \
        --expo-host /tmp/ibex03-embedded-expo --out benchmark-results

CLI timings include process startup, parsing or bytecode loading, execution
and output. Each of 100 measured rounds follows the same seeded shuffle scheme
as 5 discarded warmups. Ibex modes use --fuel 1000000 --seed 1 --now-ms 0
--max-heap-mb 32. Each V release builds its own VIB. All IBC modes use one
shared artifact per workload. Source compilation happens inside the timer for
source modes. Node uses its default JIT without a persistent compile cache.

Each embedded host initializes one realm outside timing, executes 10 warmup
batches, then times 100 batches of 1,000 calls to the same quote() function.
The host API, result handling and heap policies differ. Summary medians are
milliseconds per launch for CLI or per call for embedded. Raw wall_ns covers
the entire launch or batch. --quick reduces the counts for validation only.
"""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import platform
import random
import shutil
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from run import (FLAGS, HERE, POLICY, QUOTE, ROOT, SEED, V, observe, read_limit,
                 run, save_csv, sha, summarize, workloads)


def fixtures(tmp):
    for name, path, expected in workloads(tmp):
        if name in ('quote', 'batch', 'arithmetic', 'json'):
            yield name, path, expected
    batch = (tmp / 'batch.js').read_text()
    if batch.count('i < 500;') != 1:
        raise ValueError('Check the checkout batch loop bound')
    path = tmp / 'batch5000.js'
    path.write_text(batch.replace('i < 500;', 'i < 5000;'))
    yield 'batch5000', path, str(QUOTE * 5000)


def artifact(path):
    return dict(bytes=path.stat().st_size, sha256=sha(path))


def benchmark(tmp, opts):
    current, previous = opts.current, opts.previous
    expo, compiler = current.parent / 'ibex3', current.parent / 'ibex3c'
    node = shutil.which('node')
    if not node or not shutil.which('v') or not shutil.which('cc'):
        raise SystemExit('Requires Node 24, V and cc on PATH. Run through mise exec.')
    tools = dict(previous=previous, current=current, ibex3=expo, ibex3c=compiler,
                 node=Path(node), expo_host=opts.expo_host)
    for path in tools.values():
        if not path.is_file() or not os.access(path, os.X_OK):
            raise SystemExit(f'Missing executable: {path}')
    os.environ.update(IBEX3_FEEDBACK='off', IBEX3C_BIN=str(compiler))
    for key in ('NODE_OPTIONS', 'NODE_COMPILE_CACHE'):
        os.environ.pop(key, None)

    rounds, warmups, calls, skip = (2, 1, 100, 1) if opts.quick else (100, 5, 1000, 10)
    rng = random.Random(opts.seed)
    cpu = next((line.partition(':')[2].strip() for line in Path('/proc/cpuinfo').read_text().splitlines()
                if line.startswith(('model name', 'Hardware', 'Processor'))), platform.processor())
    meta = dict(
        utc=datetime.now(timezone.utc).isoformat(), quick=opts.quick, platform=platform.platform(),
        cpu=cpu, allowed_cpus=sorted(os.sched_getaffinity(0)), cpu_max=read_limit('cpu.max'),
        memory_max=read_limit('memory.max'), python=platform.python_version(), v=run('v', 'version'),
        cc=run('cc', '--version').splitlines()[0], seed=opts.seed, cli_flags=FLAGS,
        rounds=rounds, warmups=warmups, embedded_iterations=calls, embedded_warmups=skip,
        versions={name: run(path, '--version') for name, path in tools.items() if name != 'expo_host'},
        binaries={name: artifact(path) for name, path in tools.items()}, fixtures={},
        embedded_build_flags=['-prod'], policy_sha256=sha(POLICY), expected_quote=QUOTE,
        scripts={str(path.relative_to(ROOT)): sha(path) for path in
                 (HERE / 'parity.py', HERE / 'run.py', HERE / 'observe.c', HERE / 'embedded/main.v',
                  HERE / 'linked-host/main.v', HERE / 'embedded/node.mjs')},
    )
    observer, native, linked = tmp / 'observe', tmp / 'native', tmp / 'linked'
    run('cc', '-O2', '-Wall', '-Wextra', HERE / 'observe.c', '-o', observer)
    if opts.hosts:
        native, linked = opts.hosts / 'native', opts.hosts / 'linked'
    else:
        print('Building the two V hosts outside timing', flush=True)
    for output, source in ((native, 'embedded'), (linked, 'linked-host')):
        if not opts.hosts:
            run('v', '-prod', '-o', output, HERE / source)
        meta['binaries'][source] = artifact(output)
    meta['binaries']['linked_archive'] = artifact(ROOT / 'bin/libibex_linked.a')
    plugin = current.parent / 'libibex_linked.so'
    if plugin.is_file():
        meta['binaries']['linked_shared'] = artifact(plugin)
    meta['gc_environment'] = {k: v for k, v in os.environ.items() if k.startswith('GC_')}
    policy_ibc = tmp / 'policy.ibc'
    run(compiler, POLICY, '-o', policy_ibc)
    meta['policy_ibc'] = artifact(policy_ibc)

    jobs, rows = [], []
    for work, source, expected in fixtures(tmp):
        vib, old_vib, ibc = [tmp / (work + suffix) for suffix in ('.vib', '-old.vib', '.ibc')]
        run(previous, 'compile', source, '-o', old_vib)
        run(current, 'compile', source, '-o', vib)
        run(compiler, source, '-o', ibc)
        meta['fixtures'][work] = dict(expected=expected, source=artifact(source),
                                      previous_vib=artifact(old_vib), vib=artifact(vib), ibc=artifact(ibc))
        commands = {
            'previous.source': [previous, '--engine', 'v', *FLAGS, source],
            'previous.vib': [previous, '--engine', 'v', *FLAGS, old_vib],
            'v.source': [current, '--engine', 'v', *FLAGS, source],
            'v.vib': [current, '--engine', 'v', *FLAGS, vib],
            'linked.source': [current, '--engine', 'linked', *FLAGS, source],
            'linked.ibc': [current, '--engine', 'linked', *FLAGS, ibc],
            'expo.source': [current, '--engine', 'expo', *FLAGS, source],
            'expo.ibc': [current, '--engine', 'expo', *FLAGS, ibc],
            'expo.direct': [expo, *FLAGS, ibc],
            'expo.pipeline': [compiler,source,'-o',tmp / (work+'.fresh.ibc')],
            'node': [node, source],
        }
        jobs.extend((work, mode, cmd, expected) for mode, cmd in commands.items())

    print(f'Measuring {len(jobs)} CLI cases over {rounds} shuffled rounds', flush=True)
    for index in range(-warmups, rounds):
        rng.shuffle(jobs)
        for work, mode, command, expected in jobs:
            if mode == 'expo.pipeline':
                # Both bare upstream process spans, excluding any shell, V wrapper or Python time.
                build_ns, build_us, build_rss = observe(observer, command, '')
                wall, cpu_us, rss = observe(observer, [expo, *FLAGS, command[-1]], expected)
                wall += build_ns
                cpu_us += build_us
                rss = max(rss, build_rss)
            else:
                wall, cpu_us, rss = observe(observer, command, expected)
            if index >= 0:
                rows.append(dict(phase='cli', work=work, mode=mode, sample=index + 1,
                                 operations=1, wall_ns=wall, cpu_us=cpu_us, rss_kib=rss))
        if index >= 0 and (index + 1) % 10 == 0:
            print(f'CLI rounds complete: {index + 1}/{rounds}', flush=True)

    hosts = [('v', [native, POLICY]), ('v.no-memo',[native, POLICY]), ('linked', [linked, policy_ibc]),
             ('expo', [opts.expo_host, POLICY]), ('node', [node, HERE / 'embedded/node.mjs', POLICY])]
    rng.shuffle(hosts)
    meta['embedded_order'] = [mode for mode, _ in hosts]
    for mode, command in hosts:
        print(f'Measuring {mode} embedded calls', flush=True)
        data = json.loads(run(*command, calls, rounds, skip, *(['--no-memo'] if mode == 'v.no-memo' else [])))
        if data['checksums'] != [calls * QUOTE] * rounds or len(data['elapsedNs']) != rounds:
            raise RuntimeError(f'Incorrect checksum or sample count for embedded {mode}')
        for index, elapsed in enumerate(data['elapsedNs']):
            if type(elapsed) is not int or elapsed <= 0:
                raise RuntimeError(f'Invalid embedded timing for {mode}')
            rows.append(dict(phase='embedded', work='quote', mode=mode, sample=index + 1,
                             operations=calls, wall_ns=elapsed, cpu_us='', rss_kib=''))

    meta['end_utc'] = datetime.now(timezone.utc).isoformat()
    opts.out.mkdir(parents=True, exist_ok=True)
    save_csv(opts.out / 'samples.csv', rows)
    save_csv(opts.out / 'summary.csv', sorted(summarize(rows),
             key=lambda row: (row['phase'], row['work'], row['mode'])))
    (opts.out / 'environment.json').write_text(json.dumps(meta, indent=2) + '\n')
    print(f'Validated {len(rows)} timed samples. Results in {opts.out}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--previous', type=Path, required=True, help='Previous ibex-v executable')
    parser.add_argument('--current', type=Path, default=V, help='Linked-enabled ibex-v (default bin/ibex-v)')
    parser.add_argument('--expo-host', type=Path, required=True, help='Direct Rust embedded benchmark executable')
    parser.add_argument('--out', type=Path, default=Path('benchmark-results'))
    parser.add_argument('--quick', action='store_true', help='Smoke test only')
    parser.add_argument('--seed', type=int, default=SEED, help='Order randomization seed, independent of the guest seed')
    parser.add_argument('--hosts', type=Path, help='Directory with prebuilt native and linked hosts for repeated runs')
    options = parser.parse_args()
    if options.hosts:
        options.hosts = options.hosts.resolve()
    if sys.platform != 'linux':
        raise SystemExit('The observer needs Linux wait4 RSS accounting.')
    for arg in ('previous', 'current', 'expo_host', 'out'):
        setattr(options, arg, getattr(options, arg).resolve())
    os.chdir(ROOT)
    with TemporaryDirectory(prefix='ibex-parity-') as scratch:
        benchmark(Path(scratch), options)
