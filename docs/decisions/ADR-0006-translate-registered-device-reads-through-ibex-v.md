# Translate registered device reads through Ibex V

Proposed for the network agent prototype.

## Context and constraints

Firmware changes the spelling of commands, identifiers for a physical port and the representation of a response. A caller familiar with an older switch may only know that the intended replacement is one of two devices. Translating to a valid command on the wrong interface could produce a convincing but incorrect answer.

## Decision

The [[component:Network agent]] accepts structured reads. A [[data:Device registry]] associates each device with one exact model and firmware version. A directed version route, both devices and the global policy must permit an intent. A logical port links local names and indexes across versions. Port IDs only come from the snapshot.

A fixed TypeScript policy in a native [[data:Session]] ranks recognized intents and eligible targets. It reserves probability for unknown requests and requires a minimum probability and lead. Competing source interpretations require clarification even when a route blocks one. V retains control over validation, rendering, a final reverse lookup, and optional dispatch. The VM has no adapter callbacks. Registry and policy digests travel with each [[data:Network decision]].

## Alternatives and consequences

Pairwise command rewrites multiply with protocol and version combinations. An intent and two response codecs allow each binding to be tested in both directions. Adding a new intent requires explicit reviewed entries. This also makes unsupported translations visible.

A learned classifier would need representative labeled traffic and ongoing calibration. The prototype uses operator priors and an explicit unknown weight. Operators should validate the thresholds on reviewed examples before relying on them. A trusted connector checks the actual device version and returns a scalar. Credential handling and protocol sessions stay with that connector.

## Verification

Run `mise run net-test` and `mise run net-demo`. Check the [agent contract](../network-agent.md) when changing a firmware mapping, confidence rule or connector. Live-device verification and an approval decision remain with the deployment owner.
