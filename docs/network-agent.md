# Ibex V network translation agent

`ibex-net` translates one structured management **read** into a proposed read for one registered target. It can also forward the read through a local connector and convert the returned scalar into the source device's representation. The sample devices and firmware names are fictional. No credentials or network services are needed for the demo.

For graph-backed reads, operator feedback and controlled writes, see [Hashstack inventory and approved writes](network-control.md). The read commands described here cannot mutate device state.

## Try it

From the repository root, use `mise run net-build`. The Linux archive already includes `bin/ibex-net`. From the extracted directory or repository, run these commands.

```sh
bin/ibex-net validate --registry examples/network/registry.json
head -n 1 examples/network/requests.jsonl | bin/ibex-net translate
bin/ibex-net proxy --registry examples/network/registry.json \
  --fixtures examples/network/responses.json < examples/network/requests.jsonl
```

The first request asks for the operational state of the old switch's interface 1, expressed in the API of the replacement.

```json
{
  "source": "edge-old",
  "targets": ["edge-new"],
  "to": "api",
  "request": { "protocol": "snmp", "operation": "GET", "oid": "1.3.6.1.2.1.2.2.1.8.1" }
}
```

The agent resolves `atlas@1.0` interface index `1` to logical port `uplink` and looks up its `atlas@2.0` API identifier `xe1`. The winning candidate has probability `0.95238`. Here are the relevant fields of the simulated exchange.

```json
{
  "decision": {
    "decision": "translate",
    "plan": {
      "target": "edge-new",
      "intent": "interface.status",
      "port": "uplink",
      "outbound": { "protocol": "api", "method": "GET", "path": "/v2/interfaces/xe1/oper-state" }
    }
  },
  "reply": { "raw": "UP", "normalized": "up", "value": "1" }
}
```

| Example line | Result | Why |
| --- | --- | --- |
| 1 | Translate to API | Exact SNMP read and one compatible target |
| 2 | Clarify | Unequal priors alone cannot establish port ownership |
| 3 | Translate to SNMP | Explicit reverse route to the old firmware |
| 4 | Translate to CLI | Uptime maps to `display uptime` |
| 5 | Clarify | Equal evidence for `edge-new` and `edge-peer`. Choose one target |
| 6 | Clarify | `st` could mean `status` or `statistics`. Spell out the command |
| 7 | Deny | The route to `summit@3.1` excludes uptime |
| 8 | Deny | Global policy excludes system contact |

## Request and response contract

`translate` reads one line. `proxy` reads newline-delimited JSON on stdin and returns one JSON object per line. The line limit is 16 KiB including LF. Both default to planning with the embedded demo snapshot. Use `--registry FILE` to load an edited snapshot. A running worker retains that snapshot until restart.

* `source` is the registered device whose dialect defines the request. It need not be contacted.
* `targets` contains 1–16 unique registered IDs. They are alternatives. At most one is selected. Any unknown ID rejects the request.
* `to` is optional. Use `auto` to follow the target's ordered protocol preferences. An explicit `api`, `cli` or `snmp` is a hard constraint.
* `request` has one of the following shapes. The command, path or OID is limited to 512 bytes. Additional or duplicate fields are invalid.

| Protocol | Example request | Recognition |
| --- | --- | --- |
| CLI | `{"protocol":"cli","command":"show interface eth1 status"}` | One show, display or get command. Exact keywords take priority. Prefixes of at least two letters can abbreviate subsequent keywords. Port names are exact in the base grammar |
| SNMP | `{"protocol":"snmp","operation":"GET","oid":"1.3.6.1.2.1.2.2.1.8.1"}` | Numeric OID, optional leading dot, one object |
| API | `{"protocol":"api","method":"GET","path":"/v1/ports/1/state"}` | Exact absolute path segments. The base grammar rejects hosts, queries, traversal, fragments and escapes. The optional graph enables specific reviewed forms |

A decision includes `decision`, `reason`, the top `probability`, `margin`, `unknown_probability`, candidate evidence and SHA-256 digests. The optional `memory_hash` identifies the exact graph export. `resolution` shows how a device was chosen. Each candidate names the device, version, intent, port, selected protocol, prior, recognition quality, probability and any exclusion. `registry_hash` covers the exact registry bytes. `policy_hash` covers the embedded [policy](../netagent/policy.ts), a newline and the serialized policy parameters. The digests support comparison across runs. Use a trusted source for both the registry and binary.

