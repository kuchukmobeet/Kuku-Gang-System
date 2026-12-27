# 01. Project foundation and test harness

[Milestone tracker](00_tracker.md) · Next [02 · Factions, model catalogs and saved looks](02_factions.md)

**Outcome**  Run a repeatable world update without a running game.

**Dependencies**  Start here. Use the existing repository, six source examples and research notes.

**Design references**  [Part 1](../../roadmap/1_factions_and_presets.md) · [Part 2](../../roadmap/2_faction_territories.md) · [Part 3](../../roadmap/3_npc_and_ai_type_presets.md) · [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [Part 5](../../roadmap/5_modular_event_system.md) · [Part 6](../../roadmap/6_faction_action_ai.md) · [VISE evidence](../VISE_RESEARCH.md)

## Package and boundaries

- [x] **01.01** Inventory the local SDK, installed bundle and target build separately. Record paths relative to the package and identify version mismatches.
- [x] **01.02** Create a VISE package manifest, one entry script and separate modules for records, world updates, host calls and UI. Verify the loader resolves each module exactly once per session.
- [x] **01.03** Expose host capabilities independently for storage, time, coordinates, spawning, appearance, tasks and UI. An unavailable feature must have a reason.
- [x] **01.04** Route editor commands through a bounded tick queue. Confirm a menu callback can read an immutable view without calling a native.
- [x] **01.05** Guard host errors at the adapter boundary. Cause one failed call and verify the following tick still runs with a diagnostic.

## World updates

- [x] **01.06** Define worldId, session ID, monotonic worldRevision, per-record revision, binding generation and ID counters. Document which changes increment each value.
- [x] **01.07** Stage related changes on a copy. Validate references and expected revisions before applying the entire update without yielding.
- [x] **01.08** Publish ordered facts after commit. Have a subscriber fail and prove authoritative state remains readable.
- [x] **01.09** Implement a monotonic millisecond clock with fractional carry. Feed zero, negative, invalid and fractional deltas and check there is no backwards motion.
- [x] **01.10** Expose a deterministic source of IDs, time and separate random streams. Record the generator version and serializable state for each stream.

## Test runner

- [x] **01.11** Extract one JSON block from each source part. Fail on missing blocks, parse errors or duplicate root IDs. Treat Part 3 as patches.
- [x] **01.12** Build fake adapters for delayed callbacks, failed storage, unknown observations, resource slots and cancellation. Record every attempted native write.
- [x] **01.13** Provide one documented command for offline tests and a nonzero exit on failure. Run from a clean checkout with game APIs absent.
- [x] **01.14** Capture the fixture revision, seed, scenario, expected and observed state in failure output. Exclude user paths and credentials.

## Milestone proof

- [x] **01.15** Replay an identical input sequence twice and compare normalized snapshots, facts and random state.
- [x] **01.16** Submit two changes against the same revision. Observe one commit, one stale rejection and no partial mutation.
- [x] **01.17** Attach the test command, results and package tree to the milestone record.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 01.01 | 7f3e921, Windows x64 | Compared the target, ABI declarations and both plugin hashes. Target labels match and plugin binaries differ. | [Inventory and reproduction](../phase01.md) |
| 01.02–01.05 | 4c99507, VISE Offline Luau 0.1.0 | Five modules initialized once each per session. Missing capabilities reported reasons. The frozen menu made zero native calls. A full queue rejected item 17 and drained four. A failed playing probe logged a diagnostic and the following tick advanced 250 ms. | [Package and adapter tests](../../tests/suite.luau) |
| 01.06–01.10 | 4c99507, same host | Verified identity, generation and revision changes, rollback and ordered post-commit delivery despite a subscriber failure. Invalid steps preserved carry. Two valid fractions made 1 ms. Restored generator state matched the next known value. | [Contract and evidence](../phase01.md) |
| 01.11–01.12 | 4c99507, Node 24.24.0 and offline VISE | Extracted nine roots, applied two patches and rejected five invalid inputs. Fake storage failure, unknown observation and cancelled slot reuse preserved both attempted writes in the log. | [Fixtures](../../tests/fixtures.mjs) · [Fake host](../../tests/fake.luau) |
| 01.13–01.14 | 4c99507, clean Windows x64 checkout | Command passed with game APIs absent. A deliberate 251 vs 250 mismatch returned exit 1 with fixture, seed, scenario and values only. | [Runner](../../tests/run.mjs) · [Negative control](../phase01.md) |
| 01.15–01.17 | 4c99507, two fresh offline sessions | All three replay comparisons matched. One competing batch committed and the other failed stale without mutation. Recorded command, output and package tree. | [Milestone record](../phase01.md) |
