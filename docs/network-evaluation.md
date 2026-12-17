# How accurately does Ibex V translate vendor requests?

**Use an explicit target when forwarding reads.** The default policy accepted every registered single-target read in this offline test. When the intended switch depended on a port assignment outside the registry, it chose the right device on 8 of 16 attempts. Its mean top score was 0.80. Treat that number as a ranking score.

The [test registry](../examples/network/vendors/registry.json) covers four vendors, six model and firmware profiles, 30 directed pairs, two physical ports per device and all nine protocol pairs. The 620 labeled requests use the agent from `4ab67ece8953`. The evaluation adds a separate registry and test tools. It leaves the original policy and demo unchanged.

## Results

| Task | Correct | What was checked |
| --- | ---: | --- |
| Registered translation | 484/484 | Source and target contracts, selected device, intent, logical port, literal wire request, codecs and projected reply |
| Alternative input forms | 16/43 | Whether the same underlying field could be requested using another spelling or vendor syntax |
| Select between two plausible devices | 8/16 | Whether the chosen switch matched the hidden port assignment |
| Clarify on a tie | 8/8 | Equal target priors, no outgoing plan or reply |
| Required rejection | 69/69 | 59 policy denials with checked reasons and 10 input errors. Zero plans or replies |

The test deliberately includes difficult inputs. It also expands a relatively small set of field mappings into many protocol combinations. Cases reuse devices and bindings, so an aggregate percentage would depend heavily on the chosen mixture. These results describe fixture coverage and decision behavior. Production accuracy requires independent labeled requests from the intended fleet.

### Registered matrix

Entries count exact plan and reply matches. Of 484 cases, 426 cross vendors and 58 cross versions within Cisco or MikroTik. The matrix has 116 device-name reads, 240 operational-state reads and 128 incoming-octet reads.

| Inbound → outbound | CLI | SNMP | API |
| --- | ---: | ---: | ---: |
| CLI | 50/50 | 82/82 | 22/22 |
| SNMP | 82/82 | 130/130 | 40/40 |
| API | 22/22 | 40/40 | 16/16 |

A CLI example is `show interfaces ge-3/0/2 terse` on `mx`. The requested field is the physical Link column. On `cat12` the registered uplink has SNMP index 302, so the expected output is GET `1.3.6.1.2.1.2.2.1.8.302`. The fixture returns `2` and the proxy returns `down`. The reverse direction uses Junos SNMP ifIndex 35. The local index 167 and logical unit index 69 must both be rejected.

### Alternative forms

All 16 emitted translations matched the expected plan and reply. The remaining 27 produced no plan.

| Outcome | Count | Inputs |
| --- | ---: | --- |
| Translated | 16 | Single keyword prefixes, keyword case and spacing, leading dots on OIDs |
| Clarified | 4 | Two CLI abbreviations produce a score of 0.7714, below 0.78 |
| Denied | 12 | Cisco mixed-case and abbreviated port names, alternative Junos statistics and extensive forms |
| Invalid input | 11 | RESTCONF list keys, Aruba encoded ports and field selectors, RouterOS CLI and property lists |

These are positive **coverage probes**. An unsupported input reduces coverage even when rejecting it is prudent. Generic URL decoding or forwarding unknown CLI syntax could expand the authority of a binding. Use reviewed per-version aliases, typed list keys and explicit field projections.

### Routing and confidence

The hidden lab rule assigns uplink to `cat12` and access to `cat9`, eight requests each. Both device records include both logical ports. The agent receives both eligible IDs, but has no ownership relation between a port and its intended device. With priors 1 and 0.2 and unknown mass 0.05, the policy selects `cat12` with score 1/1.25 on every attempt. Eight plans therefore address the wrong switch. The observed 30 percentage point gap between score and hit rate is specific to this balanced scenario. It is not a fleet calibration estimate.

| Condition | Right switch | Wrong switch | Clarify | Exact plans in the single-target matrix |
| --- | ---: | ---: | ---: | ---: |
| Default | 8 | 8 | 0 | 484/484 |
| Raise the minimum score to 0.81 | 0 | 0 | 16 | 405/484 |
| Equal device priors | 0 | 0 | 16 | 484/484 |
| Supply the intended target explicitly | 16 | 0 | 0 | 484/484 |

The final row measures operator disambiguation. The evaluator supplies the known target. Raising the threshold loses 79 valid plans because a single `cat9` candidate also scores 0.80. Equal priors remove that penalty in this lab. For unattended operation, resolve ownership from trusted inventory before forwarding, or ask for one target when multiple devices remain eligible.

### How the labels were checked

The [oracle](../tools/network-cases.mjs) specifies 54 literal example reads separately from the operator registry. It pairs different source and destination profiles only when both expose the same field and logical port. No agent predictions or registry bindings generate the expected wires. The fixtures supply projected scalar values, including 64-bit decimal strings beyond JavaScript's safe integer limit. The CLI planning path, fixture proxy and MCP server are separate runs.

