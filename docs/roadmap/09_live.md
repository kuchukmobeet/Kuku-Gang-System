# 09. VISE capability verification and live territories

[Milestone tracker](00_tracker.md) · Previous [08 · Faction action AI and autonomous world loop](08_decisions.md) · Next [10 · Editors, previews and diagnostics](10_editors.md)

**Outcome**  Verify live ownership, appearance, movement and cleanup on the actual target host.

**Progress**  18 of 19 checks passed for the documented scope. See [existing object and fallback](../phase09-fixtures.md#live-evidence), [live camera attachment and cleanup](../phase09-prop-trial.md#live-evidence), [live field notes](../phase09-members.md) and [independent main-menu detection](../phase09-pause.md). Autonomous spawning and editor previews remain disabled.

**Dependencies**  Start capability research after Phase 1. Integrate with Phases 2–7 after offline tests.

**Design references**  [Part 1](../../roadmap/1_factions_and_presets.md) · [Part 2](../../roadmap/2_faction_territories.md) · [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [Part 5](../../roadmap/5_modular_event_system.md) · [VISE evidence](../VISE_RESEARCH.md)

## Capability evidence

- [x] **09.01** Record host, game and script versions, test location, capability, result and date for every live test. Reset affected verification on build changes.
- [x] **09.02** Verify read-only player position, pause, ground and navigation queries at known walkable points. Record exact versus fallback ground values.
  - [x] Confirm actual walking on a second site with two moving samples, exact floor and loaded navigation.
  - [x] Verify a pause signal that remains observable while the game stops calling scripts. The main-list reader stayed visible for over 20 seconds and recorded resume independently.
  - [x] Tequila Native. Confirm a terrain miss below the porch and distinguish the fallback height from the exact floor.
  - [x] Tequila Native. Observe a visible pause and resume and compare callback time with the game timer across a second pause.
  - [x] Offline. Withhold placement and elapsed time on a long callback gap, then resume from a fresh game timer sample.
  - [x] Tequila Native. Record player position, both pause flags, timer, exact ground and local navmesh availability in a background session.
  - [x] Offline. Reject missing world readiness, mixed sessions, stopped time, pause flags, missed terrain and unverified navigation.
- [x] **09.03** Verify a model can stream and release without spawning. Capture explicit rejection, missing capability and timeout separately.
- [x] **09.04** Inspect the actual creation path for a definitive handle or correlated completion token before any mutation. Document where correlation is established.
- [x] **09.05** Test ambient same-model arrivals, missing player ID, handle reuse, duplicate callbacks and stale generations with a fake adapter first.
- [x] **09.06** Keep autonomous creation and live preview disabled if correlation is unproven. The retained stream probe cannot certify ownership.

## Binding and presentation

- [x] **09.07** Reserve a physical slot before creation. Free definite pre-queue failures and quarantine uncertain arrivals until confirmed retirement or teardown.
- [x] **09.08** Validate member, request, model, session, generation and non-player identity before writing. Enforce one binding in each direction.
  - [x] Verify a fresh lifetime reading after the creation request is released.
  - [x] Replace same-model peds, observe actual pool slot reuse and reject both old handles.
  - [x] Reload a read-only observer while the original owner remains active. Confirm the same NPC and its eventual disappearance.
  - [x] Reject a synthetic identical handle with a different generation and deny a duplicate lifetime binding.
- [x] **09.09** Verify a default look and a model-owned whole outfit on a confirmed test member. Poll requests, preserve body items and release collections on all exit paths.
  - [x] Reapply the same model-owned outfit to a tracked member. Match its ID and all 37 items before and after resource release. Other outfit substitutions remain unverified.
  - [x] Tequila Native. Copy an observed model outfit into an isolated collection, poll both resources and compare all 42 item hashes before and after loading.
  - [x] Offline. Accept reordered clothing, reject a changed item count or identity and keep the independent body checks.
  - [x] Offline. Confirm a default and a model-specific outfit, check all five body slots and release owned resources on success, refusal and cancellation.
- [x] **09.10** Test refusal, late completion and cancellation. Retry appearance on the same binding. Verify cosmetic props detach and leave no owned objects behind.
  - [x] Observe a refused preset call. Discard late readiness with zero writes and apply a fresh request on the original binding.
  - [x] Verify the object reader on synthetic slot reuse and reject duplicate owners. Require five independent frames of absence after deletion in offline tests.
  - [x] Offline. Cancel before and during asynchronous attachment, drain a late result once and require later parent and detachment observations.
  - [x] Offline. Reject duplicate requests, reused tokens, foreign parents and an identity or world change during disposal. Keep ambiguous reservations charged.
  - [x] Prove a cosmetic object's exact lifetime, attachment, detachment and disappearance independently of the NPC.
  - [x] Tequila Native. Load both 0.3.0 readers, verify one tracked action camera on three frames, detach it and confirm five absence frames before retiring the NPC.
  - [x] Offline. Load both compiled 0.3.0 ASIs in an isolated host, reject incompatible startup and verify separate replies and shutdown.
  - [x] Offline. Exercise the assembled single-prop trial from reader checks through cleanup, including wrong parent, late cancellation and refusal to delete on unknown identity.
  - [x] Tequila Native. Cancel a pending outfit request and retry the same model and outfit. Reject the old poll token even when the handle is reused.
  - [x] Offline. Deny late completions, retry on the same binding, verify prop retirement by absence and hold unresolved resources.
- [x] **09.11** Read back supported health settings and record clamping. Verify vanilla behavior resumes after optional adjustments expire.
  - [x] Verify current health and the maximum side effect twice. Observe a finite native activity return to baseline on its own.
  - [x] Tequila Native. Read both current and maximum health on an existing non-player without changing either value.
  - [x] Offline. Compare requested and observed maximum and current health, suspend on clamping and verify activity restoration by readback.

## Living territory

- [x] **09.12** Test one verified location with multiple anchors, spacing, correct floor and a blocked placement. Record requested, pending, present and quarantined counts.
  - [x] Confirm two grounded members 4.948 m apart, with two requests outstanding at submission and zero quarantines.
  - [x] Tequila Native. Run the packaged allocator without spawning. Reject the occupied player position and duplicate anchor, reserve three spaced candidates and release all reservations.
  - [x] Offline. Reject a wrong floor and blocked traversal, allocate two spaced anchors and count pending, confirmed and quarantined bindings.
- [x] **09.13** Observe a bounded wander and authored route using actual progress and dwell. Exercise blocked paths, interrupted tasks and retry exhaustion.
  - [x] Observe a six-metre wander, two route legs and both pauses. Interrupt a moving member and exhaust two retries on a player-occupied destination without dispatching into it.
  - [x] Offline. Exercise stop, loop and reverse endpoints. Keep an exhausted route stopped until a fresh visit.
  - [x] Offline. Check observed progress, vertical separation, dwell, route reversal, bounded wander, combat interruption and finite retries.
- [x] **09.14** Verify a solo activity against an existing object. Remove availability and observe the declared fallback without modifying the object.
  - [x] Resolve the fixture lookup and two scenario observation names on Tequila without enumerating or changing objects.
  - [x] Identify one known fixture by authored location and model. Matched the Starlet Motel bin from two sides with a single targeted line each. Keep enumeration disabled.
  - [x] Offline. Validate an authored single seat, reserve its exact lifetime and point, reject aliases and check occupancy again before use.
  - [x] Offline. Start the timer on matching NPC and point observations. Withdraw local availability, preserve a replacement combat task and select an independent solo fallback.
  - [x] Offline. Reopen a checkpoint made during use and require fresh fixture evidence before another reservation.
  - [x] Verify a single-target occupancy reader and point-use adapter for the [authored bin point](../phase09-fixtures.md#live-evidence). Both flagged engine scenario-point calls remain disabled.
  - [x] Offline. Use an available independent activity after losing an object with a solo fallback. Reconsider newly available seats after wandering.
  - [x] Offline. Match an existing seat by type, perform a solo activity, lose the seat and apply the declared skip fallback.
- [x] **09.15** Verify two members reserve distinct positions, approach, face each other, perform a supported social activity and release slots on interruption.
  - [x] Verify mutual facing, overlapping dance scenarios, observed interruption and two released reservations.
  - [x] Offline. Run a pair as one job. Recheck both positions before starting either performance and release both reservations on failure.
  - [x] Offline. Reserve distinct slots, wait for both approaches and fresh facing confirmation, then release both slots on interruption or partial refusal.
- [x] **09.16** Test schedule changes and repeated entry and exit. Observe varied pauses and active movement, with no continuous task reissue.
  - [x] Use a tracked walker as the boundary observer. Measure two visits, two exits and a game-clock profile change with three movement orders.
  - [x] Offline. Select supported activities by weight without consuming world random streams. Rotate a one-job budget and respect fixed population composition.
  - [x] Offline. Yield to active conflicts, cancel unsupported tasks and discard local work after a territory edit or session suspension.
  - [x] Offline. Vary wander pauses, adjust the night target gradually and retire tasks on two exits without continuous reissue.

## Milestone proof

- [x] **09.17** Record zero unconfirmed writes, zero duplicate bindings and the final resource ledger after cancellation, reload and normal cleanup.
  - [x] Cancel a confirmed pending request twice. Retain the placement and request until a terminal result, with zero gameplay callbacks.
  - [x] Cancel two simultaneous same-model creations. Poll in reverse order and confirm distinct cleanup identities.
  - [x] Revalidate each late arrival, issue one delete and confirm absence across five distinct game frames. Verify empty reservation, request and identity ledgers.
  - [x] Recover pending and completed requests across loss or reload of the owning script while a separate supervisor stays in the same world. Confirm cleanup without transferring stale authority.
    - [x] Replace the script that called the creation native. Observe state 1 after reload, reject replay and retire the late arrival.
    - [x] Repeat pending recovery with a normal tick submission before file replacement takes effect. Confirm state 1 after the old VM leaves.
    - [x] Hold a ready result across owner reload, match the original handle and generation, and release only once.
    - [x] Remove the owner after binding and host release. Revalidate the active identity and retire it without a second release.
    - [x] Stop the issuing tick immediately after registration. Detect a stalled heartbeat and drain the result without an unload notification.
- [ ] **09.18** Leave and return during an active test event. Compare identities, appearance, observed state and elapsed time with the checkpoint.
  - [x] Offline. Confirm the restored look and floor, restore observed health once and resume the same event at the saved elapsed time.
  - [x] Offline. Reject a late binding after timeout or another return attempt. Keep capacity until verified retirement and prevent stale observations.
  - [x] Offline. Stop restoration on a clamped health readback or departure during a write.
  - [x] Offline. Capture a tracked member in an active conflict, retire the original binding and compare identity, non-default look, last observation and elapsed time after reopening the checkpoint.
  - [x] Offline prerequisite. Remove both client scripts during a pending request and reload both after binding. Require an independent surviving keeper and verify one retirement using simulated game calls.
  - [x] Offline prerequisite. Suspend and resume between ticks, reopen a Kuku checkpoint, reuse the same request number and deny stale access.
  - [x] Offline. Seal all six tracked request states on lost continuity. Require a distinct ready world and evidence covering both old entities and outstanding tasks. Reject stale evidence across successive loads.
  - [x] Offline. Hold the original reservations on a shared ledger, dirty checkpoint, storage loss, wrong story, interrupted write or second transition during recovery.
  - [x] Offline. Recover a checkpointed active fight through the director, wait for fresh territory entry, compare the full floor position, model, look and elapsed time and restore health exactly once.
  - [x] Offline. Check that recovery preserves the running event and claims in a disposable two-bank store and leaves its bytes unchanged across restart.
  - [x] Repeat the two-client loss checks with a confirmed NPC in an isolated story session. Record the state at the first tick after both clients leave.
  - [ ] Repeat with an outstanding creation at the first loss tick. The live dual trials both started loss after binding.
  - [ ] Establish an independent game save transition and teardown signal before testing physical recovery across a story load.
  - [x] Compare four startup logs and check VISE save-generation behavior. Repeated reads can share a generation, so it cannot authorize teardown.
- [x] **09.19** Record unsupported features as blocked with reproduction steps. A fake adapter pass cannot complete a live checkbox.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 09.01, 09.04–09.08, 09.19 | 4361905, Windows Offline and installed scripts | Ownership guard and quarantine passed under fake evidence. The installed director has no proven correlation. 09.02–03 and 09.09–18 remain blocked. | [Live ledger and reproduction](../phase09.md) |
| 09.04–09.08 follow-up | 850a2d0, clean Windows Offline, VISE 1.2.0 source and installed files | Tracked task correlation identified. Simulated reverse completion, cancellation, host loss and reuse passed. No live checks promoted. | [Protocol and outstanding gates](../tracked-peds.md) |
| 09.02–03, 09.04–08 | 2026-12-28, Vodka Normal and VISE 1.2.0, target 1.0.2.1 | All ten names resolved in story mode. Exact ground and navigation queries succeeded. The original skater model failed validation. Offline tests exercised guard and streaming failures in two VMs. | [Session ledger](../phase09.md) and [ownership check](../tracked-peds.md#controlled-ownership-check) |
| 09.02–03, 09.04–08, 09.17 | bab8d15 and 69be1cd, Vodka Normal, VISE 1.2.0, build 1.0.2.1 | Live no-spawn streaming and release passed. Single and same-model pair ownership and immediate cleanup passed. Pause transition, lifetime reuse, cancellation and reload remain open. | [Live results and offline failure cases](../phase09.md#tracked-creation-in-story-mode) |
| 09.08, partial 09.17 | 03c6c1f, 2026-12-29, Vodka 1.1.3 Normal, VISE 1.2.0, game 1.0.2.1 | Two slots changed generation on replacement. Observer reload preserved identity. Five confirmed deletions, no outstanding requests. The owner stayed loaded. | [Lifetime evidence and reproduction](../ped-lifetime.md) |
| 09.07–08, partial 09.17 | 5b9b8ff, 2026-12-29, Vodka 1.1.3 Normal, VISE 1.2.0, game 1.0.2.1 | Single and concurrent pending cancellation passed twice. Six releases, six confirmed retirements, zero gameplay callbacks and empty final ledgers. The owner stayed loaded. | [Cancellation evidence and reproduction](../ped-cancellation.md) |
| 09.17 | e5704ed, 2026-12-29, Vodka 1.1.3, VISE 1.2.0, game 1.0.2.1 | Six supervised recoveries, including two pending at replacement. Four replay attempts denied. Six releases, six verified retirements, no gameplay callbacks, duplicate bindings or residual ledger entries. Same world and surviving supervisor only. | [Results, limits and reproduction](../ped-recovery.md) |
| 09.17 follow-up and 09.18 prerequisites | 96345c2, 2026-12-30, Windows x64, VISE Offline 0.1.0 | Both clients removed or replaced through the VISE watcher. Simulated retirement and Kuku checkpoint reentry passed. No live game or save tested. | [Keeper trials](../ped-recovery.md#two-client-loss-and-save-boundaries) |
| 09.02 partial | 97fa190, 2026-12-30, Tequila Native 1.0.0, VISE 1.2.0, target 1.0.2.1 | Twelve read-only samples. Both flags stayed false. Exact ground and navmesh availability observed. Pause transitions and walkability remain open. | [Background observations](../phase09-field.md#background-observations) |
| 09.02, 09.09–16, 09.18 prerequisites | 97fa190, 2026-12-30, Windows x64, VISE Offline 0.1.0 | Fourteen new scenarios. Two fresh VMs passed 2,559 assertions each and the runner passed 581 checks. No live capability enabled. | [Offline results and remaining checks](../phase09-field.md#offline-results) |
| 09.02, 09.09–12 partial | ab190a8, 2026-12-30, Tequila Native 1.0.0, VISE 1.2.0, target 1.0.2.1 | Visible menu and callback gap, ground miss, outfit reorder, reused request handle, health reads and dry placement. No member mutations. | [Field results and remaining proof](../phase09-tequila.md) |
| 09.02, 09.09–12 regression | ab190a8, 2026-12-31, Windows x64, VISE Offline 0.1.0 | Two runs of 2,636 assertions and 591 runner checks. Lifetime reader compiled and passed synthetic checks. | [Reproduction and gate](../phase09-tequila.md#reproduction-and-remaining-gate) |
| 09.13–16, 09.18 prerequisites | 15ff9da, 2026-12-31, Windows x64, VISE Offline 0.1.0 | Scheduled jobs, interruptions, fallback, route endings and checkpoint return passed. Two VMs × 2,816 assertions and 617 runner checks. | [Scheduler and return evidence](../phase09-daily.md) |
| 09.02, 09.08–16, 09.18 prerequisites | 49ec4be, 2026-12-31, Tequila Native 1.1.0-rc1, VISE 1.2.0, target 1.0.2.1 | 15 member retirements and two live dual-client retirements. Object survey crashed after cleanup. Pause, cosmetic objects, object use and event return remain open. | [Live evidence, crash and reproduction](../phase09-members.md) |
| 09.09–13, 09.16, 09.18 | 49ec4be, 2026-12-31, Windows x64, VISE Offline 0.1.0 | Two VMs × 2,831 assertions and 653 runner checks, including nine disarmed member bundles. | [Guard changes](../phase09-members.md#offline-regression) |
| 09.02 | 7e368a6, 2026-12-31, Tequila Native 1.1.0-rc1, target 1.0.2.1 | One main pause cycle confirmed externally. Both readers agreed on resume. Native synthetic tests and two VMs × 2,852 assertions passed. The HUD bridge still needs live integration. | [Evidence and limits](../phase09-pause.md) |
| 09.10, 09.14, 09.18 prerequisites | db4c682, 2026-12-31, Tequila Native 1.1.0-rc1 and Windows x64 Offline | 15 names resolved, both synthetic lifetime tests passed and two VMs × 2,886 assertions passed. Actual attachment, existing-object fallback and story reentry remain open. | [Object and save evidence](../phase09-object-gates.md) |
| 09.18 prerequisites | 52d25d3, 2027-01-01, Windows x64, VISE Offline 0.1.0 | Recovered a fight using synthetic world and retirement observations. Two VMs × 3,151 assertions and 738 runner checks. Live teardown proof remains open. | [Recovery protocol and results](../phase09-transition.md) |
| 09.14 prerequisites | ef68bfb, 2027-01-01, Windows x64, VISE Offline 0.1.0 | Synthetic chair and activity readback, fallback, interruption and checkpoint. Two VMs × 3,324 assertions and 772 runner checks. No live object calls. | [Fixture evidence](../phase09-fixtures.md) |
| 09.10 prerequisites | 0cf48f5, 2027-01-01, Windows x64, VISE Offline 0.1.0 | 17 delayed prop scenarios. Two VMs × 3,507 assertions and 810 runner checks. No live object calls. | [Prop evidence](../phase09-object-gates.md#delayed-prop-creation) |
| 09.10 prerequisites | 24b1f16, 2027-01-01, Windows x64 MSVC and VISE Offline 0.1.0 | Dual ASI startup and 13 simulated trial scenarios passed. Two VMs × 3,612 assertions and 922 runner checks. Running game untouched. | [Startup and bounded trial](../phase09-prop-trial.md) |
| 09.10 | a3581d0, 2027-01-01, Tequila Native 1.1.0-rc1, VISE 1.2.0, target 1.0.2.1 | Both readers loaded. One camera attached to the intended NPC, detached and deleted. Five absence frames per entity, zero outstanding reservations. | [Live evidence](../phase09-prop-trial.md#live-evidence) |
| 09.14 | 1f4646c, 2027-01-01, Tequila Native 1.1.0-rc1, VISE 1.2.0, target 1.0.2.1 | Matched the existing bin, confirmed lean for 41 frames, withdrew the slot and observed guard 1.711 m away. Same free bin after cleanup. Two VMs × 3,744 assertions and 934 runner checks. | [Live evidence and limits](../phase09-fixtures.md#live-evidence) |
