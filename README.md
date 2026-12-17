# Ibex V 0.6.0

Run JavaScript and TypeScript with a V interpreter, embed a VM or connect a local MCP client. **Native V passed 185/185 pinned [Expo Ibex](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b) CLI cases.** The V compiler and VM work independently of the upstream runtime. [Results and limits](docs/compatibility.md) · [Speed and memory](docs/benchmarks.md)

## Translate network requests with Ibex V

The [network agent](docs/network-agent.md) maps read-only SNMP, CLI and API requests across registered firmware versions. Try a fixture round trip, then inspect the registry or connect the two local MCP tools.

```sh
mise run net-demo
bin/ibex-net catalog
bin/ibex-net mcp --registry examples/network/registry.json
```

The first example maps an SNMP interface index to a new API path and returns the original status code. The last four examples show how the policy handles tied targets, ambiguous commands, a missing permission and a denied intent.

Run `mise run net-eval` for [620 offline vendor cases](docs/network-evaluation.md). Open `bin/network-eval/report.html` to inspect decisions and compare target-selection policies. Use one explicit target for forwarding. The port-specific routing test exposed wrong-device choices when the intended switch had a lower prior.

## Start with the Linux x64 ZIP

Extract the whole archive. Open a shell in `ibex-v/`. The supplied binaries require glibc 2.39 or later. The CLI runs directly. MCP uses Node 24 with zero npm dependencies.

```sh
bin/ibex-v --engine v --call main --print-result -e 'function main(): number { return 6 * 7 }'
node mcp/test.mjs
node mcp/sessions-test.mjs
node mcp/config.mjs
```

Expect `42`, then successful checks for the 12 tools. Paste the generated configuration into your MCP client, or use `node mcp/config.mjs --codex` for Codex TOML. The client launches `mcp/server.mjs` on demand over stdio. [Connection guide and tool examples](docs/mcp.md)

Try a comparison directly from a shell.

```sh
node mcp/client.mjs ibex_compare '{"source":"function main() { return 6 * 7 }","call":"main"}'
```

| Use case | Entry point | Execution |
| --- | --- | --- |
| Expo-compatible source and `.ibc` | `bin/ibex-v --engine expo` or [V client](docs/expo-embedding.md) | Pinned upstream processes |
| Persistent Expo IBC | `bin/ibex-v --engine linked` or [V binding](linked/README.md) | Upstream VM linked into V, sibling compiler for source |
| Local tool calls | [MCP](docs/mcp.md) | Expo by default, V and linked selectable |
| Shared V host state and checkpoints | [Native V embedding](docs/embedding.md) | In-process V subset |
| Native V source and `.vib` | `bin/ibex-v` or `--engine v` | V interpreter, no Rust or Node dependency |
| Full upstream CLI options, SDKs and AOT | [Expo tools](docs/build-expo.md) | Direct binaries in `bin/` |

The CLI selects V by default. For an MCP source run, set `"engine": "v"` to exercise the independent implementation. The V CLI supports acyclic relative imports within the entry directory. All three file compilers can read dependencies. Inline source and MCP have no local module resolver. Use trusted inputs and isolate untrusted code at the OS level. [CLI reference](docs/cli.md)

## Reuse the VM or just its bytecode

For repeated calls to the same program, open one native V [session](docs/cli.md). This example prints five JSON reports. The two calls return `1` and `2`, then the last call after reset returns `1`. Closing stdin releases the VM.

```sh
printf '%s\n' '{"op":"call","call":"next"}' '{"op":"call","call":"next"}' \
  '{"op":"reset"}' '{"op":"call","call":"next"}' | \
  bin/ibex-v session --json -e 'let n=0; function next(){ return ++n; }'
```

