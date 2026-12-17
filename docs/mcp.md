# Ibex V over MCP

Run and compare JavaScript and TypeScript in an MCP client over local stdio. Each connection starts a server with its own bytecode cache. Use `ibex_run` for a fresh execution or `ibex_session_open` to keep variables alive between calls. Keep the extracted directory together.

## Connect

Use Node 24 and the binaries in `bin/`. The prebuilt bundle targets Linux x86-64 with glibc 2.39 or later. Other hosts need a [local build](build-expo.md) and a native V build. From the extracted `ibex-v/` directory, run

```sh
node mcp/test.mjs
node mcp/sessions-test.mjs
node mcp/config.mjs
node mcp/config.mjs --codex
```

The first two commands test the 12 tools over real stdio connections, including cache eviction and session cleanup. The last two print JSON for clients that accept `mcpServers` and TOML for Codex, respectively. Merge the appropriate output into your client configuration and reconnect. These commands leave your configuration unchanged. Run the generator again if you move the bundle. Use `mise exec -- node` in place of `node` if Node is managed by the project's mise manifest.

Alternatively, register the server with the Codex CLI from this directory.

```sh
codex mcp add ibex_v -- node "$PWD/mcp/server.mjs"
```

Most clients require absolute paths. Here is the JSON shape, with example paths.

```json
{
  "mcpServers": {
    "ibex_v": {
      "command": "/usr/bin/node",
      "args": ["/opt/ibex-v/mcp/server.mjs"]
    }
  }
}
```

The server negotiates MCP 2025-11-25, 2025-06-18, 2025-03-26 or 2024-11-05. It accepts JSON-RPC 2.0, one line per message. It supports initialization, ping, tools/list and tools/call. Starting `node mcp/server.mjs` directly waits for a client on stdin.

## Choose an engine

| `engine` | Compiler and runtime | Fresh execution | Persistent sessions |
| --- | --- | --- | --- |
| `expo` | Expo `ibex3c` compiles IBC, `ibex3` runs it | Default | No |
| `v` | Native V compiler and VM, VIB format, JS/TS subset | Yes | Default for source |
| `linked` | Expo `ibex3c` compiles IBC, the Expo VM linked into `ibex-v` runs it | Yes | Yes |

Version 0.6.0 probes `bin/ibex-v --engine linked --json --describe` at connection startup. Check `engines`, `sessionEngines` and `linkedAvailable` in `ibex_describe`. A build without the linked runtime omits it from the tool schemas and rejects `engine: "linked"`. Reconnect after changing binaries. Set `IBEX_REQUIRE_LINKED=1` when running the MCP tests to require linked coverage.

To use a private class field in a fresh linked VM, run this command on a linked build.

```sh
node mcp/client.mjs ibex_run '{"engine":"linked","source":"class Counter { #n = 0; next() { return ++this.#n; } } const c = new Counter(); function next() { return c.next(); }","call":"next"}'
```

## Run a first comparison

`ibex_compare` always compares `v` with `expo`. Ask your client to call it with these arguments.

```json
{
  "source": "function answer(): number { console.log('ready'); return 6 * 7; }",
  "call": "answer"
}
```

Expect `match: true`, both results displayed as `"42"`, and one `ready` log per engine. The built-in client runs the same request without installing an MCP application.

```sh
node mcp/client.mjs list
node mcp/client.mjs ibex_describe
node mcp/client.mjs ibex_compare '{"source":"function answer(): number { return 6 * 7 }","call":"answer"}'
node mcp/client.mjs ibex_run '{"source":"class Price { amount() { return 21 } } function total() { return new Price().amount() * 2 }","call":"total"}'
node mcp/client.mjs ibex_run '{"source":"while (true) {}","fuel":100}'
```

The class example uses Expo by default. The last command deliberately exhausts fuel and returns a tool failure.

## Keep state on one connection

A V session can authorize up to 64 consecutive, identical zero-argument calls to a proven side-effect-free numeric function. The server checks the worker, function name and deadline and returns the same report while this allowance lasts. The VM caps the allowance by available guest memory, charges the exact number used before the next worker call and resets fuel per invocation. Reset and close discard the entire old realm. If a private reset fails the server closes that session. The allowance stays private to the server and worker, with no client-supplied count. Stateful functions and linked sessions always run in their worker.

