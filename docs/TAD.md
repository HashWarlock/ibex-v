# Ibex V · Technical architecture

## Build and layout

The native product uses [[technology:vlang]] through mise. There are no VPM runtime dependencies. The generator and catalog checks live in Hashstack. [[technology:Node.js]] runs the MCP server and differential tests. The optional [[technology:Rust]] toolchain builds the upstream tools. See [[rule:vm-contract]] for the additional catalog requirements.

| Component | Files | Responsibility |
| --- | --- | --- |
| [[component:Compiler]] | `ibex/lexer.v`, `ibex/compiler*.v` | Lex UTF-8 input, parse statements and expressions, erase types, emit instructions with source lines |
| [[component:Bytecode]] | `ibex/code.v`, `ibex/codec*.v` | Verify stack, lexical depth, jump targets and operands, read VIB v1 and v2, write v2 |
| [[component:Interpreter]] | `ibex/prepare.v`, `ibex/vm.v`, `ibex/value.v`, `ibex/operators.v`, `ibex/properties.v` | Execute instructions with lexical scopes, value semantics and reference identity |
| [[component:Builtins]] | `ibex/builtins.v`, `ibex/json.v` | Provide selected standard operations, captured logs, seeded randomness and native callback dispatch |
| [[component:Embedding]] | `ibex/config.v`, `ibex/session.v`, `ibex/session_bytes.v` | Expose grants, repeated calls and in-memory checkpoints |
| [[component:CLI]] | `cmd/ibex-v/` | Handle files, stdin, flags, diagnostics, JSON and process status |
| [[component:Expo]] | `expo/`, `cmd/ibex-v/expo.v`, `tools/build-expo.sh` | Run the pinned upstream compiler and VM as sibling processes |
| [[component:Linked VM]] | `linked/`, `cmd/ibex-v/linked.v` | Run upstream IBC in-process through a V binding to a Rust library loaded on demand, with a static build option |
| [[component:MCP]] | `mcp/server.mjs`, `mcp/engines.mjs`, `mcp/sessions.mjs` | Validate tool calls, isolate subprocesses and retain compiled artifacts |

## Engine boundaries

[[mcp:exposes:Ibex]] launches each engine through a fixed argument vector. Inline source goes through stdin and cannot request a file resolver. For trusted files the native CLI can statically link a bounded, acyclic graph of local JavaScript and TypeScript modules. The other two modes delegate source resolution to the upstream compiler. [[ddr:0004-bytecode-cache]] defines the lifetime of a compiled [[data:Artifact]]. See [[adr:0003-expo-compatibility]] for engine selection and [[document:docs/compatibility.md]] for measurements.

## Native execution

The compiler emits a stack program directly. Slot zero is the script body. A closure carries its function slot and lexical environment. Function arguments enter a new scope and closures retain the captured bindings. A bytecode verifier walks each reachable instruction, rejecting inconsistent stack or scope depths when control flow merges. [[document:docs/format.md]] defines the wire format.

Preparation reuses the verifier's stack heights for direct operand indexing and parses numeric constants once. Functions with at most 16 parameters and binding sites combined can use indexed local slots when they create no closures. Shadowed bindings are restored on scope exit. Other functions keep heap scopes. Computed array indices and numeric operators have specialized paths. The VM can group adjacent operations when their types, available fuel and allocation budget permit. With a deadline active the VM checks the clock at instruction boundaries. A timed top-level session replay performs one deadline check before committing the cached operation. The entry frame can also allocate uncaptured block bindings in slots. A nested closure that might read a block binding disables that optimization.

Numeric loops operate on unboxed registers when bounds, writes and the instruction trace can be verified. Compiled arithmetic callbacks use guarded parameter and own-field reads. Dense map and reduction operations reuse their internal argument buffer when the whole callback can run without guest side effects. Loop traces can include a verified call after a real invocation supplies a reusable numeric result. Uncertain types, accessors, low budgets and deadlines retain ordinary dispatch. A single guarded numeric result can be reused within an isolated realm. A counted reduction can reuse a term independent of both counter and accumulator after a verified, side-effect-free iteration. The interpreter repeats the addition or subtraction in order, paying the full observed cost for every trip. Session numeric paths are guarded register programs over changing arguments and private numeric fields held stable across a verified sequence of turns. Direct calls to known Math methods can bypass namespace construction while the namespace remains unobserved. A VIB launch combines validation with plan construction. Ordinary records use private metadata only when required, and scalar leaves of cached JSON trees detach their field map before mutation. See [[adr:0005-native-optimization]].

Each suspended generator holds its scope, operand stack and handlers. Promise jobs drain at the end of a turn. The exception mechanism distinguishes guest exceptions from resource and capability failures. The latter stop the run.

Each instruction consumes one fuel unit. A monotonic deadline is checked between instructions. The logical guest allocation budget charges selected allocations including scopes, collection growth, concatenation and captured output. It does not measure total resident memory. The optimized Linux CLI defers its initial collection until the heap contains allocations. The [collector test](../tools/test-cli-gc.py) checks launch and session behavior before installation. The VM uses the V runtime's garbage collector, limits interpreted call depth to 128 and stores no compiled machine code.

## Worker lifetime

The server may keep one replay worker for matching bytecode and control settings. Each request creates a new realm. Clearing or evicting the entry also stops that worker.

A persistent MCP [[data:Session]] owns one V or linked worker process and a private directory. Its handle lasts for the connection, subject to the session limits in [the MCP contract](mcp.md). Each call resets fuel and time. The isolated V worker can certify up to 64 identical pure numeric responses within its remaining capacity. It reconciles consumed credits before another invocation and discards any unneeded credits when the realm ends. The heap budget accumulates until reset. A failed guest call can leave earlier mutations visible. A CLI session uses the same line-delimited JSON commands. [[document:docs/bytecode-cache.md]] describes disk integrity checks and invalidation.

## Replay and verification

Use the same program, arguments, seed, fixed time, initial host state and deterministic callbacks for reproducible runs. The wall-clock timeout is optional and can change outcomes. A checkpoint traverses bindings and reachable cells by identity. Restoring the existing cells preserves host aliases and cycles. See [[ddr:0002-shared-state]].

`mise run test` runs native unit and integration tests. `mise run demo` exercises a typed route selection. `mise run embed` executes a host callback and a rollback. `node tools/compare.mjs` after building compares primitive and object coercion with Node. A difference requires reviewing the specific expression. This finite comparison does not establish ECMAScript conformance.

## Network decisions

The [[component:Network agent]] validates a [[data:Device registry]] before serving requests. It matches the inbound grammar, resolves logical ports, and checks directed routes and device grants. The VM receives bounded evidence rows and a scoring policy. Each call starts from the same checkpoint. V verifies the selected template and the resulting intent before the [[api:consumes:Device connector]] can receive a read. The contract for [[data:Network decision]] and the scalar response codecs is in [the network agent guide](network-agent.md).

The agent consumes a closed export of [[document:docs/network-memory/inventory.json]] and its referenced profiles and reviews. The policy requires clarification for unresolved alternatives. The [[api:exposes:Network control]] path gates typed changes on exact target and firmware, grants, an expected value, an approved digest and verified readback. The [[api:consumes:Change connector]] has a dedicated compare-and-set protocol. No write adapter is exposed to the guest VM.
