# 04. Member types, attributes and population reconciliation

[Milestone tracker](00_tracker.md) · Previous [03 · Territory geometry, capacity and activity data](03_territories.md) · Next [05 · World slots, checkpoints and recovery](05_checkpoints.md)

**Outcome**  Resolve requested type counts into stable characters without losing reserved members.

**Dependencies**  Phases 2–3. Apply the two Harbor patches together.

**Design references**  [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [VISE evidence](../VISE_RESEARCH.md)

## Type definitions

- [ ] **04.01** Create separate visual, AI and faction member type registries. Resolve each reference against the pinned revision.
- [ ] **04.02** Validate required visual features and approved variations. Reject a variation that removes an identifying feature.
- [ ] **04.03** Use vanilla_default for unspecified behavior. Track explicit overrides, duration, interruption and restoration for each supported adjustment.
- [ ] **04.04** Keep configured maximum, initial and last observed health separate. Reject unsupported ranges and preserve unknown observations.
- [ ] **04.05** Keep accuracy inactive until units, valid range and readback have been established on the target host.
- [ ] **04.06** Apply the Part 3 patches at expected revision 1. Preserve the original anchors, advance both edited records to 2 and reject stale reapplication.

## Population reconciliation

- [ ] **04.07** Validate every composition row against its owning faction. Reject duplicates, negative or fractional counts and totals inconsistent with the target.
- [ ] **04.08** Build a deterministic difference between requested counts and existing eligible records. Allocate IDs only for a genuine shortage.
- [ ] **04.09** Keep logical membership independent of live bindings and placement capacity. Explain unplaced, pending, reserved, retiring and unknown states.
- [ ] **04.10** Retire surplus members in the documented order. Protect active claims and queue reconciliation when a claim ends.
- [ ] **04.11** Handle ownership changes using the new owner's compatible composition. Never silently remap a former member to a new faction.
- [ ] **04.12** Retain historical outcomes and missing references through reload. Resolve a missing type through an explicit replacement or report the blocked record.

## Milestone proof

- [ ] **04.13** Create six Harbor Regular members, reserve the newest two, lower the target and count to four and retire the newest two unreserved members.
- [ ] **04.14** Repeat reconciliation and reload. Verify the same four IDs remain and no new look is drawn.
- [ ] **04.15** Change a shared visual preset and verify existing members retain their pinned selection until explicit refresh.
- [ ] **04.16** Inject a failed attribute application and verify the member remains uniquely bound with a diagnostic.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| Pending | — | — | — |
