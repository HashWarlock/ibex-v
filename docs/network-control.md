# Hashstack inventory, feedback and approved writes

The V agent reads a fixed export of the local Hashstack memory graph. The export determines which vendor parsers, ownership records, feedback and write grants apply. The supplied graph describes a **lab**. Keep real inventory, connectors and approval records private. No command here requires device credentials.

## Try a graph-backed read

Run `mise run net-build` first when building from source. In the Linux archive the executable is already present.

```sh
lab=examples/network/vendors
bin/ibex-net validate --registry "$lab/registry.json" --memory "$lab/memory.json"
printf '%s\n' '{"source":"mx","targets":["cat12","cat9"],"to":"cli","request":{"protocol":"cli","command":"show interfaces ge-0/0/0 terse"}}' |
  bin/ibex-net translate --registry "$lab/registry.json" --memory "$lab/memory.json"
```

Junos port `ge-0/0/0` maps to `access`. The two candidate switches share a campus domain. Hashstack records `cat9` as the owner for access ports. The resulting IOS XE CLI read is `show interfaces gigabitethernet1/0/2`. Without the graph, the agent asks which switch to use. Supplying one target selects it explicitly for reads, subject to all route, binding and device checks.

## Build the snapshot

The [inventory node](network-memory/inventory.json) references six profile documents and a [review document](network-memory/reviews.json). Hashstack indexes them through `product.json` in `.hashstack/memory.sqlite`. After reviewing changes to the documents, run the following from the Ibex V root with the Hashstack CLI on PATH. The packaged CLI can also be used with `export PATH="$PWD/bin:$PATH"`.

```sh
hashstack sync
hashstack neighbors document:docs/network-memory/inventory.json
hashstack get document:docs/network-memory/cat9.json
node tools/network-memory.mjs
node tools/network-memory.mjs --check
bin/ibex-net validate --registry "$lab/registry.json" --memory "$lab/memory.json"
```

`mise run net-memory` runs the same export. Set `HASHSTACK_BIN` to select the CLI. The exporter follows outgoing `references` edges, fetches each document by content hash and rechecks the root and linked hashes before publishing. It fails on a stale Hashstack index. `--check` compares the export with the current graph without writing. Agent startup verifies the Hashstack node hashes, document identities, closed reference set, complete registration, exact firmware pins, unique ownership, grant types and feedback. Both inputs are limited to 1 MiB. Deploy them as a reviewed pair and restart workers after changes or revocation. Hashes provide drift detection. Authenticate the publisher and protect both files with filesystem permissions.

Each profile names one device and contract, a dialect, an optional domain, exclusive `managed_ports` in that domain and independent `grants`. Unknown grants fail validation. An empty grant list disallows all writes. A domain owner resolves a choice only among alternatives in the same domain. A blocked owner never authorizes redirection to a peer. Without ownership, two eligible alternatives always require clarification, even when their priors differ. If too little evidence remains for the only eligible device, the probability and margin checks still apply.

## Vendor input forms

All input aliases resolve to one registered binding and one registered port, then use the ordinary intent checks and output renderer. These are input dialects. A Cisco RESTCONF request can describe a status read even when a Cisco target has only CLI and SNMP output bindings. The alias must have its canonical binding on the source. Unsupported syntax never passes through to a connector.

| Profile | Accepted examples and constraints |
| --- | --- |
| IOS XE | `show int Gi3/0/2 cou` and case variants. Interface and counter prefixes require three characters for alias normalization. Equivalent short and long port IDs cannot coexist on different logical ports. RESTCONF supports keyed ietf-interfaces operational state and incoming octets |
| Junos | Physical ports with `statistics <port>` or `<port> extensive` can select the registered incoming-byte field |
| AOS-CX | Exact registered REST version, system hostname selector and encoded interface keys for link state or received bytes |
| RouterOS | `/system/identity/print` and the equivalent space form. The interface property list must contain `running` and can include name, type and MTU once each |

Only the scoped interface key parser decodes slash escapes, once. These profiles describe field projections. Live vendor parsing and credential management are connector responsibilities.

## Review and confidence

The graph initially holds four successful offline reviews from binary revision `5822db6`. They cover the two lab Catalyst 17.12.1 ports, two output protocols and the Juniper 24.4R1.9 destination. Inputs used `SHOW interfaces` followed by two spaces and the full port token. They differ in spelling from the frozen suite but share its bindings. No fleet history or human verdicts were assumed.

The feedback bucket is the ordered source and target contract pair, original input protocol and intent. When exactly one unambiguous interpretation remains, the Ibex policy computes `(4 × raw_probability + correct_reviews) / (4 + review_count)`. This is a beta prior centered on the original score with weight four. The remainder goes to the unknown outcome. The raw and adjusted probability and margin must both meet the configured floors. Feedback cannot override an exclusion, a missing ownership decision, or a write check. Four successes lift 0.9524 to 0.9762 in that bucket. This is still a model estimate. Validate calibration on a representative holdout before relying on it.