Each `node mcp/client.mjs` invocation starts a new server. For a sequence of calls, keep the same MCP connection open. Run this example from the project root with Node 24. It uses the bundled client and needs no npm packages. Set `engine` to `'linked'` in the example to use the linked Expo VM.

```sh
node --input-type=module <<'JS'
import { withServer } from './mcp/client.mjs';

await withServer(async client => {
  async function invoke(name, args) {
    const report = await client.call(name, args);
    if (!report.ok) throw new Error(report.error?.message ?? JSON.stringify(report));
    return report;
  }
  const engine = 'v';
  const input = { engine, source: 'let n = 0; function next() { n++; return n; }' };
  const { digest } = await invoke('ibex_check', input);
  const { sessionId } = await invoke('ibex_session_open', { digest, engine });
  const next = () => invoke('ibex_session_call', { sessionId, call: 'next' });
  try {
    console.log((await next()).result);                    // 1
    console.log((await next()).result);                    // 2
    const fresh = await invoke('ibex_run', { ...input, call: 'next' });
    console.log(fresh.cacheHit, fresh.result);             // true 1
    await invoke('ibex_session_reset', { sessionId });
    console.log((await next()).result);                    // 1
  } finally {
    await invoke('ibex_session_close', { sessionId });
  }
});
JS
```

You can also pass `input` directly to `ibex_session_open`. Opening runs the top-level code once. Each call returns its own logs and displayed result. Globals, captured variables and the seeded random sequence persist. Two opens of the same program create independent VMs.

- **Input.** Open accepts exactly one of `source` or a cached session `digest`. Use `language` only with source. Choose `v` or `linked` at open. Subsequent commands use that engine and take the returned `sessionId`.
- **Controls.** Set fuel, timeout, heap, seed and clock at open. Fuel and the execution deadline restart for each call. In V, `heapMiB` bounds cumulative guest allocations across initialization and calls. In linked, it limits the managed VM heap. Reset reruns initialization with the original settings, restores the budget and keeps the same handle.
- **Failures.** Failed initialization returns no handle. Guest exceptions can leave mutations in place. Native V can continue after fuel exhaustion. A linked session needs `ibex_session_reset` after fuel, execution deadline or heap exhaustion. A worker crash, oversized reply or server deadline can invalidate the handle.
- **Lifetime.** Up to four sessions can be open per connection across both session engines. A session expires after five minutes idle. Close releases its worker and invalidates its UUID. Disconnecting releases all workers. To recover from an expired handle, open a new session from source or a digest still in the cache.

## Contract

| Tool | Arguments | Result |
| --- | --- | --- |
| `ibex_describe` | `{}` | Versions, pinned Expo commit, formats, cache occupancy and limits, session engines and limits |
| `ibex_check` | Source options | Compiler diagnostics or a bytecode digest. Skips execution and static type checking |
| `ibex_run` | Source and run options | Engine, source hash, bytecode digest, displayed result, logs, fuel and errors |
| `ibex_compare` | Source and run options, omit `engine` | Both reports plus `match`, `sameResult` and `sameLogs` |
| `ibex_disassemble` | Source options | Instruction listing |
| `ibex_compile` | Source options, optional `includeBytes` boolean | Digest, format, length and optional Base64 bytecode |
| `ibex_run_bytecode` | `digest`, optional `engine` and run options | Fresh execution using the selected cache entry |
| `ibex_cache_clear` | `{}` | Evict all compiled artifacts on this connection and return the count in `cleared` |
| `ibex_session_open` | Source or `digest`, optional session `engine` and numeric controls | `sessionId`, bytecode metadata and initialization report |
| `ibex_session_call` | `sessionId`, `call` | Report for a zero-argument function in the live VM |
| `ibex_session_reset` | `sessionId` | New initialization report |
| `ibex_session_close` | `sessionId` | Close report with `ok: true` on success |

**Source options.** Supply nonblank `source` up to 65,536 UTF-8 bytes, without NUL. Optional `language` selects the Expo parser for `expo` and `linked`, `ts` by default or `js`. V accepts its combined JS/TS subset. Only inline source is accepted. Use the [CLI](cli.md) for a trusted multi-file project.

**Run options.** Use `call` for a global zero-argument function with an ASCII identifier of up to 128 characters. A top-level expression yields its value in V and typically `undefined` in Expo. Results use the engine's display strings. Comparison checks successful completion, displayed result and ordered console levels and messages. A truncated Expo log or an unhandled rejection prevents a match. Identical display strings can represent different JS types. Use explicit assertions in the guest when types matter.

