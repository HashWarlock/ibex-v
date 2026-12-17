#!/usr/bin/env python3
"""Collect offline license texts for the Expo tools, SDKs and Cargo dependencies."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import tomllib

TOOLS = Path(__file__).resolve().parent
REVISION = "d6968a41acdacf3c0c6f3066ce72da7a62c7573b"
OXC = "74e5e665ab8227c3d43abf3ce0e4383830e80c12"
LICENSE = re.compile(r"^(?:licen[cs]e|unlicense|copying|copyright|notice|authors)", re.I)
# rustc emits absolute paths in Makefile-style .d files and escapes spaces.
REGISTRY = re.compile(r"(?<!\S)(/(?:\\ |\S)*/registry/src/[^/\s]+/[^/\s]+)/")


def built_crates(src):
    release = src / "target/release"
    for binary in ("ibex3", "ibex3c", "ibex3-agent", "libibex_aot_rt.a"):
        if not (release / binary).is_file():
            raise SystemExit(f"Missing {binary}. Complete the locked release build first.")
    if len(list((release / "deps").glob("ibex3-*.d"))) < 2:
        raise SystemExit("Build the default and all-features ibex3 variants in the same target.")
    packages = tomllib.loads((src / "Cargo.lock").read_text())["package"]
    locked = {f"{p['name']}-{p['version']}" for p in packages if p.get("checksum")}
    dirs = {}
    for dep in sorted(release.glob("**/*.d")):
        for raw in set(REGISTRY.findall(dep.read_text())):
            path = Path(raw.replace("\\ ", " "))
            if path.name not in locked:
                raise SystemExit(f"Unrecognized crate {path.name}. Use a clean build directory.")
            dirs[path.name] = path
    if not dirs:
        raise SystemExit("No registry sources in release dependency files.")
    return sorted(dirs.values(), key=lambda d: d.name)


def licenses(crate):
    files = {p.name: p for p in crate.iterdir() if p.is_file() and LICENSE.match(p.name)}
    if not files and crate.name.startswith("oxc_"):
        # These published archives include only src/. Check the recorded Git revision.
        vcs = json.loads((crate / ".cargo_vcs_info.json").read_text())
        if vcs["git"]["sha1"] == OXC:
            files[f"https://github.com/oxc-project/oxc/blob/{OXC}/LICENSE"] = TOOLS / "expo-notices.oxc.txt"
    if not files:
        raise SystemExit(f"Missing license text for {crate.name}. Review the crate before packaging.")
    return sorted(files.items())


def notices(src):
    head = subprocess.check_output(["git", "-C", src, "rev-parse", "HEAD"], text=True).strip()
    if head != REVISION:
        raise SystemExit(f"Expected expo/ibex at {REVISION}, found {head}")
    crates = built_crates(src)
    parts = [
        "Expo Ibex · ibex3, ibex3-full, ibex3c, ibex3-agent and libibex_aot_rt.a",
        "Includes Expo's TypeScript and Python agent SDKs and upstream tests.",
        f"https://github.com/expo/ibex/tree/{head}",
        "", (src / "LICENSE").read_text().strip(), "",
        f"Cargo registry packages used during the build ({len(crates)})",
        "License texts with identical content share a numbered entry.",
    ]
    texts = {}
    for crate in crates:
        pkg = tomllib.loads((crate / "Cargo.toml").read_text())["package"]
        parts.extend(["", f"{pkg['name']} {pkg['version']} · {pkg['license']}",
                      f"https://crates.io/crates/{pkg['name']}/{pkg['version']}"])
        for label, file in licenses(crate):
            text = file.read_text().strip()
            number = texts.setdefault(text, len(texts) + 1)
            parts.append(f"  [{number}] {label}")
        if pkg["name"] == "oxc_allocator":
            parts.append("  Portions copyright 2014, 2015 The Rust Project Developers.")
        if pkg["name"] == "oxc_diagnostics":
            parts.append("  Portions copyright (c) 2023 Eyal Kalderon.")
    for text, number in texts.items():
        parts.extend(["", f"[{number}]", text])
    return "\n".join(parts) + "\n"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path, help="built expo/ibex checkout")
    parser.add_argument("-o", "--output", type=Path, default=TOOLS.parent / "EXPO-NOTICES.txt")
    args = parser.parse_args()
    args.output.write_text(notices(args.checkout.resolve()), encoding="utf-8")
    print(f"Generated {args.output}")
