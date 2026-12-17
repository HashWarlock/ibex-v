# Ibex V 0.6.0 compatibility

Measured on Linux x86-64 with Node 24.22.3, V 0.5.3 and [Expo Ibex d6968a4](https://github.com/expo/ibex/tree/d6968a41acdacf3c0c6f3066ce72da7a62c7573b). The Expo path uses the original upstream Rust compiler and runtime. The native V interpreter has a smaller language and separate bytecode. No engine switches automatically.

| Pinned Expo test suite | Native V | Linked VM | Expo wrapper | Direct Expo | MCP per engine |
| --- | ---: | ---: | ---: | ---: | ---: |
| JS and TS conformance | 73/73 | 73/73 | 73/73 | 73/73 | 73/73 |
| Test262-core | 107/107 | 107/107 | 107/107 | 107/107 | 107/107 |
| Library scenarios | 5/5 | 5/5 | 5/5 | 5/5 | 4/4 |
| **Total** | **185/185** | **185/185** | **185/185** | **185/185** | **184/184** |

Native V retained the 185/185 result from 0.5.0. Its compiler and interpreter ran the suite independently, including the five-file TypeScript graph. A second, standalone V build also passed 185/185 without the linked library or either upstream executable beside the CLI. The linked option uses upstream code inside the V process. The Expo wrapper runs upstream tools as children.

The original CLI suites compare stdout with Node or fixed expected results. Expo's Test262-core is a curated collection, separate from the complete TC39 Test262 suite. The library patterns include validation, reactivity, asynchronous effects, parsing and a multi-file TypeScript project. The MCP test sends the 184 single-source fixtures over stdio and compares captured messages with the same expectations. The multi-file case requires the trusted CLI file resolver.

These scores apply to the pinned test programs. They do not guarantee support for every npm library, upstream host API or future bytecode revision. The optional V Expo client launches processes. V objects and callbacks stay in the native V session. The Rust embedding, Swift and Kotlin bindings are outside the V API.

The bundle includes the [differential results](results/differential.json), [MCP totals](results/mcp.txt), [AOT run](results/aot.txt) and per-suite logs. All three fixture files were byte-identical to the pinned checkout. The [validation summary](results/verification.txt) records unit tests and dispatch checks. See the detailed native [conformance](results/v-conformance.txt), [Test262-core](results/v-test262-core.txt) and [library](results/v-real-libs.txt) logs for the native scores. Temporary directory prefixes are omitted.

## Reproduce the results

Run from the product directory after building or extracting the binaries. Node 24 runs the trusted upstream fixtures locally.

```sh
for mode in v linked expo direct; do
  for suite in test262-core conformance real-libs; do
    sh tools/conformance.sh "$mode" "$suite" || exit 1
  done
done
for mode in v linked expo; do node tools/mcp-conformance.mjs "$mode" || exit 1; done
node tools/compatibility.mjs
node tools/compare.mjs
node mcp/test.mjs
node mcp/sessions-test.mjs
```

The V suites return a failing exit status when a case differs. The upstream sources and test files under `tools/upstream/` retain [Expo's license](../LICENSE-Expo). The test drivers under `tools/drivers/` use the appropriate file format for each engine.

## Additional checks

- The focused differential suite matched **25 of 26** shared cases and all 26 Expo wrapper cases. With a 500-unit fuel budget, an infinite loop in a function invoked via `--call` exits with status 3 in V and status 1 in Expo. A loop at module scope gives status 3 in both. Use `node tools/compatibility.mjs --strict` to fail on this known difference or `--json` for a detailed report.
- The separate Node operator check matched all 9,200 expressions. Platform math functions can still differ by a rounding step. The operator check samples specific input pairs. It does not exhaust coercion behavior.
- The direct compiler and default runtime use the pinned upstream release profile. In the previous build checks both upstream SDK end-to-end suites passed. The TypeScript SDK also checked 184 fixtures for unexpected diagnostics. See [build and SDK commands](build-expo.md).
- The official MCP SDK 1.32.2 connected over stdio, listed all 12 tools, replayed bytecode, compared both engines and verified state retention, reset, cache reuse and clearing. [Repeat the SDK check](mcp.md#independent-sdk-check).
- In the original build checks the direct upstream AOT compiler passed 73/73 conformance cases with Clang 19.1.7. The following optional check needs Clang, C headers and a linker.

```sh
IBEX3C_BIN="$PWD/bin/ibex3c" IBEX3_AOT=1 node tools/upstream/tests/conformance.mjs
```

## Interpreter regression checks

The V suite also compares changing numeric inputs, signed zeros, non-finite values, restored writes, scope rebinding in hand-authored bytecode and exact allocation exits in JSON reductions. The V suite exercises scoped bindings, escaped closures, checkpoint restoration, stack growth and mutations after session initialization. It compares individual instruction checks with optimized dispatch at each fuel boundary for five programs. The MCP integration suite covers independent handles, cache misses and hits, LRU eviction, reset, error recovery and disconnect cleanup.

The [release collector test](results/collector.txt) verified 2,000 stateful calls across a reset. V regression tests cover nested and failed calls while reusing frame storage, register bounds, deferred prototype identity and precision when preparing numeric constants.

The [dispatch comparison](../tools/compare-release.py) matched all 294 process statuses and JSON reports between deadline-enabled instruction dispatch and optimized execution of the same 0.6.0 V programs. Run `python3 tools/compare-release.py --dispatch`. Fuel can differ between compiler releases. Dedicated tests also compare residual allocation budgets and errors at individual numeric-loop boundaries.

## Native V scope

The independent implementation includes closures, classes, field initializers, private members, generators, promises, async iteration, proxies, typed arrays, DataView, collections, symbols, bounded regular expressions, JSON and selected TypeScript syntax. The [trusted CLI file resolver](cli.md#file-imports-in-v) supports bounded acyclic relative imports. Emitted VIB v2 and Expo IBC v2 are separate formats.

A sparse-array callback may skip an inherited value at a missing index. Direct numeric and string index reads honor the prototype. Other known limits include incomplete `var` hoisting, private accessors, labeled control flow, `yield*`, eager destructuring for some iterables, and differences in surrogate handling, reflection and subclassing. TypeScript syntax is erased without type checking. Date handling uses UTC. BigInts have a 4,096-bit limit. The regex engine supports selected Unicode properties and bounded matching. Structured cloning has a depth cap of 64 and excludes transfer lists. Weak collections can retain a value for the lifetime of a live key. Fuel and heap accounting differ across V and Expo.

See [the native embedding guide](embedding.md), [the linked IBC API](../linked/README.md) and [performance results](benchmarks.md).
