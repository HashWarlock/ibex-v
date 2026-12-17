# Preserve guest accounting when optimizing V

Accepted for 0.4.0 and extended in 0.5.0 and 0.6.0.

## Decision

The [[component:Interpreter]] keeps verified VIB as its source of truth. Specialize straight-line numeric loops, arithmetic callbacks and local slots only where the runtime can prove that ordinary execution would have the same effects. A failing guard returns control to the original bytecode. Near a limit the ordinary path can therefore report the exact failing instruction.

Keep at most one read-only numeric result in an isolated realm. Restrict reuse to parameterless leaf functions with constant root inputs, a matching function identity and no receiver. Reject nested calls, mutable binding reads, captured writes and object stores during observation. Invalidate the entry on possible object mutation, native calls and restoration. Disable reuse across host object sharing and host grants. A timed top-level session call may reuse a qualifying result after starting and checking its clock. Nested calls with a deadline remain interpreted. Each hit pays the measured instruction and logical allocation costs. A [[data:Checkpoint]] never stores optimization state.

A bounded numeric path must match an interpreted call on the bits of its result and its logical costs. Each invocation reads its arguments again and executes the arithmetic. Numeric fields remain read-only input registers only across verified state-preserving turns. Formatting can reuse one of 256 previously rendered integer strings after the calculation. Record a temporary field assignment only when the same register restores the original value before return. Limit paths to 512 bytecode steps, 16 paths per bank and 16 parameters. Name and argument hints select a candidate. Every dynamic branch and index still needs a guard. A shared realm generation catches calls through copied V session handles.

For counted loops, prove the counter is alone in its lexical scope and the numeric reduction term independent of the changing bindings. Cancel observation on a taken exit, ordinary calls, unsafe member reads or coercions. Hoist only terms from completed iterations. Keep accumulation in order and resume dispatch for partial budget exits. Replaying parsed JSON gives each container a fresh identity. A write detaches any private shared scalar field map.

## Allocation and startup in 0.6.0

The native VM reuses one set of local slots and the reduction observation state only while no other frame needs them. Recursive and reentrant calls receive independent storage. Returning or raising an error releases all references. Fixed-size numeric paths validate all register accesses at admission. The recorder discards oversized paths. Branches, argument counts, array indices and division by zero are still checked during execution.

Create Array, Function, ArrayBuffer and asynchronous generator prototypes when first observed. Materialize both ends of the generator alias together. Host overrides take precedence. Checkpointing materializes the remaining deferred objects so that restoring them preserves identity.

The optimized Linux CLI uses Boehm's `GC_set_dont_precollect` to avoid scanning the empty heap at process startup. The V embedding library retains its host's default collector. A build with collection support for threads disabled failed a session stress test at the first collection. The release retains thread support and runs the [state and collection test](../../tools/test-cli-gc.py) before installing the optimized CLI. The test exercises 2,000 calls across a reset, records actual collections and checks the sequence of results.

## Consequences

Repeated reads of stable data may cost far less than fresh interpretation. Report both with the same workload and checksums. Use `disable_memo` in the V embedding API for the second measurement. Changes to VIB instructions may change fuel between releases. Optimized and ordinary dispatch of the same bytes must agree.
