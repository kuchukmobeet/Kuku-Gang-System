# 10. Editors, previews and diagnostics

[Milestone tracker](00_tracker.md) · Previous [09 · VISE capability verification and live territories](09_live.md) · Next [11 · Integration, regression and release evidence](11_verification.md)

**Outcome**  A player can build and inspect an autonomous world through the editors.

**Dependencies**  Build draft screens alongside each data phase. Live preview depends on Phase 9.

**Design references**  [Part 1](../../roadmap/1_factions_and_presets.md) · [Part 2](../../roadmap/2_faction_territories.md) · [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [Part 5](../../roadmap/5_modular_event_system.md) · [Part 6](../../roadmap/6_faction_action_ai.md) · [VISE evidence](../VISE_RESEARCH.md)

## Shared editing workflow

- [x] **10.01** List included and custom records separately. Provide create, duplicate, rename, edit, save, cancel, reset and referenced-delete flows.
- [x] **10.02** Edit a draft against a base revision. Detect stale saves, show affected references and retain input on rejection or storage failure.
- [x] **10.03** Show inline validation, units, unsupported fields, inherited values and a summary of changes before refreshing existing members.
- [x] **10.04** Send mutations to the tick queue. Test rapid repeated save, cancel during preview, reopening a draft and reload with an outstanding command.

## Factions and members

- [x] **10.05** Build faction identity, model and look pool controls. Preview normalized weights and disable zero-total pools.
- [ ] **10.06** Filter outfits by model and verification status. Show required features, variation choices, default fallback and desired versus applied look.
- [x] **10.07** Link reusable NPC and AI presets to named member types. Display affected factions and territories before editing a shared preset.
- [ ] **10.08** Show supported attributes, vanilla defaults, override duration and readback errors. Preserve unavailable values without applying them.

## Territories

- [ ] **10.09** Support creation from player or selected coordinates. Preview boundaries, height, activation distances and owner with a map label.
- [x] **10.10** Place, move, rotate, duplicate and remove anchors, routes and spots. Display capacity, headings, approach points and occupancy.
- [ ] **10.11** Edit member counts, time profiles, pauses, movement styles and social partner requirements. Report target, cap, anchor shortage and global usage together.
  - [x] Offline. Edit population bounds, overnight profile, pauses, movement and partner requirement. Check current and peak shortages and round-trip the draft through storage.
  - [x] Offline. Report pending, active, retiring, uncertain and dispatched slots. Keep previews separate and invalidate the readout on world changes.
  - [ ] Compare editor usage with actual game dispatch and retirement on a shared ledger.
- [x] **10.12** Isolate preview resources from the saved world. Exit during a pending request and check the session generation, reservations and cleanup.

## Conflicts, events and decisions

- [x] **10.13** Expose conflict eligibility, progression, time and ownership options. Show effective profile revision, mode, cursor, participants and recovery status.
- [x] **10.14** Preview an event graph with input and claim errors. Inspect parent links, current step, reason for waiting, pending effects and terminal result.
- [x] **10.15** Edit decision preferences, curves, variation and commitments. Replay a recorded snapshot with the seed and display the ranked options.
- [x] **10.16** Provide a world inspector with storage usage, dirty state, clock, backlog, blocked capabilities and the last failed operation.

## Milestone proof

- [x] **10.17** From a fresh slot duplicate Harbor, create a custom typed roster and location, attach an activity and decision profile, then save and reopen.
- [x] **10.18** Trigger a validation failure and a preview timeout. Verify the user can correct the same draft and no unrelated entity changes.
- [x] **10.19** Demonstrate an accepted event, an explained deferral and a completed event using only editor and diagnostic screens.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 10.01–05, 07, 10, 12–19 | 37b5b36, clean Windows VISE Offline | 1,521 assertions per VM. Menu-driven Harbor restore, receipt diagnostics, replay, editing, failed admission and isolated logical preview timeout passed. Verified outfits, attribute readback, map labels and live usage remain open. | [Walkthrough and limitations](../phase10.md) |
| 10.11 prerequisites | 3d11888, 2027-01-01, Windows x64 VISE Offline 0.1.0 | Two VMs × 3,639 assertions and 928 runner checks. Capacity, schedule and simulated dispatch passed. | [Territory editor evidence](../phase10.md#territory-capacity-and-schedules) |
