# 01. Project foundation and test harness

[Milestone tracker](00_tracker.md) · Next [02 · Factions, model catalogs and saved looks](02_factions.md)

**Outcome**  Run a repeatable world update without a running game.

**Dependencies**  Start here. Use the existing repository, six source examples and research notes.

**Design references**  [Part 1](../../roadmap/1_factions_and_presets.md) · [Part 2](../../roadmap/2_faction_territories.md) · [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [Part 5](../../roadmap/5_modular_event_system.md) · [Part 6](../../roadmap/6_faction_action_ai.md) · [VISE evidence](../VISE_RESEARCH.md)

## Package and boundaries

- [ ] **01.01** Inventory the local SDK, installed bundle and target build separately. Record paths relative to the package and identify version mismatches.
- [ ] **01.02** Create a VISE package manifest, one entry script and separate modules for records, world updates, host calls and UI. Verify the loader resolves each module exactly once per session.
- [ ] **01.03** Expose host capabilities independently for storage, time, coordinates, spawning, appearance, tasks and UI. An unavailable feature must have a reason.
- [ ] **01.04** Route editor commands through a bounded tick queue. Confirm a menu callback can read an immutable view without calling a native.
- [ ] **01.05** Guard host errors at the adapter boundary. Cause one failed call and verify the following tick still runs with a diagnostic.

## World updates

- [ ] **01.06** Define worldId, session ID, monotonic worldRevision, per-record revision, binding generation and ID counters. Document which changes increment each value.
- [ ] **01.07** Stage related changes on a copy. Validate references and expected revisions before applying the entire update without yielding.
- [ ] **01.08** Publish ordered facts after commit. Have a subscriber fail and prove authoritative state remains readable.
- [ ] **01.09** Implement a monotonic millisecond clock with fractional carry. Feed zero, negative, invalid and fractional deltas and check there is no backwards motion.
- [ ] **01.10** Expose a deterministic source of IDs, time and separate random streams. Record the generator version and serializable state for each stream.

## Test runner

- [ ] **01.11** Extract one JSON block from each source part. Fail on missing blocks, parse errors or duplicate root IDs. Treat Part 3 as patches.
- [ ] **01.12** Build fake adapters for delayed callbacks, failed storage, unknown observations, resource slots and cancellation. Record every attempted native write.
- [ ] **01.13** Provide one documented command for offline tests and a nonzero exit on failure. Run from a clean checkout with game APIs absent.
- [ ] **01.14** Capture the fixture revision, seed, scenario, expected and observed state in failure output. Exclude user paths and credentials.

## Milestone proof

- [ ] **01.15** Replay an identical input sequence twice and compare normalized snapshots, facts and random state.
- [ ] **01.16** Submit two changes against the same revision. Observe one commit, one stale rejection and no partial mutation.
- [ ] **01.17** Attach the test command, results and package tree to the milestone record.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| Pending | — | — | — |