The [MCP session example](docs/mcp.md#keep-state-on-one-connection) uses the same VM over one connection. MCP reuses compiled bytecode for all three engines. Choose `linked` for persistent Expo VM calls. Ordinary runs still start with fresh globals. To reuse compiled V bytecode across CLI launches, pass [`--cache-dir`](docs/bytecode-cache.md) with a private directory.

Against stock Expo, V met all 58 primary targets in each of three runs under default scheduling. The broader audit met 93/97 pooled targets. V took longer in 21 of 1,500 source launches and 143 of 1,500 precompiled launches. The [strict check](bench/README.md) reports those losses. The [combined CSV](bench/scorecard-0.6.0.csv) also covers a separate single-CPU control.

[Performance comparison](docs/benchmarks.md) · [Run the benchmarks](bench/README.md) · [Raw measurements](bench/results-0.6.0/)

The distributed Linux CLI uses `mise run release-optimized`. It needs GCC with GNU ld 2.38+ to rebuild. The two profile passes exercise inventory, scoping, destructuring and recursion examples. The timed policies are excluded. The CLI loads the trusted sibling `bin/libibex_linked.so` only for the linked engine. Keep it alongside the executable.

## Build and try the V engine

Use a POSIX shell with [mise](https://mise.jdx.dev/) and a working C build environment. Review [mise.toml](mise.toml) before trusting it. The manifest pins V 0.5.3 and Node 24.22.3. See [building the Expo tools](docs/build-expo.md) to replace the bundled upstream binaries. Run commands from this directory.

```sh
mise trust
mise install
mise run test
mise run demo
```

The demo builds `bin/ibex-v` and runs [examples/routes.ts](examples/routes.ts). The 12-minute route is closed, so the script picks the 15-minute route to Pines. A Linux x64 bundle with a prebuilt executable can run the next commands directly.

```sh
bin/ibex-v examples/routes.ts --print-result
bin/ibex-v --json -e 'const xs: number[] = [2, 4, 6]; xs.map(x => x * x).join(",")'
bin/ibex-v compile examples/routes.ts -o bin/routes.vib
bin/ibex-v check bin/routes.vib
bin/ibex-v disassemble bin/routes.vib
bin/ibex-v --json bin/routes.vib
```

The first command prints

```text
Take Pines (15 min)
15
```

For an optimized native **interpreter** build, run `mise run release`. Run `mise run release-linked` to restore the three-engine CLI. Keep `bin/libibex_linked.so` beside it for in-process Expo execution. Use `mise run release-linked-static` to embed `bin/libibex_linked.a` instead. See the [linked build guide](linked/README.md). The guest script still runs as bytecode. [CLI reference](docs/cli.md) · [Bytecode format](docs/format.md)

## Embed in V

Run `mise run embed`. The [V host](examples/embed/main.v) provides inventory and a fee callback to [a typed policy](examples/embed/rules.ts). The guest mutates the same cells that the host reads. The host saves a checkpoint, quotes two units, rolls back, then commits three.

```text
Quote: 29. Available after reservation: 8
After rollback: 10 available, receipts []
Order: 36. Available: 7. Receipts [36]
```

Use `ibex.execute` for a fresh run or `ibex.open_session` for repeat calls. Read [the embedding contract](docs/embedding.md) for typed values, shared references, explicit callbacks and rollback behavior.

## Reproduce a run

```sh
bin/ibex-v --json --seed 7 --now-ms 1234 -e 'console.log(Date.now()); Math.random()'
bin/ibex-v --json --fuel 100 -e 'while (true) {}'
bin/ibex-v --json --no-console -e 'console.log("hello")'
```

The first run repeats for a fixed seed and clock. The last two commands intentionally fail with statuses 3 and 6. The CLI captures console output, reports fuel consumption and includes original source lines on runtime failure.

Guest code has no built-in file, process or network access. **Use a separate isolated process for untrusted input.** The guest allocation budget covers selected operations. Apply OS memory caps separately. Wall-clock checks happen between instructions. Long native operations and callbacks can run past a deadline. Host callbacks run with the host's privileges.

## Tests and design

Run `mise run conformance-v` for native V, `mise run conformance` for Expo through the V CLI and `mise run mcp-conformance` for its single-source fixtures through MCP. `mise run compat` checks differences between engines. The [compatibility report](docs/compatibility.md) includes known failures, test methodology and direct commands.

`mise run test` exercises the compiler, bytecode, operator coercions, JSON, VM, host sessions and CLI. For an optional comparison with Node, build first, then run `node tools/compare.mjs` with Node 24. It compares 23 operators across 400 input pairs each. It checks a fixed set of input values.

- [Solution architecture](docs/SAD.md) and [technical architecture](docs/TAD.md)
- [Bytecode decision](docs/decisions/ADR-0001-private-bytecode.md) and [shared state decision](docs/decisions/DDR-0002-shared-state.md)
- [Hashstack product record](product.json) and [standards](standards.json)

With the sibling `hashstack/` toolkit set up, rebuild the local catalog and follow a design decision.

```sh
cd ../hashstack
mise run hashstack -- sync --root ../ibex-v
mise run hashstack -- search checkpoint --root ../ibex-v
mise run hashstack -- neighbors data:Checkpoint --root ../ibex-v
```

The catalog is a draft. The product owner, technical owner, support team and approver require real IDs and names. `hashstack check` reports these gaps until those assignments are made. The native VM and tests run independently.

This independent project bundles [Expo's MIT-licensed tools](LICENSE-Expo). See [V notices](THIRD-PARTY.txt), [Expo dependency notices](EXPO-NOTICES.txt) and the `notices/` directory for the Rust runtime.
