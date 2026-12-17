#!/usr/bin/env python3
"""Measure a fresh VM and repeated calls with changed basket inputs."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import math
import os
from pathlib import Path
import platform
import shutil
from statistics import median
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
POLICY = HERE / "policy.js"
BASE = (2, 3, 1)
CENTS = (1200, 650, 425)
SEED = 11989


def resolved(path):
    return Path(path).resolve()


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def price(line, quantity, express):
    """Independent integer oracle, half a cent rounds up."""
    counts = list(BASE)
    counts[line] = quantity
    subtotal = sum((unit * qty * (9 if qty >= 3 else 10) + 5) // 10
                   for unit, qty in zip(CENTS, counts))
    delivery = 950 if express else 500 if subtotal < 5000 else 0
    return subtotal + delivery


def make_tape(path, count):
    # Cover each combination once per block, with reproducible order across Python versions.
    deck = [(i, n, rush) for i, original in enumerate(BASE)
            for n in range(10) if n != original for rush in (0, 1)]
    draws = []
    for block in range(math.ceil(count / len(deck))):
        def order(row):
            return hashlib.sha256(f"{SEED}:{block}:{row}".encode()).digest()
        group = sorted(deck, key=order)
        if draws and draws[-1] == group[0]:
            group.reverse()
        draws.extend(group)
    draws = draws[:count]
    if draws[0] == draws[-1]:
        draws[-1], draws[-2] = draws[-2], draws[-1]
    prices = [price(*args) for args in draws]
    path.write_text("".join(f"{i} {n} {rush} {value}\n"
                            for (i, n, rush), value in zip(draws, prices)), encoding="ascii")
    return prices


def stats(samples, operations):
    values = sorted(v / operations for v in samples)
    mid = median(values)
    return {"median": mid, "p95": values[math.ceil(len(values) * .95) - 1],
            "mad": median(abs(v - mid) for v in values)}


def run(*cmd):
    return subprocess.check_output([str(a) for a in cmd], cwd=ROOT, text=True).strip()


def measure(tmp, args):
    rounds, warmups, calls = (2, 1, 100) if args.quick else (100, 10, 1000)
    os.environ["IBEX3_FEEDBACK"] = "off"
    for name in ("NODE_OPTIONS", "NODE_COMPILE_CACHE"):
        os.environ.pop(name, None)
    tape = tmp / "orders.txt"
    prices = make_tape(tape, calls)
    vib, ibc = tmp / "policy.vib", tmp / "policy.ibc"
    source = POLICY.relative_to(ROOT)
    run(args.v_compiler, "compile", "--engine", "v", source, "-o", vib)
    run(args.expo_compiler, source, "-o", ibc)

    commands = {"v": [args.v_host, vib], "expo": [args.expo_host, ibc]}
    files = {"vib": vib, "ibc": ibc, "tape": tape, "vHost": args.v_host,
             "expoHost": args.expo_host, "vCompiler": args.v_compiler,
             "expoCompiler": args.expo_compiler}
    for file in ("main.rs", "main.v", "policy.js", "run.py", "node.mjs", "build-expo.sh"):
        files[file] = HERE / file
    versions = {"vCompiler": run(args.v_compiler, "--version"),
                "expoCompiler": run(args.expo_compiler, "--version")}
    if args.node:
        node = shutil.which("node")
        if not node:
            raise SystemExit("--node requires Node on PATH")
        commands["node"] = [node, HERE / "node.mjs", source]
        files["node"] = Path(node)
        versions["node"] = run(node, "--version")
    samples, summary = {}, {}
    for engine, command in commands.items():
        data = json.loads(run(*command, tape, rounds, warmups))
        if (data["coldPrices"] != prices[warmups:warmups + rounds]
                or data["checksums"] != [sum(prices)] * rounds):
            raise ValueError(f"{engine} returned an incorrect price or checksum")
        for key in ["coldNs", "firstNs", "hotNs"] + ([] if engine == "node" else ["hotFuel"]):
            if len(data[key]) != rounds or any(type(x) is not int or x <= 0 for x in data[key]):
                raise ValueError(f"Invalid {engine} {key}")
        if any(a > b for a, b in zip(data["firstNs"], data["coldNs"])):
            raise ValueError(f"Inconsistent timers for {engine}")
        samples[engine] = data
        summary[engine] = {"cold": stats(data["coldNs"], 1), "first": stats(data["firstNs"], 1),
                           "hotPerCall": stats(data["hotNs"], calls)}
    cpu = platform.processor()
    if Path("/proc/cpuinfo").is_file():
        cpu = next((line.partition(":")[2].strip() for line in
                    Path("/proc/cpuinfo").read_text().splitlines()
                    if line.startswith(("model name", "Hardware"))), cpu)
    meta = {"cpu": cpu, "utc": datetime.now(timezone.utc).isoformat(), "platform": platform.platform(),
            "python": platform.python_version(), "versions": versions, "seed": SEED,
            "rounds": rounds, "warmups": warmups, "callsPerBatch": calls,
            "distinctPrices": len(set(prices)), "expectedChecksum": sum(prices),
            "engineOrder": list(commands), "sha256": {k: digest(p) for k, p in files.items()}}
    ratios = {name: summary["v"][name]["median"] / summary["expo"][name]["median"]
              for name in summary["v"]}
    return {"metadata": meta, "summaryNs": summary, "vOverExpoMedian": ratios, "samples": samples}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--v-host", type=resolved, required=True)
    parser.add_argument("--expo-host", type=resolved, required=True)
    parser.add_argument("--v-compiler", type=resolved, default=ROOT / "bin/ibex-v")
    parser.add_argument("--expo-compiler", type=resolved, default=ROOT / "bin/ibex3c")
    parser.add_argument("--node", action="store_true", help="also time Node's V8 context API")
    parser.add_argument("--quick", action="store_true", help="run a small validation pass")
    with TemporaryDirectory(prefix="ibex-varying-") as scratch:
        print(json.dumps(measure(Path(scratch), parser.parse_args()), indent=2))
