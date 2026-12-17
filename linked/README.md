# Embed Expo Ibex in a V process

`import linked` runs Expo's Rust and C interpreter in the V host process. It accepts IBC v2 bytecode. The CLI's `--engine linked` uses this binding for execution and launches the sibling `ibex3c` only for source input. `--engine v` continues to select the native V compiler and interpreter. `--engine expo` runs upstream `ibex3` as a child process.

An in-process interpreter shares the application's address space. A native fault or process-wide memory failure can terminate the host. Use a separate, appropriately sandboxed worker where isolation is required. The guest heap limit covers the Expo VM's accounting. Host allocations, code, logs and process memory need their own limits.

## Build on Linux

Use a clean [expo/ibex checkout at d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b), Git, rustup with Rust 1.99.1, GCC, GNU binutils and V 0.5.3. The [build script](build.sh) uses Cargo's frozen mode and a temporary target directory. It needs a populated local Cargo registry cache, for example from the [Expo build](../docs/build-expo.md). To reuse intermediates between builds, set `IBEX_LINKED_TARGET` to a private absolute directory outside the checkout.

### Shared library for the Linux CLI

The bundled three-engine CLI loads `libibex_linked.so` on the first call to `linked.open`. Native V runs, the Expo subprocess engine and compiler-only commands skip loading the Rust interpreter. Run these commands from the Ibex V root. Skip the first line when the matching shared object is already in `bin/`.

```sh
sh linked/build.sh --shared /path/to/ibex
mise run test-linked-shared
mise run release-linked
bin/ibex-v --engine linked --json --describe
```

Keep the shared object next to the real executable. The [loader](ibex_linked_dlopen.h) locates it through Linux `/proc/self/exe` and uses an absolute path with `dlopen(RTLD_NOW | RTLD_LOCAL)`. Invoking the CLI through a symlink still uses the original installation directory. The loader rejects a directory containing `$` to avoid dynamic linker token expansion. Keep the installation, any library symlink targets and system library dependencies trusted. A shared library executes native code before ABI validation.

The loader requires ABI 1 and all three session entry points. It caches the outcome once per process and keeps a successful load alive for Rust thread-local state. A missing or incompatible shared object produces CLI status 2 on linked execution or a linked realm probe. Restart the host after replacing it. The [shared tests](test-shared.sh) exercise the normal binding and CLI, check deferred loading, and reject missing or incompatible runtimes even when a valid library exists in the working directory.

### Static archive for V hosts and standalone deployment

V embedders importing `linked` directly use the archive by default. Use GCC to link Rust's unwind runtime. To build a CLI that embeds the runtime, use the static release task. Skip the first line if the matching archive is already in `bin/`.

```sh
sh linked/build.sh /path/to/ibex
mise run test-linked
mise run release-linked-static
bin/ibex-v --engine linked --json --describe
```

Both sets of tests use the matching `bin/ibex3c`. An existing `.ibc` file executes without either sibling executable. The build script writes to `bin/` unless you set `IBEX_LINKED_OUTPUT`. Custom V hosts can opt into the shared object with `-d ibex_linked_shared`. The additional `-d ibex_linked` switch enables the CLI engine selector.

## Use it

```sh
bin/ibex-v --engine linked compile bench/workloads/policy.js -o /tmp/policy.ibc
bin/ibex-v --engine linked --call quote --print-result /tmp/policy.ibc
printf '%s\n' '{"op":"call","call":"quote"}' '{"op":"reset"}' '{"op":"close"}' |
    bin/ibex-v --engine linked session --json /tmp/policy.ibc
```

The checkout policy returns 5,080 cents. The JSONL session emits one initial report followed by one reply per command. Reset creates a new VM from the original bytes. CLI console output is captured per operation, with the upstream limits of 512 messages and 256 KiB of message text. Check `logsTruncated` in JSON.

```v
import linked
import os

fn main() {
    mut session := linked.open(os.read_bytes('/tmp/policy.ibc')!, linked.Config{})!
    defer { session.close() }
    initial := session.run()!
    if !initial.ok {
        eprintln(initial.diagnostic())
        return
    }
    println(session.call_number('quote')!)
}
```

- `open` copies up to 64 MiB of IBC. `run` loads the module once and optionally calls `Config.call` within the same operation. `call(name)` invokes a zero-argument global. Both return an [expo.Report](../expo/client.v). Check `report.ok` for guest errors. V errors indicate host or lifecycle failures.
- `run_json` and `call_json` return owned UTF-8 strings. `last_exit_code()` gives the latest report status on that V handle. `describe(true)` reads the current realm as JSON and `describe(false)` as text. Set `Config.describe` to include the realm in the initial JSON.
- `call_number` returns an `f64`, discards console output and skips successful report formatting. Guest errors and nonnumeric results are V errors. All call paths retain global mutations, check resource stops and drain unhandled rejections.
- Defaults are 1,000,000 fuel per operation, no deadline, a 32 MiB heap (range 4–2045 MiB), epoch time zero and seed 1. `max_u64` permits unlimited fuel. Each call renews the fuel and optional `timeout_ms` budget. The heap and seeded random stream persist. A failed initialization, fuel exhaustion, timeout or heap stop requires a fresh VM. Ordinary thrown exceptions from subsequent calls allow further calls.
- Keep the session on its opening OS thread and close it explicitly. V copies reference the same VM. Closing any copy invalidates the others. The CLI's reset command recovers with a fresh session.

## C ABI and provenance

[ibex_linked.h](ibex_linked.h) defines the three C session entry points. Shared builds also export `uint32_t ibex_linked_abi(void)` for the loader. Handles are opaque integers backed by a thread-local Rust registry. Zero means open failed. Input slices are borrowed during the call. JSON bytes belong to Rust until the next operation on that session or close. Never free or mutate them. V copies the bytes before returning.

| Status | Meaning |
| --- | --- |
| 0 | Success |
| 1, 2 | Guest throw or rejection, invalid bytecode |
| 3, 4, 5, 6 | Fuel, deadline or interrupt, memory, capability denial |
| −1, −2, −3 | Invalid handle or thread, duplicate initialization, missing initialization |
| −4, −5, −6, −7 | Invalid arguments, stopped session, nonnumeric result, binding failure |

The bridge checks the VM's resource flags because a budget stop in a named call can surface through the upstream API as a throw of `undefined`. A stopped session rejects subsequent calls. A Rust panic caught at the ABI boundary invalidates the affected session.

Both library formats link `ibex-vm`, `ibex-bc`, `ibex-heap` and `ibex-value` 0.1.0. The bridge builds the pinned CLI's `json_out.rs` directly and follows its seeded RNG convention. VM defaults include `laser-vm-simd`, and `shared-memory` matches the compiled features of the bundled default `ibex3`. The host installs no shared-memory globals. Optimization level 1, 16 codegen units and disabled LTO match the bundled VM build. The binding enables Rust unwinding to catch Rust panics before returning to C.

Redistribute [LICENSE-Expo](../LICENSE-Expo), [EXPO-NOTICES.txt](../EXPO-NOTICES.txt) and the [Rust library notices](RUST-COPYRIGHT-library.html.gz) with the archive, shared object and linked binaries. The registry dependencies covered there are `libc` 0.2.191 and the build tools `cc` 1.12.0, `find-msvc-tools` 0.1.16 and `shlex` 2.0.1. The compressed Rust file contains the original `share/doc/rust/COPYRIGHT-library.html` from Rust 1.99.1. Preserve the applicable V and system runtime notices when distributing a host.
