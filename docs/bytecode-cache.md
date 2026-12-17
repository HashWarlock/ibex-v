# Reusing compiled V bytecode

Starting with Ibex V 0.3.0, pass `--cache-dir DIR` to reuse compiled source across V engine launches. Without the flag, the CLI compiles source on every launch. Use a dedicated directory on a trusted local filesystem.

```sh
cache="$HOME/.cache/ibex-v"
bin/ibex-v run --engine v --cache-dir "$cache" examples/routes.ts
bin/ibex-v run --engine v --cache-dir "$cache" examples/routes.ts
bin/ibex-v session --json --cache-dir "$cache" -e 'function next() { return 42; }'
```

The second run can reuse the compiled program. It still reads the source and creates fresh VM state. Each session loads its program once, then keeps state in memory for that session. The cache holds no execution results, checkpoints or host objects. Fuel, heap limits, clock, seed and console policy apply on every launch.

Use the flag with local V source, including `-e` and, for `run`, stdin. Sessions reserve stdin for commands. The flag is rejected for the Expo engine, bytecode input, `check`, `compile` and `disassemble`. For a local file with imports, the CLI resolves trusted relative JavaScript and TypeScript modules inside the entry directory before checking the cache. Inline and stdin inputs have no filesystem resolver. The cache never downloads dependencies. Keep untrusted downloads, repositories and shared caches out of this workflow.

## Identity and invalidation

For a single source file the cache key is SHA-256 over the UTF-8 header `ibex-v:<CLI version>\nVIB:<format version>\n<filename byte length>:`, the filename and the exact source bytes. Filenames use the input spelling, `<eval>` or `<stdin>`. A different path, source edit or version change leads to a miss. Touching an unchanged file keeps the same key. When changing compiler semantics in a development build, bump the release version or clear the cache.

For a [linked local project](../cmd/ibex-v/modules.v), the CLI substitutes a module graph fingerprint for the source bytes. It starts with byte `0xff` and `modules-v1:`, followed by dependency-first records separated by `|`. Each record contains the SHA-256 hex digests of the canonical path and file contents, then a bracketed list of resolved dependency indices in import order. Editing an imported file or changing a resolved edge invalidates the entry even if the entry source stays the same.

New entries use [VIB v2](format.md). The current decoder can open standalone v1 files. A cache made with VIB v1 misses because the format version is part of the key. The CLI recompiles the source on that first run.

Each entry contains the 32-byte key, a 32-byte SHA-256 digest of the payload and the [VIB payload](format.md). On a hit, the CLI checks the key and digest, decodes and verifies the bytecode, and compares the embedded filename. A missing, truncated, corrupted or incompatible entry causes recompilation. Disk writes happen after successful compilation and verification.

## Limits and trust

The first key byte modulo 64 selects a slot from `ibex-v-00.cache` through `ibex-v-63.cache`. A collision replaces the previous slot on a successful write. The full key must match for reuse. Each slot holds at most 2 MiB including both digests, bounding the 64 published files to 128 MiB. Larger programs run without being stored.

On Unix, new directories use mode `0700` and cache files use `0600`. The cache directory must be owned by the caller, with no group or other write permission. The CLI rejects a symlink as the directory or a slot. Use a trusted parent path as well. Files are written in private temporary directories beside their destination and published by rename. Concurrent processes may replace a slot, and interrupted writes may leave temporary directories. Filesystem errors that prevent publication are reported as CLI errors.

**Treat the cache as executable content.** Anyone able to write a cache entry could replace both code and digests. Bytecode can include confidential literals and source paths. Keep the directory private, outside source control and shared artifacts. To clear it, stop active writers and remove the dedicated directory. The next run recreates it.
