# VIB v2 bytecode

The native V compiler writes **VIB v2**. The [decoder](../ibex/codec.v) reads v1 and v2. Re-encoding a decoded v1 program writes a v2 header. The decoder rejects other versions and v1 files containing v2 opcodes or operator extensions.

VIB is private to Ibex V. To move between native `.vib` and Expo `.ibc` bytecode, recompile the source with the destination compiler.

## Layout

Every integer except the opcode is an unsigned 32-bit little-endian value. A string starts with its byte length followed by exactly that many UTF-8 bytes. An embedded zero byte is data. A list starts with its element count followed by consecutive elements. There is no padding or trailing data.

| Record | Fields in wire order |
| --- | --- |
| Program | Magic bytes `56 49 42 00`, version `2` (or `1` on input), source filename string, list of functions |
| Function | Name string, list of parameter name strings, list of instructions |
| Instruction | One opcode byte, source line, integer operand `a`, string operand `s` |

Source lines start at 1 and end at 2,147,483,647. Each unused integer operand must be zero and each unused string operand must be empty. Function zero is the entry point and has no parameters. The other functions may have parameters with distinct, nonempty names. Every function ends with `ret`.

## Instructions

The opcode column uses decimal byte values in the order declared by [Op](../ibex/code.v). The stack column gives the count consumed and then produced. For example, `store` requires a value and leaves it on the stack.

| Opcode | Instruction | Operand | Stack |
| --- | --- | --- | --- |
| 0 | number | `s` unsigned decimal literal with optional fraction and exponent | 0 → 1 |
| 1 | text | `s` string literal | 0 → 1 |
| 2–5 | yes, no, nil_value, undefined | | 0 → 1 |
| 6 | lookup | `s` name | 0 → 1 |
| 7 | store | `s` name | 1 → 1 |
| 8–9 | bind, constant | `s` name | 1 → 0 |
| 10–11 | enter, leave | | 0 → 0 |
| 12 | dup | | 1 → 2 |
| 13 | dup2 | | 2 → 4 |
| 14 | drop | | 1 → 0 |
| 15 | swap | | 2 → 2 |
| 16 | get | | 2 → 1 |
| 17 | set | | 3 → 1 |
| 18 | array_new | `a` item count | a → 1 |
| 19 | object_new | `a` key/value pair count | 2a → 1 |
| 20 | closure | `a` function index greater than zero | 0 → 1 |
| 21 | call | `a` argument count after the callee | a+1 → 1 |
| 22 | unary | `s` operator | 1 → 1 |
| 23 | binary | `s` operator | 2 → 1 |
| 24 | jump | `a` target | 0 → 0 |
| 25–26 | jump_false, jump_true | `a` target | 1 → 0 |
| 27 | result | | 1 → 0 |
| 28–29 | ret, raise | | 1 → 0 |
| 30 | get_method | | 2 → 2 |
| 31 | call_method | `a` argument count after receiver and callee | a+2 → 1 |
| 32 | try_begin | `a` exception handler target | 0 → 0 |
| 33 | try_end | | 0 → 0 |
| 34 | try_finally | `a` cleanup handler target | 0 → 0 |
| 35 | yield_value | | 1 → 1 on resumption |

Opcodes 0–29 are shared by both versions. Opcodes 30–35 require v2. The stack column shows normal control flow. Handler entry and generator resumption have separate rules below.

Names for lookup, store and binding must be nonempty. Numeric signs outside exponents use the unary opcode. A branch target is an absolute zero-based instruction index in the current function. A conditional jump consumes its condition on both paths. A closure captures the current lexical environment. The `result` instruction remembers an expression’s value for the entry point’s completion.

### Operator strings

- Both versions accept unary `!`, `-`, `+`, `typeof` and `~`.
- Both versions accept binary `+ - * / % ** == === != !== < > <= >= | ^ & << >> >>> && || ??`. The compiler emits branches for short-circuiting expressions so the skipped operand has no side effects.
- V2 adds binary `in` and `instanceof`. It also adds three unary operands for prefix and postfix updates. `#numeric` keeps a BigInt or converts the operand to a Number. `#inc` and `#dec` produce the successor or predecessor in that numeric type. The compiler saves the old numeric value when the postfix expression needs it.

### Receivers, handlers and suspension

`get_method` replaces a receiver and property key with the same receiver and the resolved callee. The compiler evaluates arguments after that lookup. `call_method` consumes the receiver, callee and `a` arguments in that order from the bottom of this stack segment. It pushes the call result.

`try_begin` and `try_finally` require an empty operand stack. They save the current lexical scope and install an exception handler. `try_end` removes the most recent handler on a normal exit. A guest exception transfers control to the saved target with the enclosing handler restored, the saved scope and one operand containing the thrown value. Fuel, timeout, allocation and capability failures escape guest handlers. A generator’s `return()` can also enter a `try_finally` cleanup target with its return value. The compiler uses `#isReturning` to distinguish this path from a throw.

`yield_value` suspends a resumable function with the top value. Normal resumption replaces it with the input to the suspended expression and restores the remaining operands, scope and handlers. The verifier only permits this opcode outside function zero and in functions whose names start with `<gen>:`, `<async>:` or `<async-gen>:`. Async functions suspend for `await`. Async generators wrap awaited inputs using `#awaitValue` so the runtime can distinguish an internal wait from an outward yield.

### Compiler conventions

The compiler erases TypeScript annotations without type checking. It implements many language features with ordinary instructions and runtime bindings. For example, `#construct` receives a constructor and arguments, `#superApply` forwards the new target, and `#iterator`, `#next` and `#close` implement synchronous iteration. An arrow named `<arrow>` or `<async>:<arrow>` captures the enclosing `#this`, `#arguments` and `#newTarget`. These names and the other internal helpers are compiler/runtime conventions. Use the matching runtime when distributing bytecode.

All serialized strings must be valid UTF-8. Ordinary string literals and paired Unicode escapes become text constants. The compiler emits a call to `#utf16` for a lone surrogate escape, preserving the JavaScript code unit without introducing invalid UTF-8 into the file.

## Verification and limits

Both encoding and decoding apply [the verifier](../ibex/codec_verify.v). It checks every instruction’s operands, including unreachable code. It follows reachable paths from an empty operand stack, zero extra lexical scopes and no local handler. A merge or loop back edge must agree on stack height, lexical depth and active handler. Stack and scope depths cannot become negative. The verifier rejects an unmatched `try_end` and leaving a scope needed by an active handler. A return or throw requires exactly one value. The entry point must return at lexical depth zero. A throw or a return from a nested function can unwind inner lexical scopes.

| Resource | Limit |
| --- | ---: |
| Whole file | 16 MiB |
| Individual UTF-8 string | 1 MiB |
| Functions | 4,096 |
| Parameters per function | 1,024 |
| Instructions across all functions | 500,000 |
| Operand stack slots per frame | 65,536 |
| Additional lexical scopes per frame | 1,024 |

The stack limit permits at most 65,536 array items, 32,768 object pairs, 65,535 ordinary call arguments or 65,534 method call arguments. Other live stack values can reduce these counts.

Verification detects malformed encodings and unsafe stack transitions. A valid program can still loop or throw. Neither version includes a signature or checksum. Use a trusted digest or signature separately when provenance matters. The [local bytecode cache](bytecode-cache.md) adds its own digest outside the VIB payload.
