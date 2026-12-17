# Embedding Ibex V

Import `ibex` from a V project containing the `ibex/` module. See [the working host](../examples/embed/main.v) and [its guest policy](../examples/embed/rules.ts). Run them from the project root with `mise run embed`.

## One-shot execution

```v
module main

import ibex

fn main() {
    program := ibex.compile('const price: number = 12; price * 3', 'price.ts') or { panic(err) }
    report := ibex.execute(program, ibex.Config{fuel: 2000, allow_console: false})
    if !report.ok {
        eprintln(report.error)
        return
    }
    println(report.result)
}
```

| API | Contract |
| --- | --- |
| `compile(source, filename) !Program` | Compile this JS/TS subset. The filename labels diagnostics. |
| `verify(program) !` | Check serialized size, instructions and control flow. |
| `encode(program) ![]u8` / `decode(bytes) !Program` | Convert to and from [verified VIB](format.md). |
| `execute(program, config) Report` | Evaluate in a fresh realm with builtins. |
| `execute_with_host(program, config, host) Outcome` | Also expose named globals and native callbacks. Returns a typed value and a report. |
| `open_session(program, config, host) !Session` | Run initialization once. The result is `session.initial`. Initialization failure raises a V error. |
| `open_bytecode_session(bytes, config, host) !Session` | Verify VIB, prepare instructions and start an isolated VM. |
| `session.call(name, args) Outcome` | Invoke a global function in the existing session. |
| `session.checkpoint() Checkpoint` / `session.restore(snapshot) !` | Save or restore reachable state in the same session. |

## Reuse a prepared program

Open one session per independent set of globals. Opening verifies the program, takes a private copy of its instructions and parameters, pre-parses numbers and initializes the module. Repeated calls reuse that work. Closing a CLI or MCP worker drops live state. In V, drop the session and any retained checkpoints when finished. A [disk cache](bytecode-cache.md) saves the VIB program only.

```v
program := ibex.compile('let n = 0; function next(){ n++; return n; }', 'counter.js')!
mut session := ibex.open_session(program, ibex.Config{}, ibex.Host{})!
assert session.call('next', []).report.result == '1'
assert session.call('next', []).report.result == '2'
```

## Host boundary

Create scalars with `num`, `text`, `boolean` and `null_value`. The default `Value{}` is undefined. Create reference values with `object(map[string]Value)` and `array_value([]Value)`. These constructors copy the supplied container once. Keep the returned handle to observe guest mutations using `field(key)` and `at(index)`. Missing values return undefined. Read `kind` before using scalar payloads `n` or `s`. The callback type is `fn ([]ibex.Value) !ibex.Value`. Validate every argument in the host.

`Host.globals` supplies values. `Host.functions` supplies named callbacks. Both are read-only bindings but objects and arrays remain mutable. Grant only the minimum data and behavior required. Keep a session on one thread. Treat its program as immutable. A callback cannot be interrupted by the VM.

## Lifecycle and errors

`Config` supports `fuel`, `timeout_ms`, `max_heap_mb`, `seed`, `now_ms`, `allow_console`, `disable_memo` and `call`. See [CLI defaults](cli.md). Each call refreshes the time and instruction budget. The allocation budget accumulates for the session. A successful `Outcome` contains `value` and `report`. The report includes a display string, logs, corresponding log levels, fuel consumption, status and source frames on failure.

Failed calls may leave mutations. Save a checkpoint before speculative work and restore explicitly. Restore covers objects and environments reachable at the checkpoint, the random sequence and remaining allocation budget. It does not undo external effects, alter past reports or include unrelated host arguments supplied later. Checkpoints are in-memory only.

## Repeated numeric calls

A session can reuse one numeric result for a parameterless, side-effect-free function reading constant root bindings. The VM charges the same logical heap and fuel on a hit. External host bindings and shared object references disable reuse. A timed session starts the call clock and checks its deadline before committing a top-level replay. Timed code bypasses numeric traces and loop specialization. Native calls, guest field writes and checkpoint restoration invalidate the entry. Set `ibex.Config{disable_memo: true}` to recompute each answer. This setting also disables JSON template and invariant-term reuse. It still permits execution of verified numeric instructions in a compact register program.

After warmup, an isolated session can retain up to 16 numeric paths. Each uses a fixed bank of 128 registers. The recorder checks every register index before accepting a path and falls back to ordinary execution if the bank would overflow. It reloads numeric arguments and checks each branch and array index. Private record fields are inputs held in read-only registers until a turn invalidates them. Their values are available without another map lookup. The VM computes the numeric result before looking up its display string in a bounded table. An intervening ordinary call, checkpoint restore or escaped host reference invalidates assumptions. Writes are eligible only when the original field is restored on that path and no user callback can observe the temporary value. A miss invokes the interpreter. The first execution must agree on result bits, fuel and allocation cost before a path is trusted. The [optimization decision](decisions/ADR-0005-native-optimization.md) covers guards and measurements.

For upstream IBC in the same address space see the [linked API](../linked/README.md). Only the V interpreter supports native V object sharing and checkpoints.

For one-shot VIB launches, `ibex.execute_bytecode(bytes, config)!` validates the file and creates execution plans in one pass. The decoder still rejects malformed wire fields and the planner verifies control flow, operand ranges and stack heights before any guest instruction executes. Use `ibex.decode(bytes)!` to retain an inspectable program for later use.

For a persistent VM starting from compiled VIB, `open_bytecode_session` also verifies and prepares the program in one pass. Opening the same bytes again creates a separate guest. Each session retains its own globals until discarded.

```v
bytes := ibex.encode(ibex.compile('let n=0; function next() { return ++n }', 'counter.js')!)!
mut counter := ibex.open_bytecode_session(bytes, ibex.Config{}, ibex.Host{})!
assert counter.call('next', []).value.n == 1
assert counter.call('next', []).value.n == 2
```
