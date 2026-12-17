# Ibex V command line

Run `mise run build` in the project directory to produce `bin/ibex-v`. By default the CLI runs a program with the built-in V engine. `--engine v` selects it explicitly. In V mode, `--print-result` displays the final expression, or the return value of the named function when you use `--call`.

```sh
bin/ibex-v --print-result -e 'const n: number = 6; n * 7'
printf '%s\n' 'function answer() { return 42 }' | bin/ibex-v --call answer --print-result -
bin/ibex-v --json --now-ms 1000 --seed 7 -e 'console.log(Date.now()); Math.random()'
bin/ibex-v --describe --no-console
```

## File imports in V

The trusted CLI file resolver accepts static relative imports, named, default and namespace bindings, plus barrel re-exports. It tries `.ts` and then `.js` for extensionless paths. Canonical paths stay inside the entry directory. The graph must be acyclic and fit within 64 files, depth 16, 1,024 requests, 500,000 tokens and 16 MiB total. Package resolution, dynamic imports and top-level await are unsupported. Use declarations in the entry file with `--call`. Traces use the entry filename. Inline source, stdin, the embedding function `ibex.compile` and MCP source tools never enable file resolution.

## Linked Expo VM

With the bundled release or `mise run release-linked`, `--engine linked` executes Expo IBC v2 inside the V process. For source it uses the sibling compiler. The [binding guide](../linked/README.md) describes the native execution boundary and build steps. This engine accepts `.ibc` for both `run` and `session`.

```sh
bin/ibex-v --engine linked --call answer --print-result -e 'function answer(){ return 42 }'
```

## Expo Ibex

`--engine expo` uses the upstream `ibex3c` compiler and `ibex3` runtime installed beside `ibex-v`. See the [build instructions](build-expo.md) if those executables are missing. The CLI launches each tool directly, disables upstream feedback collection and keeps the selected engine for the whole command. A missing executable produces a diagnostic and status 2.

```sh
bin/ibex-v --engine expo --check -e 'const count: number = 42'
printf '%s\n' 'function answer(): number { return 42 }' | bin/ibex-v --engine expo --call answer --json -
bin/ibex-v --engine expo compile -e 'function answer(): number { return 42 }' -o answer.ibc
bin/ibex-v --engine expo answer.ibc --call answer --print-result
```

The last command prints `42`. Expo normally returns `undefined` for a bare top-level expression. Use `console.log` for visible output or `--call` to obtain a function result.

**Only compile trusted files with Expo.** Its file compiler can read local dependencies through relative imports. For single-source compilation, `-e` and `-` feed TypeScript through the compiler’s stdin interface, which rejects static imports. Temporary source and bytecode files live in a private directory and are removed after the command. Use OS-level isolation for untrusted programs.

## Inputs and commands

Supply exactly one input. All three engines accept a UTF-8 `.ts` or `.js` file, `-` for UTF-8 source on stdin, or `-e CODE` for inline source. The entry source limit is 16 MiB. V accepts `.vib` bytecode up to 16 MiB. Expo accepts `.ibc` bytecode up to 64 MiB, plus `.tsx`, `.jsx`, `.mts`, `.cts`, `.mjs` and `.cjs` source files. JSX programs must supply their runtime. For native `.ibx.ts` compilation, use `ibex3c` directly.

```sh
bin/ibex-v compile -e 'const n: number = 21; n * 2' -o answer.vib
bin/ibex-v check answer.vib
bin/ibex-v disassemble answer.vib
bin/ibex-v run answer.vib --print-result --print-fuel
```

| Command | Behavior |
| --- | --- |
| `run INPUT` | Compiles source when necessary, verifies the program and executes it. `run` is optional. |
| `session --json INPUT` | Keeps one V or linked VM alive between calls. Stdin carries commands. |
| `compile SOURCE -o FILE` | Compiles and verifies source, writes bytecode and prints the output path. Use `.vib` for V and `.ibc` for Expo. An existing output file is replaced. |
| `check INPUT` or `--check INPUT` | Verifies source or V bytecode and prints `ok`. This skips execution and TypeScript type checking. Expo requires source for this command. |
| `disassemble INPUT` | Prints the engine’s instruction listing. Expo requires source. Use `run` for existing IBC, or `session` with linked. |
| `--describe` | Shows the selected engine’s capabilities. May be used alone or with a program. |
| `--help`, `--version` | Shows usage or the release version. Running without arguments also prints help. |

Use [`--cache-dir DIR`](bytecode-cache.md) with V source for `run` or `session` to reuse compiled bytecode across launches. This option applies only to source. It cannot be combined with a `.vib` file or the Expo engine.

