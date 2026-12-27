# 07. Modular events and resource reservations

[Milestone tracker](00_tracker.md) · Previous [06 · Persistent conflicts and streaming transitions](06_conflicts.md) · Next [08 · Faction action AI and autonomous world loop](08_decisions.md)

**Outcome**  Compose and interrupt events while preserving claims, receipts and results.

**Dependencies**  Phase 6 conflict contracts and Phase 5 storage. Start with manual requests.

**Design references**  [Part 5](../../roadmap/5_modular_event_system.md) · [VISE evidence](../VISE_RESEARCH.md)

## Definition builder

- [ ] **07.01** Register versioned components for eligibility, roles, reservations, progress, effects, completion, cleanup and follow-ups.
- [ ] **07.02** Validate parameter types, required inputs, output compatibility, roles, execution mode and capability requirements.
- [ ] **07.03** Build a fixed sequence first. Add optional branches, bounded children, parallel steps and explicit join conditions. Reject unbounded cycles.
- [ ] **07.04** Pin the resolved graph and component revisions. Reject edits to completed steps and stage replacements only for unstarted components.

## Queue and admission

- [ ] **07.05** Assign a world sequence and request ID. Check the receipt before admission, reject conflicting payloads and deduplicate identical deliveries.
- [ ] **07.06** Process a bounded queue by priority then sequence. Revalidate observed revisions and expire at or after the deadline.
- [ ] **07.07** Return accepted, deferred or rejected with a reason. Deferred requests retain their deadline and retry time without claims or instances.
- [ ] **07.08** Acquire all member, seat and event claims with the instance, receipt and commitment in one validated update. Test rollback on the final failed claim.
- [ ] **07.09** Persist unresolved receipts. Retire only a contiguous settled prefix and reject requests at or below the retired watermark.

## Execution and dynamic change

- [ ] **07.10** Implement starting, running, suspended, completing and terminal states. Define startup timeouts, resume validation and failure reasons.
- [ ] **07.11** Apply each effect once using instance, step, occurrence and effect index. Publish facts after commit and reconcile unconfirmed physical work separately.
- [ ] **07.12** Suspend an interruptible patrol and transfer its claims atomically. Reacquire before resume. Reject preemption of a protected instance.
- [ ] **07.13** Link one conflict event to Part 4. Add a third faction once while running, preserve parent identity and reject the same join after resolution.
- [ ] **07.14** Exercise routine activity, patrol, patrol interruption, territory conflict, additional participation, vehicle encounter and recovery as separate abstract fixtures.
- [ ] **07.15** Constrain child count and depth. Cancel a parent mid-step and verify each child follows its declared cancellation policy and releases only its own claims.

## Milestone proof

- [ ] **07.16** Admit request_0042 at 120000 ms for two members and seats 1 and 2. Duplicate it before and after reload. Observe one event_0042.
- [ ] **07.17** Submit a competing request for the same seats. Verify no partial claims, then test expiry at the exact deadline.
- [ ] **07.18** Resume a checkpoint midway through the activity. At 150000 ms verify one completion, no duplicate effects and no held seats.
- [ ] **07.19** Inject a lost notification, an unavailable component and a stale generation. Verify recoverable state and a bounded retry path.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| Pending | — | — | — |
