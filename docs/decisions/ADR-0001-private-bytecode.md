# Use a private verified bytecode format

Status: Implemented

The first V interpreter needs a small artifact that can be compiled once, loaded independently, inspected and tested against source execution. Reusing an upstream file extension would suggest compatibility with a different instruction set.

Use VIB version 1, with a distinct magic value and `.vib` extension. Verify both source-compiled programs and decoded files. Preserve function names and line numbers for diagnostics. Reject unknown versions, invalid jumps, inconsistent stack heights, excessive counts and trailing bytes. [[document:docs/format.md]] describes the layout.

This decision costs direct interchange with Expo's `.ibc`. Keep source alongside any distributed bytecode. Introduce a new wire version for incompatible changes and keep one deterministic byte fixture in the test suite. A structural verifier does not authenticate provenance.
