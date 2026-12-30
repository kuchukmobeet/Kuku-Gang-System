# Phase 9 · Background observations and offline territory tests

[Roadmap](roadmap/09_live.md) · [Test ledger](phase09.md) · Code revision `97fa190`, 2026-12-30

## Background observations

Windows x64, Tequila Native 1.0.0 (`e5ae11a553eb-20261230034931`), target 1.0.2.1, VISE bundle 1.2.0. The bootstrap log identified core 0.7.1. This launcher and host need their own evidence for gameplay operations previously tested under Vodka.

The temporary [KukuField1 observer](../experiments/field_observe.luau) checked the player handle, read coordinates and queried ground two metres above the reported position. The navmesh query covered four metres on either side horizontally and three vertically. The observer recorded on the first tick, every 120 ticks and whenever either pause flag changed.

| Observer ticks | Samples | Game timer in ms | Player XYZ | Ground Z | Navmesh loaded | Clock paused / pause flag |
| --- | ---: | --- | --- | ---: | --- | --- |
| 1 | 1 | 2,857 | −2614.70, −3311.18, 9.17 | 8.130 | true | false / false |
| 120–1,320 | 11 | 6,184–33,447 | −2352.71, −5522.37, 7.02 | 5.991 | true | false / false |

The position changed between the first two samples. Background execution and an advancing timer alone cannot establish that gameplay is ready. All twelve ground calls returned a hit. **No live miss or fallback was observed.** A miss would report the player's Z as a diagnostic fallback. An unavailable call yields unknown. Neither permits placement. A loaded navmesh alone gives no guarantee that a path exists or that the floor is correct.

The temporary script was removed and its unload message reported `end samples=12`. It issued no controls, streaming requests, spawns or entity writes. No game save was selected for this test.

To finish 09.02, run the observer again in a controlled story session. Stand at a visually confirmed walkable point. Record the visible menu opening and closing against both flags and the timer. Compare ground at a second known floor and verify a safe failed query separately. If callbacks stop during pause, record the gap and leave the pause signal unresolved until independently verified.

## Offline results

Run `node tests/run.mjs` with the repository's VISE Offline Luau 0.1.0 setup. The runner copies [14 field scenarios](../tests/field.luau) into a temporary module to stay within the per-script size limit. It uses the [tracked transport](../experiments/tracked_peds.luau) and [fake game responses](../tests/tracked_fake.luau). The unmodified package loaded. Two fresh VMs each passed 2,559 Luau assertions across the full suite. The runner passed 581 checks, including cold restart, dual-client removal and reload, deterministic replay and a 240-tick soak.

| Check | Cases | Observed in the fixtures |
| --- | --- | --- |
| 09.02 | field-samples | Either pause signal vetoed readiness. A missing world signal, unchanged timer, new session, missing navigation or fallback Z blocked placement readiness. |
| 09.09–10 | outfit-confirm, outfit-cancel, outfit-cleanup, field-close | A default needed no writes. A full outfit required a model match, two readiness polls, preservation of head, skin, hair, body and eyes, and final look readback. Timeout and retry used one ped. Late completion could not apply. Owned resources released once on confirmed cleanup. Missing identity, uncertain cleanup and session loss held work. |
| 09.10 | prop-retire | One detach and one retirement request. Capacity stayed charged until an independent absence report. A changed lifetime blocked further work. |
| 09.11 | attribute-readback | Maximum 150 read back as 140. A separate current-health write read back one below the request. Both suspended further initialization. The previous activity returned on expiry. Ignored restoration reported an error. |
| 09.12 | field-counts | Wrong floor and blocked traversal produced zero submissions. With valid ground the two distinct anchors met spacing. Six requested, two pending, then one present and one quarantined after a duplicate handle. Both reservations remained charged. |
| 09.13 | route-progress, route-blocked | Progress extended the deadline. Arrival on a different floor failed. The route waited one and two seconds, then reversed. A blocked route stopped after the initial attempt and two retries. A replacement combat task survived. |
| 09.14 | object-loss | A wrong object type prevented use. Losing the matching seat ended the task with the configured skip result. Cooldown prevented immediate reuse. The next visit completed. No object mutation was available. |
| 09.15 | social-pair | The pair approached separate slots and waited for both facing observations tied to the current alignment tasks. Combat interrupted one partner. The other stopped and both claims cleared. A refused second approach also released both claims. |
| 09.16 | wander-schedule | Three targets inside 15 metres with varied pauses of 3–12 seconds. The night target moved from six to four in two seconds toward three. Two exits and returns left five orders and five matching stops. |
| 09.18 | field-return | Captured health 63 and position (125, −440, 14). A single retirement and five distinct absence frames freed the original binding. After reopening a Kuku checkpoint, the same member kept its model and cap look. The conflict elapsed time reached 12,000 ms. A fresh physical ticket succeeded, the original failed, and a second allocation returned no duplicate. |

## Live integration still required

- [Field](../packages/kuku/scripts/lib/field.luau) checks a physical binding before and after adapter calls. The adapter must distinguish definite refusal from an uncertain write. The latter quarantines the binding. World readiness and floor checks need independent evidence. No task or handle belongs in a checkpoint.
- [Wardrobe](../packages/kuku/scripts/lib/wardrobe.luau) expects dedicated, owned outfit and collection leases. Preparation and loading may affect only the leased resources. The adapter must independently prove prop ownership. Drain cleanup before retiring the member. If the session changes, never attempt cleanup against the next save.
- [Routines](../packages/kuku/scripts/lib/routines.luau) expects a fresh position, interruption state and exact current task token. A live adapter must confirm facing for the current alignment and compare the task again before stopping it. Authored positions and synthetic tokens cannot prove native pathfinding, object availability or a working social interaction.
- Revalidate the Tequila binding and cleanup path in an isolated session before testing one default-look member, then an outfit, prop and health readback. Verify one site and solo movement before adding a partner. Record the final resource counts for every trial.
- The return test retained a health observation and a desired look. Applying them to a live returning member remains unverified. [Dual-client loss and game save teardown](ped-recovery.md#two-client-loss-and-save-boundaries) still require independent live evidence. Production spawning, preview and autonomous writes remain disabled.
