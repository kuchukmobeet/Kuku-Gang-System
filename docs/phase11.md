# Phase 11 · Offline verification report

**Candidate ed55080** passed from a detached clean checkout on 28 December 2026. Run `node tests/run.mjs` as described in the [README](../README.md). The test covers offline world state and editor callbacks. Live gameplay remains blocked.

## Compatibility

| Environment | Result | Scope |
| --- | --- | --- |
| Windows 11 Pro build 26300, Ryzen 5 7600X, about 15 GiB visible RAM | Tested | Node 24.24.0, Windows x64 VISE Offline Luau 0.1.0 |
| Kuku package 0.1.0 | Passed offline | Unmodified package load, 25 instrumented modules, 1,569 assertions per VM, 471 runner assertions |
| Vodka Continued 1.1.2, installed VISE 0.9.10, target 1.0.2.1 | Unverified in game | Player selection was reached. No fresh VISE probe registration, gameplay clock or menu bridge was confirmed. |
| Other game versions, hosts and operating systems | Untested | Recheck every capability before enabling it. |

## Reference graph and results

The [sample data](../packages/kuku/scripts/lib/samples.luau) is compared against all six design fixtures. Seed 42 and fixture revision `c08e6f11e2c2859e` produce the following relationships.

| Root | References and observed behavior |
| --- | --- |
| custom_harbor | Owns custom_harbor_courtyard. The harbor_regular type links harbor_regular_look and regular_profile. |
| custom_harbor_courtyard | Six eligible residents, two spawn anchors, conversation_corner with two logical seats. |
| balanced_faction revision 1 | Selects routine_activity revision 1. At 120000 ms, schedule fit 0.8 and full availability yield 0.866667. |
| request_0042 | One accepted event_0042 holds members 1 and 2 and seats 1 and 2. Completion at 150000 ms releases both. Cooldown ends at 170000 ms. |
| standard revision 1 | Conflict duration 180–480 seconds, five-second offscreen interval. No automatic ownership transfer. The separate transfer test explicitly allows it and supplies a winner. |

The separate cold restart starts its own sequence at 1. Both banks held a running pair, decision, streams and active conflict. The final file measured 29,167 bytes. The [integration cases](../tests/phase11.luau) compare uninterrupted and resumed states at equal times, reject conflicting assignments during transfer and verify route invalidation. The patrol test explicitly cancels the invalidated instance. Its site's fallback is bounded wander. Automatic tactical replanning is deferred.

## Measured limits

The [soak run](../tests/soak.luau) used a controlled advancing clock, real VISE storage, six residents, one routine policy and a separate conflict with an extended duration. Each measured callback advances one world second. The test covers 240 ticks, 12 return and leave cycles and four retired autonomous requests. It includes the editor tick and transition commands. Invariant checks run outside the timing window.

| Metric | Clean run |
| --- | ---: |
| Median callback | 0.3700 ms |
| 95th percentile | 2.0537 ms |
| Maximum callback | 2.7521 ms |
| Oldest evaluation at service | 1,000 ms |
| Peak sampled checkpoint | 804 nodes |
| Maximum measured storage set call | 0.5302 ms |

Measurements depend on the machine and load. Storage set timing excludes encoding, readback and proof of disk durability. Performance limits await approval. These figures do not predict game frame times.

With six Harbor residents and two concurrent abstract patrols, adding two more faction and territory definitions reached 954 nodes and a conservative size of 16,145 bytes. Adding a third pair exceeded the 1,024-node per-value limit before the 64 KiB package file limit. The extra sites had no residents. This is a specific workload, not a general faction maximum. A large campaign needs a different persistence layout. Unresolved manual receipts and linked conflict records can also consume capacity.

## Package review and recovery

The runner checks the source-only package layout and scans common credential, personal path and native dispatch patterns. The shipped content is the manifest, entry and Luau modules. The Harbor coordinates, skater model, Tideworks and Ember Lane concept models and built-in geometry are offline examples. No verified outfit catalog, game assets or game binaries are included. Experiments and test fixtures stay outside the package.

For offline use place a copy of `packages/kuku` under an isolated host's `packages` directory alongside its `scripts` directory. The test runner creates and removes this layout automatically. Keep live installation disabled pending Phase 9. To disable a manual offline copy, suspend the world, save first if dirty, stop the host and move only the Kuku package outside its discoverable directory. Reopening requires explicit slot selection.

With the host closed, back up the entire `scripts/.data/kuku.json` file before migration or restoring a previous copy. Preserve the current file separately. Restore a known good complete backup with the host closed. Reopen and inspect the selected slot, checkpoint number and claims. A damaged newer bank can fall back to a valid older one. The intervening edits are lost. An interrupted migration retains the original bank when the enclosing file survives. Unknown newer schemas are refused. A missing or unreadable whole file cannot be repaired by alternating banks inside it. In-session readback does not guarantee a cold restart. See [checkpoint evidence](phase05.md).

## Evidence by phase

- [01 harness](phase01.md), [02 factions](phase02.md), [03 territories](phase03.md), [04 population](phase04.md) and [05 recovery](phase05.md) establish the records and failure behavior.
- [06 conflict transitions](roadmap/06_conflicts.md), [07 modular events](roadmap/07_events.md) and [08 action AI](phase08.md) cover single-clock handoffs, reservation integrity, selection and replay.
- [09 live ledger](phase09.md) records the missing ownership guarantee, probe results and next experiments. Live model streaming, position, pause, paths, tasks, props, outfit and health readback, appearance continuity and cleanup remain unverified.
- [10 editors](phase10.md) covers offline authoring, timeout, retry, save, replay and inspection. Live map labels, usage, verified clothing and attribute controls remain open.
- [11 tracker](roadmap/11_verification.md) keeps performance approval, clean game installation, visible Harbor interaction, live reentry and live shutdown open. The shipped decision example is a routine. Other event types are abstract test scenarios. Combat balance and automatic save association remain undecided.
