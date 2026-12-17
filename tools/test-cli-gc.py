#!/usr/bin/env python3
"""Exercise the Linux release CLI with the bundled Boehm collector's stats enabled."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

exe = Path(sys.argv[1] if len(sys.argv) > 1 else 'bin/ibex-v').resolve()
env = {k: v for k, v in os.environ.items() if not k.startswith("GC_")}
env["GC_PRINT_STATS"] = "1"


def run(args, stdin=""):
    result = subprocess.run([str(exe), *args], input=stdin, capture_output=True, text=True,
                            timeout=20, env=env, check=True)
    marks = [int(m) for m in re.findall(r'Marking for collection #\d+ after (\d+) allocated bytes',
                                         result.stderr)]
    return result.stdout.strip(), marks


# Inspect both ends. A collector that never runs would also pass the launch check.
version, startup = run(["--version"])
if startup:
    raise ValueError(f"Unexpected startup collection: {startup!r}")
script = """
const root = { n: 0, record: [1,2,3] };
function tick() {
    const x = [];
    for (let i=0; i<20; i++) x.push({ a:i, b:1 });
    root.n += x[9].a + root.record[0];
    return root.n;
}
"""
turns = 1000
calls = '{"op":"call","call":"tick"}\n' * turns
commands = calls + '{"op":"reset"}\n' + calls + '{"op":"close"}\n'
output, marks = run(["session", "--json", "-e", script], commands)
responses = [json.loads(line) for line in output.splitlines()]
if any(not row['ok'] or row['exitCode'] or row['error'] for row in responses):
    raise ValueError("Session reported a failure")
expected = ["undefined", *(str(10*i) for i in range(1, turns+1))] * 2 + ["closed"]
if [row['result'] for row in responses] != expected:
    raise ValueError("Guest state or reset mismatch")
if len(marks) < 2 or marks[0] == 0:
    raise ValueError(f"Expected multiple collections after real allocations, got {marks!r}")
print(f"Ibex V {version} skipped the empty collection and passed {2*turns:,} stateful calls "
      f"and a reset across {len(marks)} collections.")
