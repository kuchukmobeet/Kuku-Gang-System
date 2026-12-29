# Phase 9 · NPC lifetime within a running world

**Verified on 29 December 2026.** A Kuku-owned NPC remained identifiable after its creation request was released. The game then reused its pool slot for another NPC of the same model. The generation changed, and every old-handle check failed during the replacement's observation period. A separate read-only script also recognized an existing NPC after that reader was reloaded.

## What persists

| Identity | Lifetime | Use |
| --- | --- | --- |
| Logical member ID | Kuku world record | Save the character's identity, role and simulation state. Restore from the world checkpoint. |
| Session, member and binding generation | One physical reservation in a world | Invalidate when the resident is replaced, loses eligibility, changes owner or enters a new session. |
| Request ID | Submission through terminal release | Obtain the exact 16-byte result once. Release the request slot. Never rediscover the NPC by distance. |
| Ped handle and pool slot with generation | Current physical incarnation | Read again before every write, together with model, script ownership, player exclusion, existence and the reservation. Never serialize these values. |

An unloaded member can retain its logical identity. Materializing it again requires a new tracked request and fresh proof. There is no evidence that the same game entity survives streaming, a save reload or game restart.

## Why the extra reader is needed

In [VISE v1.2.0](https://github.com/letilav0/VISE/tree/v1.2.0), the [pool implementation](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/entity_pools.cpp#L340-L396) checks slot stability, but the [public snapshot functions](https://github.com/letilav0/VISE/blob/v1.2.0/sdk/include/vise_builtins.hpp#L2200-L2233) only return a count and handles. The creation result also retains its original handle. Neither gives Luau an independent lifetime value. Decorator registration involves a [shared registration lock](https://github.com/letilav0/VISE/blob/v1.2.0/docs/re-shards/graphics-script-tasks-1.0.2.1.md#L173). This test leaves that registry and the NPC's attributes untouched.

The experimental [native reader](../experiments/lifetime/ped_generation.cpp) uses the [VISE host ABI](https://github.com/letilav0/VISE/blob/v1.2.0/sdk/include/vise.h) and the [documented ped pool layout](https://github.com/letilav0/VISE/blob/v1.2.0/core/include/vise/entity_pools.hpp). The addresses and layout are build-specific internals. The plugin expects a compatible ABI 1.11 host, build 1.0.2.1, image size 184995840 and COFF timestamp 0x6AF783D4. It does no scanning, patching or entity mutation.

1. On the game script tick, the [Luau reader](../experiments/lifetime/generation.luau) sends an eight-digit sequence and the full opaque handle in hex through the [VISE event bridge](https://github.com/letilav0/VISE/blob/v1.2.0/docs/abi.md#L82-L88).
2. The plugin resolves that exact handle and checks pool bounds, stride, alignment, occupancy and ped type. It converts the address back to a handle using non-registering mode, checks both directions, then rereads the slot and pool layout. A fault or observed change to the pinned pool layout disables the reader for the session.
3. The reply echoes the request and adds a hex slot and ten-bit generation. Require exactly one matching reply during the call. Reject missing, malformed, late or duplicate evidence. A missing token alone never proves deletion. Confirm disappearance with a separate negative entity-existence check and a stable player.
4. The [guard](../packages/kuku/scripts/lib/ownership.luau) reserves both a handle and a lifetime value per member. The [experimental adapter](../experiments/tracked_peds.luau) pins the player's handle and generation too. Any failed proof on a write quarantines the binding. Recovering the prior value cannot reactivate that ticket.

The token can wrap after 1,024 generation values. The event bus assumes trusted local mods. Sequence matching prevents accidental response mix-ups and does not authenticate other scripts. A token is only one input to proof. Never use a prior token to reclaim a ped after a gap in observation. The package keeps automatic live writes disabled.

## Story mode measurements

Vodka Continued 1.1.3, Normal renderer, VISE 1.2.0, build 1.0.2.1, Windows x64, KukuGeneration 0.1.0. The input DLL was excluded at startup for this run. The player reading remained `0001:001` across 60 ticks. All five tracked peds used `0xFD8BE3600D59CC8B` and returned script ownership and non-player status. The two target points were A (−2558.16, −5935.67, 2.64) and B (−2555.33, −5931.62, 2.72).

| Request | Target | Slot and generation | Checks after request release |
| --- | --- | --- | --- |
| 1 | A | `0027:001` | Stable 90 ticks, deleted, absent 5 ticks |
| 2 | B | `0026:001` | Stable 90 ticks, deleted, absent 5 ticks |
| 3 | A | `0026:002` | Stable 90 ticks, deleted, absent 5 ticks |
| 4 | B | `0027:002` | Stable 90 ticks, deleted, absent 5 ticks |
| 5 | A | `001B:008` | Stable 360 ticks through observer reload, deleted, absent 5 ticks |

The slots swapped locations during reuse. Both old handles were rejected on every tick of the second round. The original 16-byte handles themselves did not recur. Offline tests separately injected an identical handle with a changed generation. The live pair test performed 180 old-handle checks. Five creation slots were released before observation, all three model release calls succeeded, and all five deletions passed the absence test. No unconfirmed write or duplicate binding was observed.

The fifth request's owner retained control. Witness A verified 71 ticks before a file-watcher reload. Witness B independently read the same token for 284 ticks, then observed disappearance. The observer received only a hint and had no mutation path. The owner did not accept a command from it. A [separate test](ped-cancellation.md) verified cancellation with a live owner. **09.17 remains open** for loss of the owning VM, especially while creation is pending. Replacing the observer proves neither handoff nor recovery of the owner.

## Reproduction

Use a test save and the exact target above. Keep the owner loaded until a terminal result. Do not run the test alongside a second copy. The native reader is experimental and is excluded from the shipped package.

1. Run `node tests/run.mjs` from the repository. In an x64 MSVC Developer PowerShell, pass the unmodified LF header directory from [VISE v1.2.0](https://github.com/letilav0/VISE/blob/bfa75e3b29f73e7f7b43ed05271ce52b6970d03d/sdk/include/vise.h) to `./experiments/lifetime/build.ps1 -IncludeDirectory <sdk/include> -OutputDirectory <new-directory>`. The script checks the header digest and runs [synthetic C++ tests](../tests/ped_generation.cpp) before producing KukuGeneration.asi. No binary is stored in Git.
2. With the game closed, stage only that ASI in the runner's plugins directory. Check the bootstrap and plugin load lines. In story mode, use `node experiments/lifetime/bundle.mjs observe <new-path>` outside the watched tree. Copy the output to a fresh script name. Require the same two player samples at ticks 1 and 60. Remove the copy.
3. Generate `pair` with the same command. Only in the disposable copy, change `local armed = false` to true before staging. Each run allows up to three pairs and stops once slot reuse is observed. Require explicit release and five-tick absence for each batch. The final submitted and delete counts are per batch. The retired count is cumulative. Remove the script before the next run.
4. Generate `witness-A`, `witness-B` and `owner`. Stage A, then arm and stage only the owner copy. After A reports tick 60, replace only the witness file with B. Confirm the reader reload, matching token, 360 owner checks and retirement. Never edit the armed owner in place. If proof fails, preserve the evidence, stop the test session and avoid selecting any replacement.
5. Remove only these diagnostic copies. Close the test game and remove the temporary plugin. Reverify on any host, game or layout change.