## Persistent sessions

For V use `session --json` with a `.js`, `.ts` or `.vib` file, or `-e CODE`. The process initializes the program once and immediately writes an opening report. It then reads newline-delimited JSON commands on stdin, writing and flushing one report per command.

```sh
bin/ibex-v session --json -e 'let n = 0; function next() { n++; return n; }' <<'EOF'
{"op":"call","call":"next"}
{"op":"call","call":"next"}
{"op":"reset"}
{"op":"call","call":"next"}
{"op":"close"}
EOF
```

The three calls return `"1"`, `"2"` and `"1"`. The reset runs initialization again using the loaded program and the original settings, without reading the file again. Close returns `"closed"` and exits successfully. EOF also exits successfully.

- `call` accepts a zero-argument global function name matching `[A-Za-z_$][A-Za-z0-9_$]{0,127}`. Commands cannot supply code, paths, arguments or new limits.
- Each line allows up to 4096 UTF-8 bytes before the newline. Malformed or oversized commands produce an `exitCode` of 2. The process continues with the next line.
- Fuel and the deadline restart per call. The allocation budget and guest state persist until reset. A failed call can leave mutations in place. Thrown errors and exhausted fuel produce a failure report and leave the session available.
- Set limits, seed, clock and `--no-console` at launch. Sessions reject `-` as program input, `--engine expo`, `--call`, `--describe`, `--print-fuel` and `--print-result`.

## Execution controls

Value flags accept `--flag VALUE` and `--flag=VALUE`. Use decimal integers for numeric values. The wrapper sets the following defaults for both engines. Limits apply during execution and exclude compilation. Use each flag once.

| Flag | Default | Effect |
| --- | --- | --- |
| `--fuel N` | `1000000` | Unsigned 64-bit execution budget. V counts instructions. Expo uses its own fuel accounting, so totals differ. |
| `--timeout-ms N` | `0` | Elapsed execution time limit in milliseconds. Zero disables it. Timing varies across runs. |
| `--max-heap-mb N` | `32` | Guest allocation budget for V (1–2047 MiB) or VM heap cap for Expo (4–2045 MiB). The host process may use additional memory. |
| `--now-ms N` | `0` | Fixed signed 64-bit timestamp for `Date.now()`. |
| `--seed N` | `1` | Unsigned 64-bit random seed for `Math.random()`. |
| `--call NAME` | Off | Calls the named global function without arguments after top-level code runs. |
| `--no-console` | Off | Denies guest console operations in V. Expo rejects this option. |

## Output and status

Console messages go to stdout. `--print-result` adds the result to stdout. Diagnostics, stack frames and the optional `--print-fuel` line (`fuel_spent=N`) go to stderr.

`--json` writes one JSON object to stdout per operation on success or failure. It captures console output and includes the result and fuel count automatically. For single commands and failed session startup, the process status matches `exitCode`. During a session each `exitCode` describes that request.

When Expo runs bytecode or describes a realm, the CLI passes through the upstream runtime report. It includes `bootMs`, `heap` and `logsTruncated`. Runtime faults can include `error.frames` and `error.reason`. For instance, fuel exhaustion is a `stop` with reason `out_of_fuel`. Use the numeric status for comparisons across engines.

V execution and wrapper operations such as compilation, checking, disassembly and argument validation use the following report format.

```json
{"ok":false,"exitCode":3,"logs":[],"trace":["<main> (<eval>:1)"],"fuelSpent":0,"result":null,"error":{"kind":"fuel","message":"Fuel exhausted"}}
```

- `ok` indicates success. `result` contains the displayed string, including the string `undefined` when appropriate, or `null` for failure and standalone `--describe`.
- `logs` contains objects with `level` and `message`. Levels preserve the console method (`log`, `info`, `warn` or `error`).
- `trace` lists stack frames as strings, innermost first. `fuelSpent` counts instructions executed.
- `error` is `null` on success. On failure it contains a `kind` and a readable `message`.
- `--describe` adds `realm` with boolean `console`, `filesystem` and `network` fields.

| Exit code | V error kind | Meaning |
| --- | --- | --- |
| 0 | — | Success |
| 1 | `thrown` | Uncaught exception or runtime error |
| 2 | `cli` | Invalid arguments, I/O, compilation or verification failure |
| 3 | `fuel` | Instruction budget exhausted |
| 4 | `timeout` | Execution deadline exceeded |
| 5 | `heap` | Guest allocation budget exceeded |
| 6 | `cap_denied` | Capability denied |
