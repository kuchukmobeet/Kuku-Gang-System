# 09.14 · Solo activity at an existing object

Revision `ef68bfb`, Windows x64, VISE Offline 0.1.0, 2027-01-01. The scheduler and reservation tests passed with a synthetic chair. **No live fixture is approved.** This run left the game, installed scripts and story saves alone.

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

## Remaining live check

Obtain a documented map placement with model, origin, heading, approach, interaction point and scenario. Verify a reliable single-target observer and NPC task adapter on the target build before issuing any task. In an isolated session, compare the object and occupancy before, during and after one owned member's use. Withdraw only local availability and observe the fallback and released reservations. Leave 09.14 open until that record exists.
