# 06. Persistent conflicts and streaming transitions

[Milestone tracker](00_tracker.md) · Previous [05 · World slots, checkpoints and recovery](05_checkpoints.md) · Next [07 · Modular events and resource reservations](07_events.md)

**Outcome**  Transfer progression between live and offscreen modes exactly once.

**Dependencies**  Phases 1–5. Use a fake adapter for live observations until Phase 9 passes.

**Design references**  [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [VISE evidence](../VISE_RESEARCH.md)

## Conflict records

- [x] **06.01** Create a conflict with world, territory, participant IDs, profile revision, duration, phase, cursor and generation. Enforce the configured concurrency cap.
- [x] **06.02** Separate mode from phase. Define live, capturing, offscreen, restoring and resolved transitions with a single permitted producer in each.
- [x] **06.03** Cache timestamped observations while live. Distinguish confirmed changes from unavailable reads and keep the last known value.
- [x] **06.04** Capture at the sustained exit cutoff. Freeze progression, settle pending work, invalidate old operations and commit the new cursor with the handoff.
- [x] **06.05** Simulate an unexpected despawn before capture. Verify missing existence alone never records a loss or resets health.

## Offscreen progression

- [x] **06.06** Schedule due conflicts by next due time then stable ID. Consume a bounded number of intervals and preserve backlog.
- [x] **06.07** Choose a duration once from the pinned profile. Exercise the Part 4 test thresholds at 75% and 100% with a deterministic fixture.
- [x] **06.08** Handle disabled progression, pause, invalid time and closed-game intervals without catch-up for excluded time.
- [x] **06.09** Accept a validated abstract result once. Test retaining ownership and permitted transfer, rejecting stale territory revisions and ineligible participants.
- [x] **06.10** Record a single resolution key, result and any owner change in one update. Reconcile composition and release event claims through Phase 7.

## Restoration

- [x] **06.11** Record a return cutoff, drain outstanding intervals through it and account for a partial final interval. Skip restoration if resolution occurs first.
- [x] **06.12** Restore confirmed members in bounded batches. Prefer a validated saved placement, then a compatible anchor. Explain missing capacity or unavailable assets.
- [x] **06.13** Switch the entire conflict to live after the first confirmed binding and activation recheck. Keep unplaced members pending on the same clock.
- [x] **06.14** Test departure during restoration, return during capture, failed restore timeout, late completion and a repeated terminal callback.

## Milestone proof

- [x] **06.15** Start at 120000 ms, request return at 137000 and process two 5000 ms intervals. Reload at 130000 and verify exactly 7000 ms remain.
- [x] **06.16** Complete restoration at 140000. Check the three-second pause contributes zero and repeated return consumes no additional progress.
- [x] **06.17** Run two distant conflicts and one local conflict. Show separate cursors, bounded backlog and one logical record per member.
- [x] **06.18** Record the distinction between test timing and gameplay outcomes. Leave unapproved outcome tuning open in the decision register.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 06.01–06.09, 06.11–06.18 | 2b48677, clean Windows checkout with VISE Offline Luau 0.1.0 | Each session passed 1,184 Luau assertions. At the 137,000 ms cutoff two intervals advanced from 120,000 to 130,000. A checkpoint reload added 7,000 ms and a partial restore at 140,000 added zero. Tested scheduling, missing observations, terminal absorption, interruption and timeout. The 75% and 100% thresholds test accounting only. Gameplay outcome tuning remains open in the tracker. | Run `node tests/run.mjs` · [Conflict tests](../../tests/phase06.luau) |
| 06.10 | 8eb610f, clean Windows VISE Offline | A single resolution update ends the linked event and releases member and commitment. | [Linked scenario](../../tests/phase07.luau) |
