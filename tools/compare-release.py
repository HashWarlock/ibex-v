"""Compare complete native VM reports, including failure diagnostics and fuel."""
import json
from pathlib import Path
import random
import subprocess
import sys


def run(binary, source, fuel, *, dispatch=False):
    result = subprocess.run(
        [str(binary), '--json', '--fuel', str(fuel), '--max-heap-mb', '1', *(['--timeout-ms', '30000'] if dispatch else []), '-e', source],
        capture_output=True, timeout=3,
    )
    return result.returncode, json.loads(result.stdout)


def cases():
    rng = random.Random(85170)
    for _ in range(120):
        x, y, z = [rng.randint(-10, 10) for _ in range(3)]
        op = rng.choice(['+', '-', '*', '/', '%', '===', '==', '&', '^', '>>', '<=', '>', '**'])
        expr = rng.choice(['x', 'i', 'o[i%2]', 'o.length', 'o[0]'])
        source = f'''
        function calc(x) {{
          const o = [{y}, {z}];
          for (let i = 0; i < 7; i++) {{
            let a = {expr} {op} ({z});
            if (i === 3) continue;
            {{ let x = a; o[i%2] += x; }}
            x += a;
          }}
          return [x,o].join(",");
        }}
        calc({x});
        '''
        yield source, 100000
        yield source, rng.randrange(1, 260)
    for source in [
        Path('bench/workloads/arithmetic.js').read_text(),
        'function f(a){if(a<=1)return 1;return a*f(a-1);} f(7);',
        'let i=0;for(let n=0;n<5000;n++){i++} i;',
        'function f(n){return n<=0?12:f(n-1)}f(143)',
        'function f(){let a=1;return function(x){a+=x;return a;}} const g=f(); g(3)+g(1);',
        'function f(x){ return [x]; } let a = [[0,1],2]; a[0][f(0)[0]]+=3; a[0][0];',
    ]:
        for fuel in [1, 5, 12, 18, 38, 67, 125, 1500, 1000000]:
            yield source, fuel


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python3 tools/compare-release.py --dispatch | PATH_TO_0.5.0_BINARY')
    current = Path('bin/ibex-v')
    dispatch = sys.argv[1] == '--dispatch'
    prior = current if dispatch else Path(sys.argv[1]).resolve()
    for binary, expected in ([(current, '0.6.0')] if dispatch else [(prior, '0.5.0'), (current, '0.6.0')]):
        if subprocess.check_output([str(binary), '--version'], text=True).strip() != expected:
            raise SystemExit(f'Expected version {expected} from {binary}')
    for n, (code, limit) in enumerate(cases(), 1):
        before = run(prior, code, limit, dispatch=dispatch)
        after = run(current, code, limit)
        if before != after:
            raise RuntimeError((before, after, code, limit))
    print(n, 'complete reports matched including fuel, error status and trace')
