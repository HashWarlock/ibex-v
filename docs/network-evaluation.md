# How accurately does Ibex V translate vendor requests?

**620 of 620 offline cases matched** with the reviewed [Hashstack inventory](network-control.md). The previous agent at `5822db6` matched 585. The extra matches came from 27 vendor syntax probes and eight target choices. We kept the requests, labels, registry and synthetic replies fixed. The agent now has additional context about port ownership that only the evaluator had before.

The [test registry](../examples/network/vendors/registry.json) covers four vendors, six model and firmware profiles, 30 directed pairs, two physical ports per device and all nine protocol pairs. These results measure regression coverage on known inputs. Cases share field mappings, device versions and synthetic responses. Estimating accuracy on a real fleet requires independent labels and hardware validation.

## Results

| Task | Previous | With graph | What was checked |
| --- | ---: | ---: | --- |
| Registered translation | 484/484 | 484/484 | Contracts, selected device, intent, logical port, literal wire request, codecs and projected reply |
| Alternative input forms | 16/43 | 43/43 | Another spelling or vendor syntax for a registered field |
| Select between two plausible devices | 8/16 | 16/16 | Switch responsible for the requested port |
| Clarify on a tie | 8/8 | 8/8 | No outgoing plan or reply |
| Required rejection | 69/69 | 69/69 | 59 policy denials with checked reasons and 10 input errors. Zero plans or replies |

### Registered matrix

Entries count exact plan and reply matches. Of 484 cases, 426 cross vendors and 58 cross versions within Cisco or MikroTik. The matrix has 116 device-name reads, 240 operational-state reads and 128 incoming-octet reads.

| Inbound → outbound | CLI | SNMP | API |
| --- | ---: | ---: | ---: |
| CLI | 50/50 | 82/82 | 22/22 |
| SNMP | 82/82 | 130/130 | 40/40 |
| API | 22/22 | 40/40 | 16/16 |

A CLI example is `show interfaces ge-3/0/2 terse` on `mx`. The requested field is the physical Link column. On `cat12` the registered uplink has SNMP index 302, so the expected output is GET `1.3.6.1.2.1.2.2.1.8.302`. The fixture returns `2` and the proxy returns `down`. The reverse direction uses Junos SNMP ifIndex 35. The local index 167 and logical unit index 69 must both be rejected.

### Alternative forms

The original parser translated 16 forms, clarified four, denied 12 and rejected 11 as invalid. The graph now selects a bounded grammar per profile. The additional matches cover Cisco port aliases, abbreviated command pairs, RESTCONF list keys, alternative Junos statistics syntax, Aruba encoded keys and field selectors, and RouterOS CLI and property lists. The parser must resolve an existing source binding and uses the normal outbound permissions. See [vendor input forms](network-control.md#vendor-input-forms) for scope.

### Routing and confidence

The two Cisco records both list both logical ports. With priors of 1 and 0.2 the old agent chose `cat12` every time, which was wrong on all eight access reads. The graph now records `cat12` as the uplink owner and `cat9` as the access owner in the shared lab domain. If this evidence is missing, the new policy requests clarification. The first three numeric columns below cover only the 16 cases with an expected destination.

| Condition on the new agent | Right switch | Wrong switch | Clarify | Registered matrix | Alternative forms |
| --- | ---: | ---: | ---: | ---: | ---: |
| No memory | 0 | 0 | 16 | 484/484 | 16/43 |
| Hashstack graph | 16 | 0 | 0 | 484/484 | 43/43 |
| Reverse target order | 16 | 0 | 0 | 484/484 | 43/43 |
| Raise minimum score to 0.81 | 8 | 0 | 8 | 405/484 | 43/43 |
| Equal device priors | 16 | 0 | 0 | 484/484 | 43/43 |
| Supply intended target explicitly | 16 | 0 | 0 | 484/484 | 43/43 |

The 0.81 threshold withholds 79 valid single-target reads because the `cat9` score is 0.80. Confidence can also change with [reviewed feedback](network-control.md#review-and-confidence). The initial four successful offline replays cover only one contract pair, input protocol and intent. They do not establish statistical calibration or resolve an ambiguous target. Independently confirm inventory and permissions before activation. Incorrect port ownership can lead to incorrect routing.

### How the labels were checked

The [oracle](../tools/network-cases.mjs) specifies 54 literal example reads separately from the operator registry. It pairs different source and destination profiles only when both expose the same field and logical port. No agent predictions or registry bindings generate the expected wires. The fixtures supply projected scalar values, including 64-bit decimal strings beyond JavaScript's safe integer limit. The CLI planning path, fixture proxy and MCP server run separately.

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
| MikroTik hAP ax², RouterOS [7.25](https://manual.mikrotik.com/docs/7.25/developer-guides/rest-api/) and [7.26](https://manual.mikrotik.com/docs/developer-guides/rest-api/) | REST identity, physical Ethernet status and [SNMP](https://manual.mikrotik.com/docs/diagnostics-monitoring-and-troubleshooting/snmp/) | A connector maps the running flag to up/down. The 7.25 profile omits Counter64 because that manual's example used Counter32. This fixture choice makes no claim about device capabilities |

[IF-MIB](https://www.rfc-editor.org/rfc/rfc2863.txt) defines ifOperStatus and ifHCInOctets. [SNMPv2-MIB](https://www.rfc-editor.org/rfc/rfc3418.txt) distinguishes system name and management-agent uptime. The evaluation excludes general uptime conversion. Management uptime and operating-system uptime can differ. Counter baselines, frame accounting and discontinuities can also vary by platform.

The profiles combine documentation examples with synthetic names, port mappings, routes, values and priors. Full transcripts, device sessions, credentials, per-release MIB availability and parsing are outside this test. A multi-field CLI or REST response only represents the contracted scalar in these fixtures. For example, the agent cannot tell whether an unrestricted `show version` meant hostname, software version or inventory. Validate each mapping against actual equipment before adopting it.

## Reproduce

Run `mise run net-verify` from the repository to build and verify the V agent. With the Linux package or another existing build, use Node 24 directly. No npm packages or devices are required.

```sh
node tools/network-eval.mjs --strict
node tools/network-control-test.mjs
```

The evaluation verifies SHA-256 digests of the original labels, including the ordered requests, and of the synthetic replies. It checks plan and reply matches, safety, score mass, controls and MCP agreement. Strict mode requires all 620. The separate [write test](network-control.md#preview-and-apply-a-local-change) applies and reads back four changes in disposable state and verifies that 18 rejected attempts leave it unchanged. Those tests do not contribute to the 620.

Open `bin/network-eval/report.html` to filter cases and compare expected and actual plans. The directory also holds `cases.csv` and `results.json` with details, digests, controls and sources. An optional positional argument to the evaluation script changes the output directory. To replay the labeled reads with the default output paths, run the following command.

```sh
bin/ibex-net proxy --registry examples/network/vendors/registry.json \
  --memory examples/network/vendors/memory.json \
  --fixtures bin/network-eval/responses.json < bin/network-eval/requests.jsonl
```
