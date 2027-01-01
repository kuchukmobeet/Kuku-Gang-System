# 09.14 · Solo activity at an existing object

**09.14 passed for one authored use point at Starlet Motel.** The story-mode diagnostic verified a tracked member leaning on an existing bin, losing local availability and guarding a separate point. The packaged mod still has no live permission. The earlier synthetic chair remains offline only.

## Where the search stopped

- The [SDK scenario helper](https://github.com/letilav0/VISE/blob/v1.2.0/scripts/lib/npc_director.luau#L397-L424) starts an in-place activity. It does not identify a piece of furniture or prove interaction with it. The [body prop helper](https://github.com/letilav0/VISE/blob/v1.2.0/scripts/lib/body_prop.luau#L601-L619) includes a closest-object lookup. Proximity alone is ambiguous.
- The VISE examples and [interior notes](https://github.com/letilav0/VISE/blob/v1.2.0/docs/re-deep/interiors-props-timecycles-1.0.2.1.md) reviewed did not supply a seat model with a fixed world transform and corresponding usable point. The installed Vice Turfs chair definitions describe furniture that mod places relative to its sites. Treating those as permanent map objects could interfere with the other mod. The local map and prop data examined were packaged, with no loose placement record verified.
- In [VISE 1.2.0 declarations](https://github.com/letilav0/VISE/blob/v1.2.0/sdk/luau/vise.d.luau#L5875-L5885), the occupant getter has a critical handle or output mismatch warning. The [point-use call](https://github.com/letilav0/VISE/blob/v1.2.0/sdk/luau/vise.d.luau#L5764) also has an argument warning. No such call was attempted. The earlier [object survey crash](phase09-members.md#cleanup-and-0914-incident) rules out using that survey as a substitute.

## What the scheduler now checks

The [territory configuration](../roadmap/2_faction_territories.md#objects-and-decorations) can opt an existing object into the strict single-seat path. The test identifiers are deliberately fictional. Existing type-only examples remain useful for logical scheduling and cannot establish live use.

1. Supply fresh single-object evidence through `Daily:tick` in `input.objects[id]`. The [validator](../packages/kuku/scripts/lib/fixtures.luau) checks world identity, advancing frame, unique match, existing object, active point, expected type, model, scenario, lifetime and point ID. Unknown occupancy fails. The object origin and point must each match their own target within 0.15 m horizontally and vertically. The object heading tolerance is five degrees with wraparound. These are provisional offline thresholds.
2. [Reserve](../packages/kuku/scripts/lib/activities.luau) the aligned slot, object ID, physical identity and scenario point within this territory. Aliases cannot acquire the same identity or point. Loss or replacement releases the local claim. Each new visit requires fresh evidence.
3. [Approach and align](../packages/kuku/scripts/lib/routines.luau) with the existing NPC task controller. Read the fixture again through the adapter's `fixture` callback. Only `useFixture` may issue this NPC activity. The adapter must recheck the same free point at dispatch and refuse a changed binding. A missing adapter cannot fall back to issuing a generic animation.
4. Require the point's occupant to be the current ticket. Independently verify the NPC's task, object lifetime, point, scenario and matching frame through `sense.interaction`. Allow up to eight seconds of gameplay for startup. Start the configured duration only on agreement. Loss of confirmation interrupts the activity.
5. Remove the local observation to withdraw availability. Release reservations even with a zero job budget and stop only the original NPC task if still current. A `solo` fallback can select an independent activity or movement. A `skip` ends the attempt. No fixture is spawned, claimed by a game script, moved or deleted by this code.

## Verification

Run `node tests/run.mjs`. Two fresh VMs passed 3,324 assertions each. The runner passed 772 checks. [Authoring tests](../tests/phase03.luau) reject missing fields, saved identity, decorations and invalid slots. [Scheduler tests](../tests/daily.luau) cover the following outcomes.

| Exercise | Result |
| --- | --- |
| Approach, take seat, wait | Two seconds of task acknowledgement and another second of occupancy alone counted for zero activity time. Four seconds of confirmed use completed once. |
| Withdraw during confirmed use | Stopped the member's activity, freed all keys and selected independent corner watch. Combat replacing the task was left alone. |
| Stale or missing evidence | Blocked wrong model, heading, floor, point, epoch, duplicate reservation, occupied seat, stale frame, late startup, changed lifetime and missing adapter. |
| Checkpoint during use | Recovered the authored model and scenario. No previous occupancy or permission to use the object survived. |

## Live evidence

2027-01-01, Windows x64, Tequila Native 1.1.0-rc1, target 1.0.2.1, VISE 1.2.0, both Kuku lifetime readers 0.3.0. The player was on foot about 24 m away. Other mods were running. Kuku ran only one diagnostic at a time.

| Measured fixture | Value |
| --- | --- |
| Starlet Motel office bin | `0xD4CD0B6F41C4BED4`, origin `(-5343.712, 3505.884, 65.816)`, heading 3.659 radians |
| Lid sample | `(-5343.712, 3505.884, 66.868)`, 1.052 m above origin |
| Front slot | 0.68 m forward from the bin, ground Z 65.835, facing 0.5174 radians |
| Approach and guard point | `(-5342.474, 3503.712, 65.790)` |
| Vanilla tasks | [VISE scenario catalog](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/vise-menu/src/scenario_catalog.hpp) entries `lean_railing_front` (0xE947F606) and `stand_guard_unarmed` (0xAD5C9085) |

### Identification and occupancy

1. A railing hit map geometry but yielded no separate object. Rejected. Projecting known coordinates into the camera view identified a visible bin. Single lines from the side, front and above independently returned the same model, transform and object lifetime. No object pool enumeration or closest-object search.
2. The [bounded trial](../experiments/fixture_trial.luau) repeats only the vertical lid segment with mask 16. It requires a completed hit, valid object, matching model and generation, origin within 2 cm horizontally and vertically, and heading within 0.02 radians. It checks the same handle through use and repeats the line after NPC retirement. Identity stays in memory for this run.
3. Check ground, navigation, road exclusion and `GET_CLOSEST_PED` at torso height. Require an empty 1.2 m slot and 2.5 m approach before creation. Check the slot again inside the guarded dispatch. Accept occupancy during use only when the returned handle equals the owned member. A pedestrian near the bin later blocked creation with zero requests.
4. Use the [reservation code](../packages/kuku/scripts/lib/activities.luau) and [fixture comparisons](../packages/kuku/scripts/lib/fixtures.luau) on a Kuku spatial point. Only the tracked member receives `TASK_START_SCENARIO_AT_POSITION`. Verify the exact hash, active pose, facing, height, horizontal error and matching occupant on the same frame. Resolve the named hand bones using the [VISE rig helper conventions](https://github.com/letilav0/VISE/blob/v1.2.0/scripts/lib/body_rig.luau). Require a hand within 20 cm horizontally and 8 cm vertically of the measured lid center for one continuous second, at least five frames.
5. Withdraw the sample locally, check that every claim and key cleared, and recheck the current member and lean before stopping it. For the declared `solo` fallback, walk back to the approach. Require an empty slot before starting the guard scenario in place. Observe guard and absence of lean for a second. Delete only the owned member through the existing retirement path.

### Results and limits

Request 47 reached the slot within 0.001 m. Its hand passed the lid check for 44 frames over 1.012 s with at most 0.035 m vertical error. All four reservation keys cleared. Guard held 1.002 s, 1.694 m from the slot and 0.129 m from its destination. One creation, one release, one NPC deletion and five absence frames left zero slots, requests, tickets, handles or lifetime claims. The same bin was present, unchanged and free. No game object was claimed, moved, created or deleted by the fixture adapter.

Rummaging failed to establish contact. The exact hash became true during approach, before the pose. An early diagnostic logging error also ended in a clean drain. A single fallback task and a later generic standing scenario timed out. Explicit departure followed by unarmed guard passed. A repeat with the original combined eight-second budget missed confirmation. Revision `1f4646c` allows eight seconds to start the pose, then enough time to finish its one-second hold, with a 9.5 s hard cutoff.

On revision `1f4646c`, request 51 showed both scenario flags without verified hand alignment and drained without credit. Request 52 confirmed the pose after 6.383 s. The hand stayed within 0.008 m vertically for 41 frames over 1.008 s. The member vacated the point and held guard for 1.008 s at 1.711 m from it. Both attempts retired the member after five absence frames and found the same free bin. Temporary scripts were removed.

This test establishes spatial use for this model and location. Hand measurements show alignment only. The game did not report a physics contact event. Nearest-ped readback cannot prove exclusive engine ownership or report hidden reservations. Both flagged scenario-point natives stay disabled. Do not generalize this result to chairs, other bins, crowded scenes or arbitrary user-authored fixtures.

### Reproduction

Run `node tests/run.mjs`. Revision `1f4646c` passed 3,744 assertions in each of two fresh VMs and 934 runner checks. The [15 diagnostic cases](../tests/fixture_trial.luau) exercise the actual bundled callback, including incorrect lid, slot takeover during dispatch, delayed pose, wrong facing, absent reach, replacement, obstructed fallback and failed guard. The earlier synthetic chair results above are from `ef68bfb`.

Generate a disarmed copy with `node experiments/cancellation/bundle.mjs fixture <new-file>`. Use only a disposable test copy in a stable story session with both readers, a clear approach and the player on foot 5–32 m away. A blocked attempt ends without retry. Require the confirmed pose, withdrawn keys, confirmed watch, unchanged free bin and drained terminal counters together. Remove the test copy after the terminal result.
