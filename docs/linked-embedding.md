# Linked Expo embedding

Use [[api:exposes:Linked embedding]] to run verified Expo IBC v2 in the V host. [[component:Linked VM]] loads the pinned upstream interpreter. The [build guide and ABI specification](../linked/README.md) covers the C boundary and status codes.

## Session lifecycle

1. Call `linked.open(bytes, linked.Config{})!` with up to 64 MiB of IBC. Keep this session on the current OS thread.
2. Use `session.run()!` once. Inspect `report.ok` and `report.diagnostic()` before making calls.
3. Use `session.call(name)!` for a full report. For a numeric result with discarded console output, use `session.call_number(name)!`. Each invocation calls a zero-argument global. The JSON variants return owned strings.
4. Close with `defer { session.close() }`. Closing one handle invalidates its copies. A resource stop requires opening a new session.

Use a separate worker for untrusted code. Each VM holds mutable globals, random state and its own heap. A failed call can leave changes behind. The linked engine provides no V checkpoints. Use [[api:exposes:Embedding]] when shared V references and rollback are required.
