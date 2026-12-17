# Keep the native V engine distinct from the pinned Expo implementation

Implemented in 0.2.0.

We need to run programs and exchange bytecode with Expo Ibex while keeping a standalone V interpreter. The instruction sets, memory models and host APIs differ. Replacing one format's extension would make broken programs look portable.

Use explicit selection through [[api:exposes:CLI]]. The V CLI defaults to V and preserves VIB v1. The Expo client runs a pinned upstream compiler and runtime as sibling processes. Keep the upstream default runtime separate from the optional all-features build. The [[mcp:exposes:Ibex]] tools default to Expo, identify each engine and provide a comparison tool. Compilation failures stay with the selected engine.

The trade-offs are extra binaries, process startup time and separate hosting contracts. The upstream process has no direct access to in-memory V session cells. Recheck the fixed suites, interoperability, notices and hashes whenever the pin changes. [[document:docs/compatibility.md]] records the release measurements.
