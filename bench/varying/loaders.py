#!/usr/bin/env python3
"""Alternate the released one-pass API with decode + open_session, using the same guest."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory

import run

HERE = Path(__file__).resolve().parent
VARIANTS = ("direct", "double")


def report(directory):
    groups = {}
    ref = None
    for variant in VARIANTS:
        batches = [json.loads((directory / f"{variant}-{i:02}.json").read_text()) for i in range(10)]
        meta = batches[0]["metadata"]
        hashes = meta["sha256"]
        source = "main.v" if variant == "direct" else "double-pass.v.txt"
        assert hashes["main.v"] == run.digest(HERE / source)
        for batch in batches:
            m = batch["metadata"]
            assert m["sha256"] == hashes
            common = {k:v for k,v in hashes.items() if k not in ("vHost", "main.v")}
            if ref is None:
                ref = common
            assert common == ref and m["rounds"] == 100 and m["callsPerBatch"] == 1000
            for engine in ("v", "expo", "node"):
                assert batch["samples"][engine]["checksums"] == [6854184] * 100
                assert batch["samples"][engine]["coldPrices"] == batches[0]["samples"]["v"]["coldPrices"]
        results = {}
        for field in ("coldNs", "firstNs", "hotNs"):
            scale = 1000 if field == "hotNs" else 1
            values = {engine: [n for d in batches for n in d["samples"][engine][field]]
                      for engine in ("v", "expo", "node")}
            assert all(len(a) == 1000 for a in values.values())
            result = {e:run.stats(v, scale) for e,v in values.items()}
            result["losses"] = sum(v > x for v,x in zip(values["v"],values["expo"]))
            results[field] = result
        groups[variant] = results
    return groups


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path)
    parser.add_argument("--hosts", type=Path, help="directory with direct, double and varying hosts")
    args = parser.parse_args()
    if args.hosts:
        args.output.mkdir(parents=True, exist_ok=False)
        for i in range(10):
            for variant in VARIANTS[::1 if i % 2 == 0 else -1]:
                opts = argparse.Namespace(quick=False, node=True,
                    v_host=(args.hosts / variant).resolve(), expo_host=(args.hosts / "varying").resolve(),
                    v_compiler=run.ROOT / "bin/ibex-v", expo_compiler=run.ROOT / "bin/ibex3c")
                with TemporaryDirectory() as work:
                    data = run.measure(Path(work), opts)
                if variant == "double":
                    data["metadata"]["sha256"]["main.v"] = run.digest(HERE / "double-pass.v.txt")
                (args.output / f"{variant}-{i:02}.json").write_text(json.dumps(data, indent=2)+"\n")
    print(json.dumps(report(args.output), indent=2))
