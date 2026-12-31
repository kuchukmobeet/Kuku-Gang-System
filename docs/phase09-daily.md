# Phase 9 · Scheduling resident activities and returning to a conflict

[Phase 9 checklist](roadmap/09_live.md) · [Field tests](phase09-field.md) · [Live evidence](phase09-tequila.md)

**Verified offline on 31 December 2026** at revision `15ff9da`, Windows x64, VISE Offline Luau 0.1.0. Run `node tests/run.mjs` from the repository root. Two fresh VMs each passed 2,816 Luau assertions. The runner passed 617 checks, including a cold restart, dual-client loss, diagnostic cleanup and the 240-tick soak. The new cases use synthetic observations and the tracked transport. No changes to GTA or its launcher were required.

## 09.13–16 · Resident activities

[Daily](../packages/kuku/scripts/lib/daily.luau) schedules [routines](../packages/kuku/scripts/lib/routines.luau) for an existing territory. It does not create NPCs. The caller supplies a confirmed gameplay state, player position, time, supported tasks and current object observations. Omitting an object removes its availability. One scheduler owns one compiled territory revision for one physical session.

- Use world time for cooldowns, waiting and retries. A repeated tick at the same world time issues no work. Fixed composition keeps its configured headcount even when a time window specifies a different target.
- Only active, eligible, unclaimed residents can start. Skip previews, members in unresolved conflicts and actors already occupied by other tasks. The rotating order prevents a small budget from always selecting the first member.
- Choose among supported, aligned and available activities by positive weight using a separate deterministic random stream. A pair consumes one job and two seats. A budget of zero still permits cleanup. The budget caps normal jobs, not the number of individual adapter calls.
- If a seat disappears, release it and stop the matching task. A solo fallback selects an eligible independent activity on a later update. If none is available, the actor can roam when permitted. Wandering members check for new opportunities after dwelling.
- After one initial attempt and two failed retries, suspend the authored route for that visit. A completed stop route also stays stopped. A later full exit and reentry allows a fresh attempt. Losing the session closes the scheduler without sending stop commands into a new world.

| [Scheduler scenario](../tests/daily.luau) | Verified result |
| --- | --- |
| daily-patrol | One-job budget rotated between two members. A conflict took priority over both jobs even with zero normal budget. |
| daily-social | Two approaches shared one job. A displaced partner prevented either half of the performance from starting. A replacement combat task survived. |
| daily-fallback | A missing bench freed the seat and led to an independent watch activity. Removing activity support released that task. |
| daily-opportunity | A bench became available mid-walk. The resident finished dwelling before using it. |
| daily-shutdown | Grace, retirement, reentry, an edited site and a suspended world cleared local work without cross-session writes. |
| daily-routes and daily-exhausted | Stop, loop and reverse endpoints behaved separately. An exhausted route remained stopped for another minute, then restarted on a fresh visit. |
| daily-weight | A zero-weight activity was ignored. Two solo members reserved distinct slots. World random streams were unchanged. |

## 09.18 · Restoring the correct member

A [return ticket](../packages/kuku/scripts/lib/conflicts.luau) carries the conflict ID and the generation of the return attempt. These values remain on the physical reservation. Creating a new command cannot relabel an old ticket. A changed session, revised territory, timeout, departure or previous confirmation closes that attempt.

[Field.rejoin](../packages/kuku/scripts/lib/field.luau) checks ownership, actual position against the chosen placement, floor and observed look before confirming the binding. It uses the placement spacing as horizontal tolerance and 0.75 m vertically. It checks presentation again after health readback. These tolerances are offline defaults pending live calibration. A pending participant cannot overwrite the observation being restored.

| [Return scenario](../tests/field.luau) | Verified result |
| --- | --- |
| field-return | After a Kuku checkpoint, the saved cap look and correct floor had to match. The member returned with observed health 63 instead of initial health 115. Elapsed conflict time stayed at 12,000 ms. A duplicate confirmation issued no further health writes. |
| return-fence | A timed-out binding could neither join a later attempt nor replace the saved observation. It held capacity until one deletion and five distinct absence frames. Only then could a new ticket be allocated. |
| return-clamp | A readback of 62 after requesting 63 suspended health restoration. The member remained unconfirmed and no automatic retry occurred. |
| return-interrupt | Leaving during the maximum-health write prevented the subsequent current-health write. |

## What still requires the game

The scheduler and return path remain behind the injected adapter. The production host does not start these routines. The tests do not verify a real walkable route, object identity, a working interaction, actual clothing or health writes, physical return from streaming, or story-save teardown. The next live prerequisite is [the lifetime reader and isolated ownership check](phase09-tequila.md#reproduction-and-remaining-gate). Keep the corresponding top-level checks open until those results exist.
