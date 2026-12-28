# 05. World slots, checkpoints and recovery

[Milestone tracker](00_tracker.md) · Previous [04 · Member types, attributes and population reconciliation](04_members.md) · Next [06 · Persistent conflicts and streaming transitions](06_conflicts.md)

**Outcome**  Recover the last valid world after interrupted writes, reloads and slot changes.

**Dependencies**  Phases 1–4. Extend the same checkpoint as later phases add records.

**Design references**  [Part 4](../../roadmap/4_persistent_faction_conflicts.md) · [VISE evidence](../VISE_RESEARCH.md)

## Storage contract

- [x] **05.01** Define an explicit world selector. Assign immutable world IDs and display the active slot. Suspend updates during uncertain game-save association.
- [x] **05.02** Serialize definitions, pinned revisions, logical members, current territory owners, counters, clock remainder and random streams. Exclude handles, requests to native APIs and closures.
- [x] **05.03** Reserve schema fields for conflict cursors, event claims and receipts, faction commitments and pending decisions. Version migrations independently of checkpoint sequence.
- [x] **05.04** Implement storage validation for dense arrays, string-keyed maps, finite values, empty tables, omitted optional fields and unsupported values.
- [x] **05.05** Preflight both banks, other package keys and all slots against the documented limits. Test depth 8 versus 9, 1024 versus 1025 nodes and the 64 KiB default file cap.

## Checkpoint and recovery

- [x] **05.06** Build a complete candidate value for the inactive bank. Write once during normal ticks with a protected call and require a true result.
- [x] **05.07** Read back and compare the candidate before advancing the last accepted sequence. Preserve dirty state and the other bank on failure.
- [x] **05.08** Load both banks independently. Choose the highest valid sequence, report fallback and refuse conflicting equal sequences or unsupported newer schemas.
- [x] **05.09** Migrate a copy of a prior schema and verify reference integrity before replacing any bank. Preserve the original if migration fails.
- [x] **05.10** On reload create a fresh session, invalidate old callbacks, reconcile logical claims and block uncertain physical replacements.
- [x] **05.11** Coalesce writes on meaningful changes. Measure serialized size and write latency under repeated activity. Stop admitting growth before either bank can no longer fit.
- [x] **05.12** Expose recovery for absent or unreadable storage. Require explicit new-world creation and explain both banks share one file.

## Milestone proof

- [x] **05.13** Test thrown errors, false returns, malformed data, an interrupted write, a stale bank and memory-only success. Document which cases permit recovery.
- [x] **05.14** Switch between identically named worlds with distinct IDs. Confirm clocks, members and pending changes never merge.
- [x] **05.15** Cold-start the selected host after two bank rotations. Compare recovered revisions and record actual storage limits, timing and any differences from tagged source.
- [x] **05.16** After Phases 6–8 repeat the test with active events, reservations, random streams and decisions in both banks.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 05.02–05.05 | 38d484e, Windows x64, VISE Offline Luau 0.1.0 | Both sessions passed 1,034 assertions each. Restored the Harbor members, clock carry and claims. Checked depth, nodes, map and array shape, unsupported values, key budget and the two-bank file budget. | Run `node tests/run.mjs` · [Storage tests](../../tests/phase05.luau) |
| 05.01, 05.06–05.10, 05.12–05.13 | e577e51, same offline command and SDK | Both sessions passed 1,101 Luau assertions. Verified suspension, false and thrown writes, readback mismatch, fallback, equal-sequence conflicts, migration and a fresh session with restored claims and physical replacement blocked. | [Slot tests](../../tests/phase05.luau) |
| 05.11, 05.14–05.15 | 13694be, clean Windows checkout, Node 24 and VISE Offline Luau 0.1.0 | 1,114 Luau assertions per VM and 243 runner checks. Three real writes rotated A/B/A. A new process recovered sequence 3, revision 5, six IDs, two claims and clock carry. Both banks occupied 19,999 bytes. | [Recovery and measurements](../phase05.md) |
| 05.16 | 5c937b5, clean Windows VISE Offline | Separate processes recovered two active banks at 807 and 809 nodes. The file was 29,167 bytes. | [Cold test](../../tests/cold.mjs) |
