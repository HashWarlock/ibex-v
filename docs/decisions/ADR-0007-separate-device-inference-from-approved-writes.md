# Separate device inference from approved writes

Proposed for the Ibex V network agent.

## Context

In the original evaluation a device prior outweighed the intended port assignment on eight reads. A reviewer can correct the inventory or a confirmed prediction. A guessed target would be especially risky for a configuration change.

## Decision

The [[component:Network agent]] accepts a reviewed Hashstack snapshot rooted at [[document:docs/network-memory/inventory.json]]. The graph describes versioned input dialects, scoped logical port ownership, explicit grants and reviewed observations. Inference can resolve a read using a unique owner. Multiple viable readings or multiple remaining devices require clarification. The policy may reduce confidence after unsuccessful reviews and cannot use positive feedback to bypass its original thresholds.

For a [[data:Network change]] require one named device, exact firmware, narrow grant, typed field, expected value and unique change ID. An operator reviews the plan digest and selects the trusted adapter. The [[api:consumes:Change connector]] verifies the caller, actual version, current state, replay history and readback. Remote tools can only preview. The local sandbox keeps its own journal.

## Consequences and verification

An inventory refresh requires sync, export and activation. This makes changes reproducible and allows verification of stale approvals. A disconnected device can still have committed the change. Reconcile receipts and observed state before further action. Run `mise run net-test` and `mise run net-verify`. See [control procedures](../network-control.md).