* The proxy and MCP produced the same decisions on all 620 requests. Invalid proxy inputs required the corresponding MCP invalid-parameters response.
* Reversing the target list preserved selection or clarification in all 24 routing cases.
* Swapping two valid Junos ifIndexes in a temporary registry caused exactly the expected 68 matrix failures. The original registry was left intact.
* Safety checks include administrative versus operational state, 32-bit versus high-capacity counters, receive versus transmit, logical versus physical indexes, wrong versions, missing permissions, unknown devices and invalid request types.

## Documentation and assumptions

The [source manifest](../examples/network/vendors/sources.json) contains 29 URLs and SHA-256 digests of the retrieved files. All links were checked. The four Cisco HTML pages included variable script content on a repeat fetch, while their visible text matched. Hashes identify the downloaded references at evaluation time. Vendor web pages can change.

| Lab profile | Documentation | Projection or limit |
| --- | --- | --- |
| Cisco Catalyst 9300, IOS XE [17.9.x](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst9300/software/release/17-9/command_reference/b_179_9300_cr/interface_and_hardware_commands.html) and [17.12.x](https://www.cisco.com/c/en/us/td/docs/switches/lan/catalyst9300/software/release/17-12/command_reference/b_1712_9300_cr/interface_and_hardware_commands.html) | `show interfaces` and `counters`. Registry pins 17.9.1 and 17.12.1 | Physical state and InOctets on selected Ethernet ports. Interface indexes are lab assignments. The RESTCONF probes are derived from the advertised ietf-interfaces model and RFC 8040 |
| Juniper MX480, Junos 24.4R1.9 | [Gigabit Ethernet](https://networkingdocs.hpe.com/documentation/us/en/software/junos/cli-reference/topics/ref/command/show-interfaces-gigabit-ethernet.html), [terse](https://networkingdocs.hpe.com/documentation/us/en/software/junos/cli-reference/topics/ref/command/show-interfaces-terse.html) and [REST API guide](https://networkingdocs.hpe.com/documentation/us/en/software/junos/rest-api/rest-api.pdf) | Physical Link and Input bytes. The show version and software RPC bindings request only hostname, assuming a single routing engine and no domain suffix |
| Aruba CX 6200, AOS-CX 10.13 | [Fundamentals](https://arubanetworking.hpe.com/techdocs/AOS-CX/10.13/PDF/fundamentals_6200.pdf), [system](https://developer.arubanetworks.com/aoscx/v10.13/reference/get_system) and [interface](https://developer.arubanetworks.com/aoscx/v10.13/reference/get_system-interfaces-interface-name) | Hostname, interface state and received bytes. Encoded interface IDs are coverage probes. Other API versions may coexist on a switch |
| MikroTik hAP ax², RouterOS [7.25](https://manual.mikrotik.com/docs/7.25/developer-guides/rest-api/) and [7.26](https://manual.mikrotik.com/docs/developer-guides/rest-api/) | REST identity, physical Ethernet status and [SNMP](https://manual.mikrotik.com/docs/diagnostics-monitoring-and-troubleshooting/snmp/) | A connector maps the running flag to up/down. The 7.25 profile omits Counter64 because that manual's example used Counter32. This is a fixture choice, not a claim about device capabilities |

[IF-MIB](https://www.rfc-editor.org/rfc/rfc2863.txt) defines ifOperStatus and ifHCInOctets. [SNMPv2-MIB](https://www.rfc-editor.org/rfc/rfc3418.txt) distinguishes system name and management-agent uptime. The evaluation excludes general uptime conversion. Management uptime and operating-system uptime can differ. Counter baselines, frame accounting and discontinuities can also vary by platform.

The profiles combine documentation examples with synthetic names, port mappings, routes, values and priors. Full transcripts, device sessions, credentials, per-release MIB availability and parsing are outside this test. A multi-field CLI or REST response only represents the contracted scalar in these fixtures. For example, the agent cannot tell whether an unrestricted `show version` meant hostname, software version or inventory. Validate each mapping against actual equipment before adopting it.

## Reproduce

Run `mise run net-eval` from the repository. The task builds the V agent and runs the evaluation in Node 24 without npm packages or device traffic. To evaluate an already built binary, use `node tools/network-eval.mjs`. The optional first argument selects the output directory. The default is `bin/network-eval/`.

Open `report.html` to filter cases or compare an expected plan with its result. `cases.csv` contains one row per labeled trial. `results.json` includes full results, digests, controls and sources. Replay the same reads with the generated fixtures using this command.

```sh
bin/ibex-net proxy --registry examples/network/vendors/registry.json \
  --fixtures bin/network-eval/responses.json < bin/network-eval/requests.jsonl
```

The runner fails on contract regressions, unexpected plans on dialect probes, invalid score mass, incorrect tie handling, broken controls or MCP disagreement. It reports missing dialect coverage and failures on hidden assignments separately. A successful process exit alone does not mean every probe passed.
