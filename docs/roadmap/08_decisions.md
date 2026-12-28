# 08. Faction action AI and autonomous world loop

[Milestone tracker](00_tracker.md) · Previous [07 · Modular events and resource reservations](07_events.md) · Next [09 · VISE capability verification and live territories](09_live.md)

**Outcome**  Factions choose explainable actions without player input and respond to other events.

**Dependencies**  Phase 7 admission and receipts. Use world facts from Phases 2–6.

**Design references**  [Part 6](../../roadmap/6_faction_action_ai.md) · [VISE evidence](../VISE_RESEARCH.md)

## Knowledge and options

- [x] **08.01** Construct faction-visible snapshots for self, territory, commitments, known relationships, event summaries, schedules and history.
- [x] **08.02** Attach observation source, age, confidence and expiry. Expire at the boundary. Test unknown mandatory inputs and declared soft fallbacks independently.
- [x] **08.03** Generate bounded candidates using the configured event catalog and stable keys. Rotate the cursor so later territories receive consideration.
- [x] **08.04** Deduplicate requests for an existing commitment. Reserve a no-change option outside the candidate cap.

## Score and select

- [x] **08.05** Apply hard gates before scoring. Exclude a paired activity with one free seat even when all other scores are high.
- [x] **08.06** Implement linear, threshold and smooth curves with finite normalized outputs. Reject invalid weights, missing curves and zero totals.
- [x] **08.07** Calculate the weighted mean and round to millionths for comparisons. Log contributions, exclusions, active cooldown and input freshness.
- [x] **08.08** Build the shortlist from minimum score and best-score margin. When variation is off, break ties by key.
- [x] **08.09** Use a saved draw only for a multi-option selection. Isolate timing, appearance and conflict streams. Persist algorithm versions and state.
- [x] **08.10** Require a challenger to exceed the incumbent plus switch margin after the minimum commitment. Revalidate interruptions with Part 5.

## Feedback and scheduling

- [x] **08.11** Stage a choice, next random state and request together. Discard a draft if inputs changed. Keep a deferred request pending without rerolling.
- [x] **08.12** Stagger scheduled evaluations and coalesce relevant change notifications. Bound evaluation work and record maximum queue age.
- [x] **08.13** Start commitment on acceptance, cooldown on completion and retry delay on rejection. Reconcile after load using the existing receipt.
- [x] **08.14** Run two factions with different preferences against the same visible facts. Change an observed event and trace the resulting eligibility or score change.
- [x] **08.15** Keep optional multi-step planning separate. Document an unmet dependency before adding bounded search and test exhaustion with a wait fallback.

## Milestone proof

- [x] **08.16** Score 0.70, 0.62 and 0.59 with margin 0.10 and minimum 0.35. Verify draw 0.60 selects the second. A 0.70 challenger cannot displace 0.58 plus 0.12.
- [x] **08.17** At world revision 17 score Harbor with schedule 0.8 and availability 1. Verify 0.866667 and one accepted request for the two seats.
- [x] **08.18** Finish at 150000 ms and check eligibility returns at 170000 subject to fresh inputs. Repeat across reload and compare the decision trace.
- [x] **08.19** Run an unattended scenario through several evaluation cycles. Prove every commitment has an accepted instance and no stale request owns resources.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 08.01–08.19 | 5c937b5, clean Windows VISE Offline | 1,368 assertions per VM. Harbor scored 0.866667, completed at 150000 and regained eligibility at 170000. Replayed choices matched. Optional search deferred with exhaustion tested. | [Scope and tests](../phase08.md) |
