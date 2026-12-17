# Calling Expo Ibex from V

The optional `expo` module runs JavaScript or TypeScript through `ibex-v --engine expo --json`. Each execution starts a fresh process and VM. The built-in [V interpreter](embedding.md) remains independent and supports in-process host callbacks and shared values.

## Run the example

Build `bin/ibex-v` with `mise run build`. Place the [matching Expo tools](build-expo.md) `ibex3c` and `ibex3` beside it. From the project root run

```sh
mise exec -- v run examples/compat
```

[The example](../examples/compat/main.v) compiles a typed `price` function to a byte array, executes it and prints `42`. The following shorter example runs source directly.

```v
module main

import expo

fn main() {
    vm := expo.client('bin/ibex-v')!
    report := vm.run('function clock(): number { return Date.now(); }', expo.Config{
        call: 'clock'
        now_ms: 42
    })!
    if !report.ok {
        eprintln(report.diagnostic())
        exit(report.exit_code)
    }
    println(report.result or { 'undefined' })
}
```

## API

- `expo.client(executable) !expo.Client` binds to a trusted `ibex-v` path. A relative path resolves from the current directory when the client is created.
- `vm.run(source, config) !expo.Report` runs one UTF-8 JS/TS source string, up to 16 MiB.
- `vm.compile(source) ![]u8` returns Expo `.ibc` bytes. Compiler diagnostics become V errors.
- `vm.execute(bytes, config) !expo.Report` runs `.ibc` bytes, up to 64 MiB. Reuse the bytes across calls to skip recompilation.

`expo.Config` is immutable. It accepts `call`, `fuel`, `timeout_ms`, `max_heap_mb`, `now_ms` and `seed` with the [CLI defaults and limits](cli.md#execution-controls). Use `call` for a no-argument global function. Expo usually returns `undefined` for a bare expression.

`run` and `execute` return reports for guest failures and CLI diagnostics. Check `ok` and `exit_code`, then read `result` as an optional display string or `error` as an optional `expo.Failure`. `report.diagnostic()` returns a human-readable message. Errors can include a `kind`, `reason`, `stack` and source `frames`. The report also includes `logs` with levels and messages, `logs_truncated`, `fuel_spent`, `boot_ms`, optional `heap` statistics and unhandled rejection details. File access, invalid response data and other client failures propagate as V errors through `!`.

The client passes literal arguments directly to the executable. It stages source and bytecode in a private temporary directory and removes it after each request. Source goes through the compiler's stdin interface, so static file imports are unavailable. VM budgets exclude compilation and process startup. Isolate untrusted programs at the OS level.
