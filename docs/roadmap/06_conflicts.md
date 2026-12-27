# 06. Persistent conflicts and streaming transitions

[Milestone tracker](00_tracker.md) · Previous [05 · World slots, checkpoints and recovery](05_checkpoints.md) · Next [07 · Modular events and resource reservations](07_events.md)

**Outcome**  Transfer progression between live and offscreen modes exactly once.

**Dependencies**  Phases 1–5. Use a fake adapter for live observations until Phase 9 passes.

**Design references**  [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [VISE evidence](../VISE_RESEARCH.md)

## Conflict records

- [ ] **06.01** Create a conflict with world, territory, participant IDs, profile revision, duration, phase, cursor and generation. Enforce the configured concurrency cap.
- [ ] **06.02** Separate mode from phase. Define live, capturing, offscreen, restoring and resolved transitions with a single permitted producer in each.
- [ ] **06.03** Cache timestamped observations while live. Distinguish confirmed changes from unavailable reads and keep the last known value.
- [ ] **06.04** Capture at the sustained exit cutoff. Freeze progression, settle pending work, invalidate old operations and commit the new cursor with the handoff.
- [ ] **06.05** Simulate an unexpected despawn before capture. Verify missing existence alone never records a loss or resets health.

## Offscreen progression

- [ ] **06.06** Schedule due conflicts by next due time then stable ID. Consume a bounded number of intervals and preserve backlog.
- [ ] **06.07** Choose a duration once from the pinned profile. Exercise the Part 4 test thresholds at 75% and 100% with a deterministic fixture.
- [ ] **06.08** Handle disabled progression, pause, invalid time and closed-game intervals without catch-up for excluded time.
- [ ] **06.09** Accept a validated abstract result once. Test retaining ownership and permitted transfer, rejecting stale territory revisions and ineligible participants.
- [ ] **06.10** Record a single resolution key, result and any owner change in one update. Reconcile composition and release event claims through Phase 7.

## Restoration

- [ ] **06.11** Record a return cutoff, drain outstanding intervals through it and account for a partial final interval. Skip restoration if resolution occurs first.
- [ ] **06.12** Restore confirmed members in bounded batches. Prefer a validated saved placement, then a compatible anchor. Explain missing capacity or unavailable assets.
- [ ] **06.13** Switch the entire conflict to live after the first confirmed binding and activation recheck. Keep unplaced members pending on the same clock.
- [ ] **06.14** Test departure during restoration, return during capture, failed restore timeout, late completion and a repeated terminal callback.

## Milestone proof

- [ ] **06.15** Start at 120000 ms, request return at 137000 and process two 5000 ms intervals. Reload at 130000 and verify exactly 7000 ms remain.
- [ ] **06.16** Complete restoration at 140000. Check the three-second pause contributes zero and repeated return consumes no additional progress.
- [ ] **06.17** Run two distant conflicts and one local conflict. Show separate cursors, bounded backlog and one logical record per member.
- [ ] **06.18** Record the distinction between test timing and gameplay outcomes. Leave unapproved outcome tuning open in the decision register.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| Pending | — | — | — |
