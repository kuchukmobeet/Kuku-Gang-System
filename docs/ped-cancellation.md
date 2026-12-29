# Phase 9 · Cancelling NPC creation

**Verified on 29 December 2026 with the owning script running.** Kuku can withdraw a spawn request from gameplay immediately. VISE can still finish creating the NPC. Kuku keeps the exact request ID, verifies the late arrival and removes only that NPC. It may briefly appear in the world. This test did not measure visibility or prevent the engine from performing the work.

## Why keep polling?

[VISE issue 503](https://github.com/letilav0/VISE/issues/503) describes internal cancellation support. In the 1.2.1 [header](https://github.com/letilav0/VISE/blob/v1.2.1/core/include/vise/tracked_spawn.hpp#L58-L61) the cancel hash is reserved. The [registration table](https://github.com/letilav0/VISE/blob/v1.2.1/core/src/tracked_spawn.cpp#L1138-L1185) exposes create, result and release without the cancel handler. Comparing the 1.2.0 and 1.2.1 tags showed no changes to `core/src/tracked_spawn.cpp`. Only 1.2.0 was tested live.

[Release](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L1107-L1136) clears a pending request ID and marks the slot detached. The [collector](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L318-L350) can then reclaim it while leaving a created entity alive. Kuku therefore avoids the [convenience timeout path](https://github.com/letilav0/VISE/blob/v1.2.0/scripts/lib/vise_helpers.luau#L2022-L2095) for tracked residents. No intentionally abandoned spawn was needed to test this.

## Ownership and capacity

The [experimental adapter](../experiments/tracked_peds.luau) uses the real [placement ledger](../packages/kuku/scripts/lib/placement.luau) and [ownership guard](../packages/kuku/scripts/lib/ownership.luau). The production package still has autonomous spawning and preview disabled.

1. Call `cancel(ticket)` during creation. Repeated calls on that cancelled ticket succeed without resubmitting or releasing. The binding enters `retiring`. It counts against population and spacing limits and cannot run a gameplay callback.
2. Call `drain(ticket)` on subsequent ticks in the original world. State 1 keeps the request open. A terminal state 3 permits retirement after confirmed release. An unknown ID or uncertain release blocks further submissions and holds capacity.
3. On state 2, retain the full handle and verify the resident, session, binding generation, territory owner, model, entity type, script ownership, player and [live generation](ped-lifetime.md). Read the same result again before requesting release. Reserve the handle and generation exclusively for cleanup. Never promote the binding to active.
4. On a later tick recheck the proof, guard, player, vehicle exclusion and native hashes. Issue at most one `DELETE_PED` on the confirmed handle. An exception can mean the write already happened. Never retry it.
5. Require five successive observations on increasing game frames with both entity existence false and the reader reporting `missing`. Ignore repeated frames. A return of the same identity resets the count. A changed identity, unavailable reader, frame regression or exhausted 150-sample confirmation budget holds the slot for reconciliation. A pending creation has no forced release deadline.

## Story mode results

Vodka Continued 1.1.3 Normal, VISE 1.2.0, game 1.0.2.1, KukuGeneration 0.1.0, story autosave. The input plugin was excluded at startup following the earlier launch issue and restored on disk. The test used civilian model `0xFD8BE3600D59CC8B`. Ground targets were A (−2533.76, −5958.14, 4.52) and B (−2538.46, −5956.61, 4.15). Coordinates are requested positions. This was an isolated fixture with sampled ground and loaded navigation, without a route or walkability test.

| Run | Request at target and temporary identity | Pending at cancel | Releases / deletes | Final slots |
| --- | --- | --- | --- | --- |
| Initial single | 1 A `0004:005` | 1 of 1 | 1 / 1 | 0 |
| Initial pair | 2 A `0005:009`, 3 B `002C:007` | 2 of 2 | 2 / 2 | 0 |
| 5b9b8ff single | 4 A `0018:004` | 1 of 1 | 1 / 1 | 0 |
| 5b9b8ff pair | 5 A `0010:009`, 6 B `002B:006` | 2 of 2 | 2 / 2 | 0 |

The second pass included stricter native checks, frame validation and bounded post-delete observation. Every ID returned state 1 immediately before the first cancellation call, accepted repeated cancellation and was still pending at the first drain. Each pair was polled in reverse submission order. Engine completion order is unknown. Every request reached cleanup with a distinct token, passed revalidation, and retired only after five absent frames. Both pair slots remained reserved through deletion, then fell to one and zero. Gameplay callbacks, premature releases, unconfirmed deletes and duplicate bindings observed were all zero.

All four final summaries reported zero placements, outstanding IDs, tickets, guard requests, handles and generation tokens. All four model release calls succeeded. These counters describe Kuku's own resources. They cannot establish engine-wide pool usage or model eviction. VISE logged frame hitches during the session, including a roughly 42 ms warning after the final pair. This was a correctness test without performance attribution.

## Reproduction

1. Run `node tests/run.mjs`. The [failure cases](../tests/phase09.luau) include delayed results, terminal failure, lost ownership, changing identity, player substitution, vehicle entry, missing capabilities, failed release, duplicate frames, reappearance, ambiguous deletion and a missing reader. Offline coverage also drives the assembled single and pair scripts. These injected failures were not forced in the game.
2. Follow the [reader setup](ped-lifetime.md#reproduction) for the exact supported build and a backed-up test save. Check the plugin, story session and script ticks. Keep the player stationary on foot in an open area. Use only one test copy at a time.
3. Outside the watched tree, run `node experiments/cancellation/bundle.mjs single <new-file.luau>`. The [builder](../experiments/cancellation/bundle.mjs) defaults to disarmed. Arm only the disposable copy before placing it under a fresh name in the runner scripts directory. Never edit or reload a pending owner.
4. Require `beforeCancel=1`, both cancellation flags true, `releaseBeforeDrain=0`, and the [test script](../experiments/cancellation/run.luau) reporting cleanup, one deletion per ID, retirement at five absent frames and a final drained summary. An already-ready result cannot prove pending cancellation. A missing precondition or incomplete pair is inconclusive.
5. After a confirmed drain remove that copy. Repeat with `pair` and two distinct tokens. On ambiguity stop further submissions, preserve the diagnostic log and avoid adopting any nearby entity. Remove temporary scripts after the test and the reader after shutdown. Keep armed files out of the installation and repository.

**Remaining 09.17 gate.** A script that disappears cannot finish polling. Test recovery under a surviving owner or a host cleanup facility before attempting an owning-script reload with pending work. Require safe handling of both pending and completed requests across world changes. The earlier observer reload left the owner running. Appearance cancellation in 09.10 requires its own outfit and prop tests.
