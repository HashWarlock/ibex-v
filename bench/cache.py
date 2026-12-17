#!/usr/bin/env python3
"""Benchmark native V CLI launches with bypassed, empty and primed disk caches."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import platform
import random
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from run import HERE, POLICY, QUOTE, SEED, V, observe, read_limit, run, sha, summarize

TERMS = 4096


def fixtures():
    yield 'quote', POLICY.read_bytes(), QUOTE
    # Keep the execution simple while making the parser process a larger program.
    body = ''.join(f'  total += {i};\n' for i in range(1, TERMS + 1))
    script = 'function quote() {\n  let total = 0;\n' + body + '  return total;\n}\n'
    yield 'sum', script.encode(), TERMS * (TERMS + 1) // 2


def entry(directory):
    files = list(directory.iterdir())
    if len(files) != 1 or not files[0].is_file() or not files[0].stat().st_size:
        raise RuntimeError(f'Expected one nonempty cache entry in {directory}')
    return files[0]


def fingerprint(path):
    # Writes replace the slot by atomic rename. Reads may change only the atime.
    info = path.stat()
    return path.name, info.st_ino, info.st_size, info.st_mtime_ns, info.st_ctime_ns


def measure(quick):
    warmups, rounds = (1, 2) if quick else (5, 40)
    seed = SEED + 2
    rng = random.Random(seed)
    observer = Path.cwd() / 'observe'
    run('cc', '-O2', '-Wall', '-Wextra', HERE / 'observe.c', '-o', observer)
    meta = dict(utc=datetime.now(timezone.utc).isoformat(), platform=platform.platform(),
                allowed_cpus=sorted(os.sched_getaffinity(0)), cpu_max=read_limit('cpu.max'),
                memory_max=read_limit('memory.max'), ibex_v=run(V, '--version'),
                binary_sha256=sha(V), observer_source_sha256=sha(HERE / 'observe.c'),
                quick=quick, seed=seed, warmups=warmups, rounds=rounds, sum_terms=TERMS,
                fixtures={})
    jobs, samples = [], []
    for name, script, expected in fixtures():
        # Relative names keep the source filename embedded in the bytecode stable.
        source = Path(name + '.js')
        source.write_bytes(script)
        base = [V, '--engine', 'v', '--print-result', '--call', 'quote']
        warm, cold = Path(name + '-warm'), Path(name + '-cold')
        warm.mkdir(mode=0o700)
        cold.mkdir(mode=0o700)
        warm_command = [*base, '--cache-dir', warm, source]
        observe(observer, warm_command, str(expected))
        artifact = entry(warm)
        meta['fixtures'][name] = dict(expected=expected, source_bytes=len(script),
                                      source_sha256=sha(source), cache_bytes=artifact.stat().st_size,
                                      cache_sha256=sha(artifact))
        jobs.extend([
            (name, 'bypass', [*base, source], None),
            (name, 'cold', [*base, '--cache-dir', cold, source], cold),
            (name, 'warm', warm_command, warm),
        ])

    for index in range(-warmups, rounds):
        rng.shuffle(jobs)
        for name, mode, command, directory in jobs:
            info = meta['fixtures'][name]
            if mode == 'cold' and any(directory.iterdir()):
                raise RuntimeError('Cold directory must start empty')
            if mode == 'warm':
                before = fingerprint(entry(directory))
            wall, cpu, rss = observe(observer, command, str(info['expected']))
            if mode == 'cold':
                written = entry(directory)
                if sha(written) != info['cache_sha256']:
                    raise RuntimeError('Cold write produced different bytecode')
                written.unlink()
            elif mode == 'warm' and fingerprint(entry(directory)) != before:
                raise RuntimeError('Primed cache entry was rewritten')
            if index >= 0:
                samples.append(dict(phase='cache', work=name, mode=mode, sample=index + 1,
                                    operations=1, wall_ns=wall, cpu_us=cpu, rss_kib=rss))

    meta['end_utc'] = datetime.now(timezone.utc).isoformat()
    return {**meta, 'summary': list(summarize(samples)), 'samples': samples}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--quick', action='store_true', help='Smoke test only')
    args = parser.parse_args()
    if sys.platform != 'linux':
        raise SystemExit('This observer uses Linux wait4 RSS accounting.')
    origin = Path.cwd()
    with TemporaryDirectory(prefix='ibex-cache-') as folder:
        os.chdir(folder)
        try:
            result = measure(args.quick)
        finally:
            os.chdir(origin)
    print(json.dumps(result))