| Control | Default | Allowed integers |
| --- | ---: | --- |
| `fuel` | 1,000,000 | 1 to 10,000,000 |
| `timeoutMs` | 1,000 | 1 to 3,000 |
| `heapMiB` | 32 | 4 to 64 |
| `seed` | 1 | 0 to 9,007,199,254,740,991 |
| `nowMs` | 0 | −8,640,000,000,000,000 to 8,640,000,000,000,000 |

**Responses.** Read `structuredContent` or parse the JSON in `content[0].text`. Invalid arguments yield JSON-RPC error −32602. Compilation and runtime errors set `isError`. A completed comparison with a difference returns `match: false` and both reports, even when just one engine fails to compile. Guest output is untrusted data.

## Cache and replay

`ibex_check`, `ibex_compile`, `ibex_run`, both sides of `ibex_compare` and `ibex_session_open` share successful compilations. `ibex_disassemble` bypasses the cache. The key combines engine, language and `sourceHash` (SHA-256 of the exact UTF-8 source). A report with `cacheHit: true` reused bytecode. Each ordinary run still initializes a fresh VM with its own controls.

For V and linked bytecode, one connection can retain one replay process keyed by artifact, engine and execution controls. Each replay starts a fresh VM. Changing that key, clearing or evicting the entry, or disconnecting closes the worker. It expires after five idle minutes and rotates at the next request after 128 calls or one second of active work. A replay worker shares the five-second cumulative CPU limit for one-shot processes. The server and CLI in this release use a private protocol and should be upgraded together.

Pass the returned `digest` (SHA-256 of compiled bytes, prefixed with `sha256:`) to `ibex_run_bytecode` alongside an optional function name in `call`. No tool accepts a file path, an uploaded executable or arbitrary bytecode.

`expo` and `linked` can emit identical IBC. They share a digest in that case and occupy separate cache entries. To select an entry explicitly, supply the same `engine` and `digest` used for compilation. A missing entry returns an error. When you omit `engine`, these rules apply regardless of which entry was used most recently.

| Cached engines for the digest | `ibex_run_bytecode` | `ibex_session_open` |
| --- | --- | --- |
| `v` | `v` | `v` |
| `expo` | `expo` | Error. Compile with `linked` to start a session |
| `linked` | `linked` | `linked` |
| `expo` and `linked` | `expo` | `linked` |

Each connection keeps up to eight entries in memory, at most 512 KiB each. A hit refreshes the entry. Adding a ninth evicts the least recently used one. If a digest expires, submit the source again. `ibex_cache_clear` empties the cache and leaves live sessions usable, including reset. Disconnecting drops the cache. The [CLI disk cache](bytecode-cache.md) is separate.

## Execution boundary

Compilation and one-shot runs use private temporary directories. Each session has a dedicated worker and temporary directory for its lifetime. The server launches fixed binaries with separate arguments, an isolated environment and no shell. It disables feedback and uses the single-source compiler without a filesystem resolver. Requests run sequentially. Incoming lines are limited to 512 KiB. Each one-shot subprocess and each session command has a five-second deadline and a 512 KiB output limit.

On Linux with `/usr/bin/prlimit`, each compiler or VM child process has a 1 GiB address space limit, a 1 MiB file size limit and core dumps disabled. CPU limits are five seconds per one-shot child and 60 seconds over a session worker's entire lifetime, including resets. Check `linuxPrlimit` in `ibex_describe` for availability.

This is a local developer tool. VM budgets do not isolate the host OS. Use a disposable, resource-limited environment for untrusted code. Keep the tools behind a trusted client and avoid sharing secrets in source. The server never listens on a network socket. The separate Hashstack memory server indexes catalog data and documents only.

## Independent SDK check

The optional SDK test checks tool discovery, comparison, replay, cache reuse and every advertised session engine across cache clearing and reset. Run from the project root.

```sh
sandbox=$(mktemp -d)
npm install --prefix "$sandbox" --ignore-scripts @modelcontextprotocol/sdk@1.32.2
cp mcp/sdk-test.mjs "$sandbox/"
node "$sandbox/sdk-test.mjs" "$PWD/mcp/server.mjs"
```
