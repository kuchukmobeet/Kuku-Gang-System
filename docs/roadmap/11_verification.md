# 11. Integration, regression and release evidence

[Milestone tracker](00_tracker.md) · Previous [10 · Editors, previews and diagnostics](10_editors.md) · Final verification

**Outcome**  Demonstrate the autonomous system from a clean world through restart and recovery.

**Dependencies**  Run offline scenarios as soon as their dependencies exist. Complete live checks only after Phase 9.

**Design references**  [Part 1](../../roadmap/1_factions_and_presets.md) · [Part 2](../../roadmap/2_faction_territories.md) · [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [Part 5](../../roadmap/5_modular_event_system.md) · [Part 6](../../roadmap/6_faction_action_ai.md) · [VISE evidence](../VISE_RESEARCH.md)

## End-to-end scenarios

- [x] **11.01** Build a clean Harbor fixture from Parts 1–3. Register the Part 4 profile, Part 5 definition and Part 6 decision profile. Record the final reference graph.
- [x] **11.02** Run the seeded paired activity with zero player triggers. Observe a single selection, receipt, instance, two seat claims, completion and cooldown.
- [x] **11.03** Save during a deferred request, a suspended event and a partial handoff. Compare resumed state with uninterrupted runs at equal world time.
- [x] **11.04** Run the H, A and third-faction scenario with an existing territory conflict. Verify a single conflict clock, one accepted join and at most one ownership transition.
- [x] **11.05** Run overlapping locations at capacity. Verify a reserved member is never double assigned, even when a territory changes owner.
- [x] **11.06** Interrupt a patrol and invalidate its prior route before resume. Verify revalidation, an explained fallback and released resources.

## Fault and performance matrix

- [x] **11.07** Test malformed data, missing definitions, old schema, unknown capability, full store, interrupted migration and cold restart. Document retained versus lost state.
- [x] **11.08** Inject lost and duplicated callbacks, false existence queries and stale generations. Require no unauthorized writes and no silent duplication.
- [x] **11.09** Run sustained offscreen evaluations and repeated transitions. Measure tick time distribution, worst backlog age, checkpoint size, write latency and cleanup counts.
- [x] **11.10** Repeat with additional factions, locations and concurrent events until the first limiting resource is identified. Record hardware, versions and workload.
- [ ] **11.11** Compare measurements with approved limits. Record unresolved performance targets explicitly and leave this check open until thresholds are agreed.

## Live and packaging checks

- [ ] **11.12** Verify a clean installation of the package on the recorded build. Document prerequisites, location, supported capabilities, disable procedure and save backup.
- [ ] **11.13** Repeat the Harbor workflow at verified coordinates with tested models. Confirm visible type recognition, movement and social interaction in game.
- [ ] **11.14** Compare live exit and reentry with an offscreen-only control. Record discrepancies in identity, ownership, timers and apparent continuity.
- [ ] **11.15** Disable and reload with pending resources. Inspect the binding ledger and confirm unrelated NPCs and world objects remain untouched.

## Milestone proof

- [x] **11.16** Link passing evidence for each required phase and list every blocked or deferred capability with affected scenarios.
- [x] **11.17** Review shipped data for unverified sample coordinates, placeholder assets, unrelated files, credentials and local user paths.
- [x] **11.18** Publish a compatibility matrix, known limitations and recovery instructions alongside the tested revision. Distinguish offline validation from playable status.
- [x] **11.19** Verify the candidate from a fresh checkout, rerun the documented suite and record the final commit and remaining issues.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 11.01–10, 11.16–19 | ed55080, clean Windows 11 checkout, VISE Offline | Replay equivalence, conflict ownership, callbacks, 240-tick run and package review passed. Scale reached 954 nodes before the next pair exceeded capacity. Live checks and threshold approval remain open. | [Report and recovery](../phase11.md) |
