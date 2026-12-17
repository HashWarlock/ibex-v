# Ibex V · Solution architecture

## Who uses this

A V application needs to change rules without rebuilding its native host. For example, a checkout service owns stock and pricing. A script decides how many items to reserve and calls one host function to calculate a fee. The host can roll a quote back before committing an order. The working example is in `examples/embed/`.

[[product:ibex-v]] takes inspiration from [Expo Ibex](https://github.com/expo/ibex) and implements a focused JIT-less runtime in V. The native path contains a command, an embeddable V module and a versioned bytecode format. The Expo path uses upstream processes. The linked path embeds the same upstream interpreter in a V process and keeps it alive between calls. See [[adr:0003-expo-compatibility]].

A developer can use [[mcp:exposes:Ibex]] to compare a function in V and Expo before choosing an embedding strategy. A V host can run Expo source and reuse compiled artifacts through [[api:exposes:Expo client]]. Only the in-process V engine shares live V references.

## Boundaries

In native mode the [[api:exposes:CLI]] reads a trusted source graph or VIB file and can write bytecode on an explicit compile command. It exposes no file, network, process or environment operations to scripts. Captured console output can be disabled. A V process uses [[api:exposes:Embedding]] to register only the data and callbacks it wants the script to see. Script-visible objects can be mutated, including data supplied by the host.

The compiler turns accepted syntax into a [[data:Program]]. Type annotations are erased. The verifier checks program shape and control flow before execution. Each invocation returns a [[data:Report]] for diagnostics and automation. The host can also inspect a typed [[data:Value]] directly.

## State and caching

One native V [[data:Session]] holds a program and mutable state across calls. Use one per independent workflow. Reset reinitializes the program, and closing drops its state. The CLI can opt into a private VIB disk cache. The MCP server keeps a bounded bytecode cache in memory for all three engine selections. The linked VM also offers persistent sessions. Ordinary runs always start fresh. See [[ddr:0004-bytecode-cache]].

## Operational assumptions

Run trusted scripts in-process. For untrusted input, use an isolated worker with OS-level CPU, memory and I/O restrictions. A V callback executes with the host's privileges. A callback may block or perform irreversible work. The VM's accounting and capability restrictions cover only part of this boundary.

Keep the original source as the portable artifact. A VIB version mismatch requires recompilation. A caller can discard a session and recreate it from source or a verified program. Checkpoints belong to one live session. See [[adr:0001-private-bytecode]] and [[ddr:0002-shared-state]].

## Device translation

The [[component:Network agent]] uses this VM to resolve a read from one firmware dialect into an authorized read on a registered target. The [[api:exposes:Network proxy]] accepts JSON lines. [[mcp:exposes:Ibex Network]] offers planning and catalog inspection. Both entry points use a single snapshot and the same embedded policy. Only the proxy with an explicit adapter can request a reply. See [[adr:0006-translate-registered-device-reads-through-ibex-v]].

## Operator control

[Hashstack inventory and control](network-control.md) supplies topology, vendor parsers and review history to the network agent. The local operator can preview and apply a typed [[data:Network change]] with an explicit approval and a separate connector. MCP can preview when memory is present. See [[adr:0007-separate-device-inference-from-approved-writes]].
