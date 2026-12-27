# 04. Member types, attributes and population reconciliation

[Milestone tracker](00_tracker.md) · Previous [03 · Territory geometry, capacity and activity data](03_territories.md) · Next [05 · World slots, checkpoints and recovery](05_checkpoints.md)

**Outcome**  Resolve requested type counts into stable characters without losing reserved members.

**Dependencies**  Phases 2–3. Apply the two Harbor patches together.

**Design references**  [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [VISE evidence](../VISE_RESEARCH.md)

## Type definitions

- [x] **04.01** Create separate visual, AI and faction member type registries. Resolve each reference against the pinned revision.
- [x] **04.02** Validate required visual features and approved variations. Reject a variation that removes an identifying feature.
- [x] **04.03** Use vanilla_default for unspecified behavior. Track explicit overrides, duration, interruption and restoration for each supported adjustment.
- [x] **04.04** Keep configured maximum, initial and last observed health separate. Reject unsupported ranges and preserve unknown observations.
- [x] **04.05** Keep accuracy inactive until units, valid range and readback have been established on the target host.
- [x] **04.06** Apply the Part 3 patches at expected revision 1. Preserve the original anchors, advance both edited records to 2 and reject stale reapplication.

## Population reconciliation

- [x] **04.07** Validate every composition row against its owning faction. Reject duplicates, negative or fractional counts and totals inconsistent with the target.
- [x] **04.08** Build a deterministic difference between requested counts and existing eligible records. Allocate IDs only for a genuine shortage.
- [x] **04.09** Keep logical membership independent of live bindings and placement capacity. Explain unplaced, pending, reserved, retiring and unknown states.
- [x] **04.10** Retire surplus members in the documented order. Protect active claims and queue reconciliation when a claim ends.
- [x] **04.11** Handle ownership changes using the new owner's compatible composition. Never silently remap a former member to a new faction.
- [x] **04.12** Retain historical outcomes and missing references through reload. Resolve a missing type through an explicit replacement or report the blocked record.

## Milestone proof

- [x] **04.13** Create six Harbor Regular members, reserve the newest two, lower the target and count to four and retire the newest two unreserved members.
- [x] **04.14** Repeat reconciliation and reload. Verify the same four IDs remain and no new look is drawn.
- [x] **04.15** Change a shared visual preset and verify existing members retain their pinned selection until explicit refresh.
- [x] **04.16** Inject a failed attribute application and verify the member remains uniquely bound with a diagnostic.

## Evidence log

[Clean checkout, milestone results and limitations](../phase04.md) · Implementation `4952a95` passed 977 Luau assertions in each fresh session and 236 runner checks. The sandbox and migration scenarios passed. A deliberately incorrect survivor count produced exit code 1.

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 04.01–04.02, 04.05–04.07 | 4f029e1, Windows x64, VISE Offline Luau 0.1.0 | Both sessions passed 775 Luau assertions. Checked all three revision pins, feature loss and disabled accuracy. Both Harbor revisions advanced together to 2, preserving the anchors. Stale patches, missing references and invalid count totals left the world unchanged. | Run `node tests/run.mjs` · [Profile, patch and composition scenarios](../../tests/phase04.luau) |
| 04.08–04.15 | bc2d90b, same SDK and command | Both runs passed 891 Luau assertions each. Reserved 5 and 6, retired 4 then 3, and reopened 1, 2, 5 and 6 without another draw. Covered delayed claim release, limited slots, owner changes, missing types, preserved death history and selective visual refresh. | [Population through migration scenarios](../../tests/phase04.luau) |
| 04.03–04.04, 04.16 | 29c065a, same offline SDK with fake ownership and attribute adapter | Each session passed 936 Luau assertions. Vanilla issued no writes. A timed adjustment restored the previous activity and respected interruption. Health readback restored 63 instead of initial 115. A failed current-health write retained one binding, reported the confirmed maximum and suspended writes. | [Health, attribute failure and behavior tests](../../tests/phase04.luau) |