Only `translate` decisions carry `plan`. A plan records the source and target contracts, the selected read and both codecs. For `clarify`, use a more precise command or a smaller target set. For `deny`, review the registry and reason. Neither outcome calls a connector. Invalid input gives a nonzero exit from `translate` or an `error` object for that line from `proxy`. With `--fixtures` or `--socket`, a successful proxy response wraps the decision and optional reply. Connector failures produce an error and never trigger a retry against another device.

## Decision model

1. V recognizes the source protocol using only bindings for the registered version. It resolves device-local identifiers through logical ports. A full command has quality `q = 1`. The base matcher multiplies quality by `0.9` per abbreviation. Explicit, unambiguous vendor aliases normalize to an exact binding first.
2. For each recognized intent and expected target, check both devices are enabled, the source protocol, both intent allowlists, the directed contract route, the logical port and the target's supported bindings. A request is limited to 128 candidate pairs. A unique graph owner can disambiguate alternatives in one domain.
3. A checkpointed native Ibex session runs the embedded TypeScript policy with this evidence. The policy applies the global deny list and selects a compatible outbound protocol. Excluded candidates receive weight zero. The VM has no connector, console or host callbacks.
4. V checks the winning decision against the thresholds and allowed bindings. It renders the registered template and parses it back against the target contract. A different or ambiguous result blocks dispatch. Input text never becomes executable source or a shell invocation.

For eligible pair `i`, `wᵢ = priorᵢ × qᵢ`. Let `u = unknown_weight + (1 − max eligible q)` and `Z = u + Σwᵢ`. Before review-based adjustment the probabilities are `wᵢ / Z` and `u / Z`. The margin is the lead over the stronger of the runner-up and unknown, floored at zero. Probabilities are **normalized model scores**. The example priors and thresholds have no measured calibration against live traffic.

The demo requires probability ≥ 0.78 and margin ≥ 0.25, with unknown weight 0.05. For two exact matches with priors 1 and 0.2, the probabilities are 0.80, 0.16 and 0.04 unknown. The lead is 0.64. Without a unique owner the agent still asks for clarification, just as it would for equal priors. If there are no eligible candidates the agent denies the request. Multiple source interpretations always require clarification when any candidate remains eligible, even if exclusions leave one possible target.

## Register a device or firmware version

The [registry](../examples/network/registry.json) is editable JSON. `register` adds one device against existing contracts, validates the complete result and prints a new snapshot. Use a new output filename so shell redirection preserves the input.

```sh
bin/ibex-net register --registry examples/network/registry.json \
  --device examples/network/device.json > lab-registry.json
bin/ibex-net validate --registry lab-registry.json
printf '%s\n' '{"source":"edge-old","targets":["edge-lab"],"request":{"protocol":"cli","command":"show interface eth1 status"}}' \
  | bin/ibex-net translate --registry lab-registry.json
```

The new device maps the uplink to `/v2/interfaces/xe17/oper-state`. It permits only interface status and system name. Review the new snapshot before deploying it.

| Registry field | Meaning |
| --- | --- |
| `schema` | Integer 1. A snapshot is at most 1 MiB |
| `policy` | `min_probability` in (0.5, 1], `min_margin` and `unknown_weight` in (0, 1], and a `denied` array of intent IDs |
| `intents` | Up to 128 semantic IDs with `kind` and a boolean `port` flag |
| `contracts` | Up to 128 exact `model@version` IDs. Each binding provides `intent`, `protocol`, `pattern` and `codec`. One binding per intent and protocol. A port-scoped pattern contains one complete `{port}` token, path segment or OID arc |
| `routes` | Up to 512 directed `from` and `to` contract pairs, each with an `allow` array of common intents. Reverse and same-version routes require explicit entries |
| `devices` | Up to 512 unique devices, each with `id`, `contract`, `enabled`, a prior in (0, 1], ordered `protocols`, `allow` and `ports`. Each port has unique `logical`, `cli`, `api` and `snmp` strings |

