# Phase 9 · Recovery after the NPC creator disappears

**09.17 passed in story mode on 29 December 2026.** A separate Luau script finished six tracked creations after the issuing script reloaded, was removed or stopped ticking. Recovery here means safely retiring the original NPC and freeing its reservation. A replacement script never gained control of the old NPC.

## What VISE retains

- The runner holds the [tracked spawn table](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/core_dll.cpp#L9358-L9365) and [collects pending tasks on the script thread](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/core_dll.cpp#L6436-L6449). A Luau script retains its local ticket only while that VM exists.
- [Issue 503](https://github.com/letilav0/VISE/issues/503) led to internal [owner cancellation and adoption](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L674-L705). The [runner initialization](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/core_dll.cpp#L3136-L3156) leaves the owner callback unset. The [fallback owner ID is zero](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L79-L82), which cannot identify a Luau VM. Neither function is in the [public registration table](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L1155-L1185). Kuku does not assume engine ownership transfers between scripts.
- The [Luau watcher](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/plugin.cpp#L9290-L9325) initializes the replacement, unloads the old script, destroys it and activates its successor. [Old exports are removed](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/plugin.cpp#L1692-L1712). A name can be reused, so a successful lookup alone cannot prove continuity.
- [Tick errors stop a handler](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/plugin.cpp#L8524-L8546) even while its exports remain callable. [Unload callbacks](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/plugin.cpp#L8754-L8806) have different native access at shutdown, and disk-backed storage can already be frozen at reload. [Hot state](https://github.com/letilav0/VISE/blob/v1.2.0/sdk/luau/vise.d.luau#L7832-L7841) covers cooperative edits only. None of these paths alone covers a stopped tick.
- Source comparison with 1.2.1 found no change in tracked spawn handling. The Luau plugin change concerned directory detection. The live evidence applies to 1.2.0 only.

## Tested design

1. A [supervisor](../experiments/recovery/supervisor.luau) owns the model lease, placement, ledger, player identity and world session before any request leaves. Each isolated run allows one ticket. Both scripts have a run-specific export prefix.
2. The [issuing script](../experiments/recovery/owner.luau) asks the supervisor to start. The supervisor reserves the slot, validates the site and synchronously calls the issuer's one-use export. The issuing VM executes `VISE::_CREATE_PED_TRACKED`. The [synchronous return](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/plugin.cpp#L7586-L7645) lets the supervisor record the exact ID before acknowledging the request. There is no public command to adopt a handle or delete a supplied target.
3. The supervisor polls the issuer's local request ID and tick counter. A missing export, a different ID or a regressing counter ends the lease. Twelve unchanged observations catch a stopped tick. The 1,200-tick diagnostic cutoff is a fallback and cannot count as proof of owner loss.
4. For a pending ID, keep polling after loss. For a held ready result, compare the exact handle and independently read generation with the first observation. For an active binding, retain its existing guard entries and skip a second host release. All three paths revoke gameplay access and use the [verified cleanup protocol](ped-cancellation.md#ownership-and-capacity). Failed proof holds capacity. Never substitute a nearby NPC.
5. The [replacement](../experiments/recovery/replacement.luau) deliberately offers the same heartbeat name with no inherited ID and attempts another start. A completed or in-flight reservation cannot be opened again. Export names coordinate cooperative scripts. They provide no authentication against other mods.

## Story mode results

Vodka Continued 1.1.3, VISE 1.2.0, game 1.0.2.1, KukuGeneration 0.1.0, recovery code e5704ed. All six requests used model `0xFD8BE3600D59CC8B` at ground target (−2558.16, −5935.67, 2.29) in one loaded story autosave. The initial session ended before any request was logged. On relaunch the same autosave loaded through the Load menu. The input plugin was temporarily excluded during startup and restored. No recovery was attempted across the game restarts.

| ID | Trigger and owner tick | First observation after loss | Verified token |
| --- | --- | --- | --- |
| 1 | Controlled submission in the old VM's reload callback at 119 | Replaced, state 1 pending | `0004:005` |
| 2 | Submitted at 4, ready at 10, reload at 144 | Replaced, state 2 held | `0035:002` |
| 3 | Submitted at 5, active at 11, removed at 152 | Export gone, request already released | `0036:002` |
| 4 | Deliberate tick exception immediately after submission at 4 | Beat stayed at 4 for 12 checks, state 2 held | `0010:008` |
| 5 | Submitted at 5, ready at 11, reload at 16 | Replaced, state 2 held | `0013:004` |
| 6 | Normal tick submission at 14, reload at 16 | Replaced, state 1 pending | `0036:005` |

All six were pending at registration. Only 1 and 6 establish pending recovery **after** replacement. Request 5 completed before the watcher activated its replacement, so it counts as a second ready case. Request 4 logged the expected handler failure and drained before the failed script was removed. All four replacement attempts reported no acceptance. Slot 0036 reappeared with a different generation.

**Final ledger.** Six releases, six single-target deletes, five separate absent frames per NPC, six successful model release calls and zero gameplay callbacks. Each run finished with zero placements, request IDs, tickets, guard entries, handles and identity tokens. No unconfirmed writes or duplicate bindings were observed. This ledger covers the test subjects. Model eviction and engine-wide pool totals were not measured.

## Reproduction

1. Run `node tests/run.mjs` and follow the [generation reader setup](ped-lifetime.md#reproduction). Use a backed-up story save. Verify a stable player, live script ticks and supported build. Keep the player stationary on foot, with one diagnostic run at a time.
2. Outside watched folders run `node experiments/recovery/bundle.mjs <role> <mode> <run> <new-file>` for roles `owner`, `supervisor` and `replacement`. Use a unique 8–24 character lowercase alphanumeric run label shared by that set. Only arm the temporary owner and supervisor copies. Stage both under fresh names. Leave the supervisor intact until final drain.
3. For `pending`, wait for the owner to tick and the supervisor to report waiting. Replace the owner file with the replacement. Submission in the reload callback is fault injection for this mode only. For `timed`, replace the owner file immediately when the original logs loading. The [watcher polls every 250 ms](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/directory_watch.cpp#L24-L30) and [waits for a stable scan](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/directory_watch.cpp#L426-L455). Tick 14 targets this interval at 30 Hz. Timing varies. Require a logged post-replacement state 1 before counting either case.
4. For `ready`, replace after `ready-held`. For `active`, remove the temporary owner after `active`. For `stopped`, the test deliberately raises an error in the owner. Leave it loaded through heartbeat detection and cleanup. Check request ID, token continuity, loss reason and final counters.
5. Remove the disposable scripts after confirmed retirement. On uncertainty stop new requests, retain evidence and avoid blind cleanup. Close the game and remove the temporary reader. Reverify on any relevant build change.

## Production boundary

The [offline suite](../tests/phase09.luau) also rejects changed worlds, resident generations, models, ownership, returned handles and live identities. No actual save switch occurred while a request was pending. This design requires the supervisor to survive and receive a valid ID. Failure between native dispatch and ID registration, loss of both VMs, host teardown and world transitions require independent handling. Keep autonomous creation and previews disabled. Never write live IDs or handles into a save or assume a replacement script has authority. Event reentry remains a separate 09.18 test.

## Two-client loss and save boundaries

**Offline evidence only.** On 30 December 2026, revision `96345c2` passed on Windows x64 with Node 24.24.0 and VISE Offline 0.1.0. Run `node tests/run.mjs` from the repository root. Two fresh sessions each passed 2,348 Luau assertions. The runner passed 541 checks including the cold restart, watcher and soak tests. No game installation or running game is needed.

### Who can finish a request

In this experiment the [keeper](../experiments/recovery/keeper.luau) is a separate VM that reserves, issues and tracks one creation. The issuer and supervisor roles each expose a heartbeat. They never receive a native request number or a handle. The keeper claims each heartbeat once before dispatch. Loss of either client revokes gameplay. A replacement starts unclaimed, and a stopped heartbeat expires after twelve unchanged samples. A 60-second diagnostic deadline is recorded separately from client loss.

The [watcher harness](../tests/keeper_watch.mjs) starts three scripts and waits for the offline host to acknowledge the initial state. It changes both client files before advancing the next tick. The exports, unload notifications and VM replacements run in VISE. [Game responses](../tests/tracked_fake.luau) are simulated.

| Exercise | Observed result |
| --- | --- |
| Remove both files while pending | Both exports disappeared. The simulated result arrived only after cancellation. One release and one confirmed retirement followed. |
| Replace both files after binding | Both new clients reported unclaimed. Cleanup used the existing identity and never released the request a second time. |
| Both runs | One submission, no gameplay writes, no second submission and empty placement, request, handle and identity ledgers. |
| Missing client, stalled ticks, lost ownership or player continuity | The [in-process tests](../tests/phase09.luau) refused preflight, drained after the heartbeat grace period or retained uncertain capacity as appropriate. |

The keeper must survive. Losing every VM, including the keeper, leaves no proven authority to resume a request. A new run must never search by model, adopt a matching numeric ID or infer teardown from missing exports.

### Crossing a Kuku checkpoint

[Slots](../packages/kuku/scripts/lib/slots.luau) now changes an in-memory marker on suspension. A resume between consecutive ticks cannot restore the old marker. [Tracked requests](../experiments/tracked_peds.luau) permanently reject the old association after a mismatch. An independent confirmation of teardown for the original session can then discard local bookkeeping without touching an entity. The marker stays outside serialized state.

Tests cover pending, held, active, cancelling, retiring and deletion-confirmation states. Another test interrupts submission, result lookup, release or a gameplay write. The checkpoint test reopens the same Kuku world, reuses a member ID, numeric request ID and simulated handle, and verifies that only the new ticket can control the new NPC. The [transition guard](phase09-transition.md) requires independent evidence for both entities and outstanding tasks. Tests use a synthetic provider. A boolean confirmation alone is rejected.

### Next live check

Generate separate diagnostic files with `node experiments/recovery/bundle.mjs <role> dual <run> <new-file>` for roles `issuer`, `supervisor` and `keeper`. Use one fresh lowercase alphanumeric run label of 8–24 characters. The keeper is disarmed by default. The clients alone cannot dispatch a creation.

Use the [isolated test prerequisites](ped-lifetime.md#reproduction) only in a dedicated session. Verify the generation reader on the exact host first. Let both clients tick before the keeper starts. Record the first loss observation and the final ledger. A deadline or a result already active at loss cannot count as pending recovery. Do not switch story saves during this experiment. The diagnostic checks player continuity but cannot reliably distinguish all story loads. A Kuku slot change alone does not certify GTA teardown, full VM loss or 09.18 event reentry.
