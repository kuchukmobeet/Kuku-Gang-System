# Phase 9 · Tequila field checks

[Roadmap](roadmap/09_live.md) · [Earlier background samples](phase09-field.md) · [Test ledger](phase09.md)

The live measurements below came from **30 December 2026**, Windows x64, Tequila Native 1.0.0 (`e5ae11a553eb-20261230034931`), target 1.0.2.1, VISE bundle 1.2.0, core bootstrap 0.7.1. The diagnostic sources are in `ab190a8`. The packaged safeguards and the automated tests were verified offline on 31 December. None of the experimental scripts ships with Kuku.

## 09.02 · Ground and pause

The player was visibly leaning against the waterfront porch railing at **(−2352.713, −5522.367, 7.018)**. [KukuWalk4](../experiments/walk_observe.luau) reported exact ground Z **5.991** and loaded navigation around that point. Querying the same XY at Z **−92.982** returned a miss. The diagnostic recorded the player's Z **7.018** as the fallback. This value must never authorize placement. The observer did not obtain a qualifying pair of moving pedestrian samples. The other candidate anchors below have no traversal proof.

Two Escape cycles tested pause and resume. The first opened the visible pause menu, then returned to gameplay. [KukuPause v2](../experiments/pause_observe.luau) showed no new samples while the menu was visible. [KukuGap1](../experiments/pause_gap.luau) recorded callback timing during the second cycle.

| Observation | Tick | Timer in ms | Callback delta | Timer step | Frame step | Clock / pause flag |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Before pause | 300 | 1,154,013 | 21.6 ms | 22 ms | 1 | false / false |
| First long callback interval | 309 | 1,154,241 | 250 ms | 17 ms | 1 | false / false |
| Gameplay continued | 360 | 1,155,351 | 21.5 ms | 22 ms | 1 | false / false |

The last logged sample stayed at tick 300 across two wall-clock checks five seconds apart. No callback reported a positive pause flag. The discrepancy between 250 ms and 17 ms makes the callback delta unsuitable for conflict catch-up. [Field.sample](../packages/kuku/scripts/lib/field.luau) treats such gaps as unknown, denies placement and credits zero elapsed time. Normal observations use consecutive game timer readings in a known world. A hitch can also cause a long interval. This test does not establish a reliable menu detector. The production host still needs independent confirmation of gameplay.

**Remaining proof** — Verify a second accessible floor with actual movement. Correlate a pause signal independent of the suspended callback with the visible menu and resume before enabling the gameplay clock.

## 09.09–11 · Outfit resources and health

[KukuLook2](../experiments/outfit_observe.luau) read one existing non-player at **(−2462.99, −5644.31, 10.89)**. The observed model was `0xBF7AE364541B5534`, its equipped outfit was `0xBFBDBC96`, and its current and maximum health both read **150**. No actor was claimed, dressed, damaged, healed or assigned a task.

- The first comparison (KukuLook1) reported that list order changed on tick 9. A second run compared counts per item hash to distinguish reordering from substitution.
- KukuLook2 copied 42 items into collection 3080258 and requested the observed model and outfit on tick 1. Both resources were pending on tick 2 and ready on tick 8. **39 positions changed, zero items disappeared and zero were added.** Both release calls returned without an exception. No independent allocation counter confirmed reclamation.
- [KukuRetry1](../experiments/outfit_cancel.luau) observed a pending model outfit request, released it and requested the same pair again. **The handle bytes were identical.** The old job failed the local stale check before any native poll. The retry was ready on tick 9. Two requests and two release calls were recorded. There was no independent late notification for the cancelled job.
- [Wardrobe](../packages/kuku/scripts/lib/wardrobe.luau) now accepts 16-byte request handles and validates collection IDs separately. Only the current job can poll or release resources. The prepared collection's item counts must match after loading. Body-slot verification remains separate. The edited package passed offline tests with reordered duplicates, substitutions, malformed data, reused handles and late cancellation.

**Remaining proof** — Use a confirmed test member to check default appearance, body slots and final outfit after applying. Check refusal, late completion, prop absence, changed health, clamping and activity restoration on that binding. An observed outfit on an ambient ped is not an approved catalog entry.

## 09.12 · Placement without spawning

[KukuSite1](../experiments/placement_observe.luau) used the [packaged placement allocator](../packages/kuku/scripts/lib/placement.luau) with real ground, local navigation, nearby-ped and road queries. It searched eight positions on a four-metre ring. The height tolerance was 0.35 m from the measured porch floor, with 3 m minimum spacing and a 2.5 m exclusion around the player.

| Trial | Requested | Local reservations | Shortfall | Result |
| --- | ---: | ---: | ---: | --- |
| Player position only | 3 | 0 | 3 | Excluded by the safety filter |
| Ring | 3 | 3 | 0 | Three candidates passed |
| First candidate repeated | 3 | 1 | 2 | Spacing rejected the duplicate |

The selected XYZ positions were (−2348.713, −5522.367, 5.991), (−2355.541, −5525.196, 5.991) and (−2352.713, −5526.367, 5.996). All three trials finished with zero dispatches and zero remaining reservations. The test had no creation callback. It cannot establish physical population counts, complete collision clearance or a route around the railing.

A temporary copy survived an interrupted run and executed again at a different startup location. It made zero dispatches. The matching copy was removed. The new trial helper below bounds staging time and checks file identity and contents before removal.

## Reproduction and remaining gate

1. Run `node tests/run.mjs`. The 31 December run passed 2,636 Luau assertions in each of two fresh VMs, 591 runner checks, cold restart, dual-client loss, the temporary-file tests and a 240-tick soak. [Probe fixtures](../tests/probe_field.luau) exercise the actual five scripts with simulated native responses. Only the measurements explicitly identified above came from the game.
2. On a verified test session, check the active log for a matched target and working script ticks. A launcher directory, stale log or running process alone is insufficient. Use `node experiments/field_trial.mjs "<active scripts directory>" pause_gap` for one trial. Open and close the menu while observing the game and log. Other supported names are `walk_observe`, `outfit_observe`, `outfit_cancel` and `placement_observe`. Run only one at a time. The outfit cancellation trial targets the pair observed above.
3. The [helper](../experiments/field_trial.mjs) requires a filesystem supporting hard links. It refuses a pre-existing destination and removes an unchanged copy on timeout, a handled interruption or an error during the wait. Confirm the terminal log and absence of the temporary script. A hard process kill or power loss can bypass cleanup. Check for leftover copies before starting another session.
4. The 30 December [lifetime observer](../experiments/lifetime/observe.luau) stopped with `unavailable after 0`. The running host had Lua watching enabled and native plugin watching disabled. The [pinned reader build](ped-lifetime.md#reproduction) passed synthetic generation, slot reuse, invalidation, ABI and request checks on 31 December. No reader was installed into the running session.
5. In a future isolated session load the reader at startup, verify the same player generation at ticks 1 and 60 and repeat ownership and cleanup on this launcher before any member mutation. Movement, object use, paired interactions, repeated territory visits and conflict return remain open. Keep [two-client loss and story teardown](ped-recovery.md#two-client-loss-and-save-boundaries) separate from Kuku checkpoint recovery.
