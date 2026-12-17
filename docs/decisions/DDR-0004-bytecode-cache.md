# Separate compiled artifacts from session state

Updated in 0.3.0. Version 0.2.0 retained only explicitly compiled artifacts in insertion order.

[[mcp:exposes:Ibex]] now caches successful compilations for checks, runs, comparisons and explicit compile requests. Use the engine, parser mode and SHA-256 of the source to find an [[data:Artifact]]. Identify its bytes with a second SHA-256 digest for replay. Keep at most eight entries of 512 KiB each and evict the least recently used. Disassembly bypasses the cache. Clearing entries or evicting one leaves live VMs running. Disconnecting releases all workers and entries.

The V CLI can reuse bytecode from a trusted, private directory. Bound the published entries to 64 slots of 2 MiB each. Key them by compiler release, format version, filename and exact source. Validate the key, digest, embedded filename and VIB before execution. See [[document:docs/bytecode-cache.md]] for details.

For V and linked bytecode, one connection can retain one replay process keyed by artifact, engine and execution controls. Each replay starts a fresh VM. Changing that key, clearing or evicting the entry, or disconnecting closes the worker. It expires after five idle minutes and rotates at the next request after 128 calls or one second of active work. A replay worker shares the five-second cumulative CPU limit for one-shot processes. The server and CLI in this release use a private protocol and should be upgraded together.

Ordinary executions start with fresh state. A native V [[data:Session]] explicitly retains globals and the allocation budget until reset or close. A digest identifies bytes and cannot establish authorship. Keep source, guest output, session handles and bytecode out of Hashstack's persistent memory graph.
