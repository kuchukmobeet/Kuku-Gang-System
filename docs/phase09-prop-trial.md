# 09.10 · Single cosmetic prop diagnostic

**09.10 passed in story mode on 2027-01-01.** Windows x64, Tequila Native 1.1.0-rc1, VISE 1.2.0 with core bootstrap 0.7.1, target 1.0.2.1. Both 0.3.0 readers built from `24b1f16` were loaded at startup. The disarmed source assembled at `a3581d0` had SHA-256 `C8F88BD5946E11CFF33FB33D7C759F5FFFE2B18CAB86CBE6BA87C08219807D7C`. Only the temporary trial copy was armed.

## Live evidence

After a normal restart through Tequila, the game reached free roam outside Pearl House Hair Salon. The startup log and loaded module list both contained `KukuGeneration.asi` and `KukuObjectGeneration.asi`. Both readers answered their version checks. The player's lifetime was `0001:001` on samples 1 and 60 at the initial check. The trial then required another 60 advancing frames of stable player identity.

| Check | Observed result |
| --- | --- |
| NPC | One tracked request, ID 2, at (−6317.767, 3282.121, 4.377). Model `0xFD8BE3600D59CC8B`. Lifetime `000B:006` at retirement. |
| Object | GTA accepted `prop_am_camera_action_01a` with hash `0x450F449E3D93F610` as a valid non-ped model. One request, one result release. The adapter required the exact handle and an independent object lifetime. The summary omits the object token value. |
| Attachment | The camera went from owned through attaching to attached. General attachment and attachment to the specific tracked NPC agreed for three distinct frames. One detach returned the same object to owned, unattached state before deletion. |
| Cleanup | One object delete, then the wardrobe reached empty after five distinct frames of negative existence and missing lifetime. Only then did the NPC receive one delete and reach five absence frames. No held prop, binding, request, ticket, handle or identity remained. |

The single trial reported `prop verified` with four guarded operations. The unload callback repeated the same prop counters after the final NPC drain. Only one trial was armed and one prop submitted. Both temporary scripts were removed and the game continued ticking. No nearby-object search or scenario occupancy call ran.

This result covers one action camera at the NPC root on this build. It does not certify bone alignment, clipping, arbitrary models, recovery after a load or gameplay-wide deployment. Cancellation and late arrival of the prop itself were exercised offline. The separate [appearance checks](phase09-members.md) cover live outfit refusal, cancellation and retry. Automatic cosmetic props remain disabled in the shipped package.

## Startup verification

Build both readers with [build.ps1](../experiments/lifetime/build.ps1) using the [pinned header and developer shell](ped-lifetime.md#reproduction). Use a new directory outside any watched tree. Keep both readers at version 0.3.0.

- The [pool tests](../tests/ped_generation.cpp) exercise the two layouts on synthetic data, including slot reuse and invalidation.
- The [startup test](../tests/reader_startup.cpp) loads the actual ASIs in its process, checks the exported entry points, refuses missing callbacks, incompatible ABI and a changed target timestamp, and subscribes both channels. Each responds to its own version probe without reading game memory. Removing the object reader leaves the ped reader responsive. The mock target only supplies metadata.
- A ping confirms channel availability. Only a successful lookup of the exact returned handle can prove a lifetime. The [Luau reader](../experiments/lifetime/generation.luau) rejects missing, duplicate, cross-channel and wrong-version replies.

## Bounded run

Build a **disarmed** copy with `node experiments/cancellation/bundle.mjs prop <new-file>`. The [trial](../experiments/prop_trial.luau) uses the [VISE tracked creation helper contract](https://github.com/letilav0/VISE/blob/v1.2.0/scripts/lib/vise_helpers.luau#L1957-L2017), the SDK body prop example's action camera candidate and the [wardrobe coordinator](phase09-object-gates.md#delayed-prop-creation). Camera availability, placement, native signatures and actual ownership still need live validation. This measures attachment at the NPC root. It makes no claim about bone alignment or clipping.

1. Require both readers, matching native IDs, a valid candidate model, 60 advancing frames with an unchanged player handle and lifetime, and a fresh safe site. Only then request the NPC model.
2. Bind one tracked non-player and submit one camera request. Require two matching terminal reads, an independent object lifetime, correct model, script ownership and unattached state before releasing the request. No world-object list, nearest-object search or scenario occupancy call is used.
3. Recheck before every operation. Issue at most one attach, detach and delete. Cross-check general attachment against attachment to the exact tracked NPC. Require three observed attached frames, subsequent detached state and five independent absence frames. A late cancelled result can be disposed of without attachment. It cannot pass the full trial.
4. Start cancellation at 20 elapsed seconds or 700 trial ticks if still outstanding. Stop the prop phase after 40 seconds or 1,200 trial ticks. The outer callback stops after 2,400 ticks or 60 seconds on its clock, which resets after warmup. Limits apply to advancing callbacks. Unresolved custody keeps the NPC reserved. A timeout is never evidence of deletion.

## Offline baseline and reproduction

`node tests/run.mjs` passed 3,612 assertions per fresh VM and 922 runner checks. [Thirteen scenarios](../tests/prop_trial.luau) exercised the assembled code. The successful path released both requests, detached and removed the prop once, observed five absence frames, retired the NPC and emptied the ledger. Missing, old or duplicate readers, wrong native ID, invalid camera and changed player refused creation. Wrong parent, changed result, recycled lifetime, unknown absence and unresolved timeout prevented unsafe cleanup. The late path disposed of the object without attaching it.

**To repeat**, load both tested ASIs from the active runner's plugins folder at a clean startup in an isolated story session. Verify target and plugin startup in the log. Run only one temporary armed copy after reaching safe free roam. Preserve the owner through cleanup. Stop on uncertainty, retain the evidence and end the isolated session before removing the readers. Never retry by guessing another object. A pass needs the reader confirmation, `prop verified`, one release per request, one attachment and detachment, one deletion per entity, zero held props and a final drained NPC ledger. Remove the temporary diagnostic after completion.