After **independently checking** a translation, a reviewer can propose a verdict. This example prints a proposed file for a hypothetical incorrect result.

```sh
printf '%s\n' '{"source":"mx","targets":["cx"],"to":"api","request":{"protocol":"cli","command":"show version"}}' |
  bin/ibex-net review --registry "$lab/registry.json" --memory "$lab/memory.json" \
    --reviewer lab-reviewer --outcome incorrect > proposed-reviews.json
```

Use `correct` or `incorrect`. The agent replays the read, requires an emitted plan and rejects duplicate request digests. The proposal contains a hash of the typed request, reviewer identifier, bucket, origin and verdict. It retains no raw response. Review the diff against `docs/network-memory/reviews.json` before incorporating it. The maximum is 2,048 observations. Protect review access separately. A reviewer ID is an attribution field. Neither MCP nor a device reply can approve a review. A running agent remains unchanged until the operator syncs, exports and reloads the graph.

## Preview and apply a local change

All changes require one explicit device, its exact contract, one allowed operation and protocol, the expected current value, a replacement and a unique change ID. A port description additionally requires exclusive ownership of the logical port. The native write gate checks these constraints independently of read confidence. The lab grants are intentionally narrow.

| Device | Intent | Output |
| --- | --- | --- |
| `cat12` | `system.name` | CLI hostname or SNMP SET sysName.0 |
| `cat12` | `interface.description` on `uplink` | SNMP SET ifAlias.302 |
| `ros26` | `system.name` | SNMP SET sysName.0 or RouterOS POST `/rest/system/identity/set` with field `name` |

Hostnames are ASCII DNS labels of 1–63 bytes, starting with a letter and ending with a letter or digit. The AOS-CX limit is 32. Interface aliases allow up to 64 ASCII bytes of letters, digits, interior spaces and `.,:-_/`. The empty string clears an alias. Raw commands, URLs, credentials, write flags inside input, multiple changes, arbitrary OIDs and fallback targets are rejected.

```sh
lab=examples/network/vendors
dir=$(mktemp -d)
cp "$lab/control-state.json" "$dir/state.json"
bin/ibex-net plan --registry "$lab/registry.json" --memory "$lab/memory.json" < "$lab/change.json"
```

Inspect the target, contract, port, expected and desired values and rendered payload. The sample changes a lab port description from `old uplink` to `Campus uplink`. Use the full `approval` digest printed by that reviewed preview.

```sh
bin/ibex-net apply --registry "$lab/registry.json" --memory "$lab/memory.json" \
  --state "$dir/state.json" --approve 'sha256:REPLACE_WITH_REVIEWED_DIGEST' < "$lab/change.json"
```

`apply` reads one JSON object through EOF, up to 4 KiB. It replans and checks the exact digest over the change and registry, memory and policy digests. A change to any of them invalidates approval. The local adapter locks the containing directory, checks the observed value and contract, spends the change ID and replaces the state file atomically. The receipt includes before and after readback. The replay journal holds up to 8,192 IDs and is scoped to that file. Use a private, existing copy in a directory without symlinks. A new fixture copy starts a new journal.

An approval digest identifies a reviewed plan. Anyone who can preview the plan can compute it. Protect the CLI and connector with independent authentication, authorization and change review. Do not automatically pipe the preview digest into a live apply operation.

## Connect a trusted write adapter

A separate operator-owned Unix socket can replace `--state` with `--write-socket /absolute/private/change.sock`. The socket receives one LF-terminated JSON object with `op` equal to `compare_and_set` and `plan` equal to the complete preview. The response has exactly six string fields, `target`, `contract`, `change_id`, `approval`, `before` and `after`, followed by LF and EOF. The deadline is two seconds and each frame is limited to 16 KiB. The connector must verify the caller, actual target, firmware and independent permissions, enforce a durable replay journal and compare the expected value before executing. Re-read the actual field and return the observed values. If the device cannot safely meet these conditions, refuse the write.

A timeout, bad receipt or disconnect can occur after a commit. The agent makes no automatic retries. Reconcile the observed target state and journal first. The agent provides typed operations over the connector protocol. Shipping a vendor-specific credentialed SNMP, SSH or HTTPS client is outside this package.

With `--memory`, MCP adds `network_plan_change` for preview alongside catalog and translation. It cannot apply changes, accept approvals, choose a socket or modify the graph. For native embedding use `Agent.plan_change` and `Agent.apply_change` with a trusted `ChangeTransport`. Run `node tools/network-control-test.mjs` to check the disposable local writes and rejection paths without a live connector.