For a firmware change, add a new exact contract and only the routes you have verified. Review each pattern's read-only behavior against the vendor specification. Map the same logical port to the new names and indexes. Validate, exercise with fixtures, then update the device's contract and restart the agent. The registry omits addresses, secrets and connection configuration. Anyone with catalog access sees the inventory and bindings.

## Local connector and response codecs

Use `proxy --socket` for an external read adapter. It requires an explicit registry and an absolute Unix socket path in a private directory. Test with the optional Python 3 fixture connector. In the first terminal, start it and copy the printed path. Stop it with Ctrl+C.

```sh
dir=$(mktemp -d)
echo "$dir/read.sock"
python3 examples/network/bridge_demo.py "$dir/read.sock"
```

In a second terminal, substitute the path.

```sh
bin/ibex-net proxy --registry examples/network/registry.json \
  --socket /absolute/private/read.sock < examples/network/requests.jsonl
```

One new Unix stream connection carries one authorized read. The agent sends one JSON line and half-closes its write side. The connector must check the registered ID and actual model and firmware **before reading**, use its own device credentials, and return the observed contract and a scalar string. It must close its write side after replying. Both frames are limited to 16 KiB with LF. The deadline is two seconds. A missing or mismatched response contract fails the read.

```json
{"target":"edge-new","contract":"atlas@2.0","request":{"protocol":"api","method":"GET","path":"/v2/interfaces/xe1/oper-state"}}
```

```json
{"contract":"atlas@2.0","value":"UP"}
```

| Intent kind | Codecs and conversion |
| --- | --- |
| `oper` | `oper_code` uses IF-MIB values 1–7. `oper_lower` and `oper_upper` use lower and upper case. Normalization preserves names such as `lowerLayerDown` |
| `uptime` | `ticks` is unsigned 32-bit TimeTicks. `seconds` allows up to two decimals. Conversion uses integer hundredths with range checks |
| `uint` | Decimal unsigned 64-bit values stay strings to preserve precision |
| `text` | UTF-8 string up to 4096 bytes without C0 controls or DEL |

The connector owns protocol sessions, vendor parsing, host mapping and independent access control. Verify the caller and restrict source and target IDs before exposing a proxy to multiple users. The submitted source ID only identifies a dialect. This release provides application-level translation, an in-process fixture adapter and the Unix connector contract. It does not terminate raw SNMP packets, SSH or HTTPS sessions.

For a native V integration create `mut agent := netagent.new_agent(registry_text)!` per worker. Call `agent.translate(req)!` for a decision or `agent.forward(req, mut transport)!` for a reply. Implement `send(target string, contract string, wire netagent.Wire) !string` on a mutable `netagent.Transport`. Verify the version inside your implementation. Forwarding always recomputes the decision from the original request.

## Connect an MCP client

Use absolute paths for the executable and registry. This standalone stdio server supports protocol versions 2025-11-25 and 2025-06-18.

```json
{
  "mcpServers": {
    "ibex-network": {
      "command": "/absolute/path/bin/ibex-net",
      "args": ["mcp", "--registry", "/absolute/path/examples/network/registry.json"]
    }
  }
}
```

Call `network_catalog` with `{}` for the loaded registry and hashes. Call `network_translate` with the request object above as the tool arguments. Results include structured content and a text representation. Both tools are read-only. Add `--memory` and an absolute snapshot path to the arguments to enable the extra `network_plan_change` preview. MCP cannot dispatch or apply changes. See [the tool schemas](network-tools.json) and [the implementation decision](decisions/ADR-0006-translate-registered-device-reads-through-ibex-v.md).

## Evaluate vendor profiles

The [vendor evaluation](network-evaluation.md) exercises six documentation-derived profiles across Cisco, Juniper, Aruba and MikroTik. Run `mise run net-eval` to generate a searchable local accuracy report. The lab registry is separate from the demo. Its port assignments and policy weights are synthetic. Use one explicit target unless the graph records verified ownership.

## Verify from source

`mise run net-test` exercises registry checks, protocol matching, version routes, the scoring policy, response conversion, proxy adapters and MCP. The protocol matrix covers four intents in both directions between two versions for every protocol pair. Unix tests use temporary local sockets. `mise run net-demo` runs all eight sample requests. `mise run net-release` builds the optimized binary with GCC.
