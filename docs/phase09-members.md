# Phase 9 · Tracked members in story mode

On 2026-12-31, six more [live checks](roadmap/09_live.md) passed on a single model at one outdoor site. Four remain open. The member tests are disposable diagnostics. The shipped mod still has autonomous creation and live previews disabled.

## Test conditions

- Windows x64, Tequila Native 1.1.0-rc1 per installed changelog, VISE 1.2.0, bootstrap 0.7.1, game 1.0.2.1, image 184995840, COFF `0x6AF783D4`. Shader preparation was complete. Script watching was enabled. Plugins loaded at startup.
- Story free roam near Kingpin Bowl. Player at (−6323.414, 3282.074, 4.982). Existing user mods remained enabled. Kuku used separate names and isolated reservations. No clock manipulation, story load or player teleport.
- Source baseline `b65395f`. [Final trial code](../experiments/member_trial.luau) and guard changes at `49ec4be`. Earlier unsuccessful outfit variants and the unsafe survey are excluded from the runnable bundle. Revalidate on any host change.
- Temporary [lifetime reader](ped-lifetime.md) SHA-256 `C13061000B41E3545595D4E735EFDFB800179D49EA73783057AD1D20BC6F8C66`. Player token `0001:001` agreed on ticks 1 and 60. The first session ended after the walking observations without a completed pair result. Repeat lifetime and pair checks were made in the second session.
- All created test members used model `0xFD8BE3600D59CC8B`. IDs below are local to the second session. The initial pair test held each pair for 90 ticks and observed slots `0063` and `0064` go from generation 001 to 002 after retirement. Four tracked creations retired. No handle from the old pair was adopted.

## Observations

### 09.02 · Walking verified, pause still open

[KukuWalk4](../experiments/walk_observe.luau) found exact player ground 4.481 and loaded navigation. Probing Z −95.018 missed and returned the fallback 4.982. The fallback cannot authorize placement. A pedestrian walked 0.683 m in 589 ms. Both samples reported walking and loaded navigation.

| Point | XYZ | Exact floor | Speed in m/s |
| --- | --- | ---: | ---: |
| A | −6392.458, 3219.176, 5.305 | 4.268 | 0.705 |
| B | −6391.878, 3219.537, 5.305 | 4.267 | 1.177 |

Both pause flags were false during normal gameplay. The [previous menu check](phase09-tequila.md) saw callbacks stop. An independent signal during that interval is still needed.

### 09.09–10 · Appearance and cancellation

| Request | Operation | Observed result |
| --- | --- | --- |
| 7–8 | Apply the loaded collection appearance | 45 and 36 items matched, but equipped identity changed. The second ID became zero and the preset restore returned false. Reject this approach. |
| 9 | Poll the copied collection and the model request, then apply the model request handle | Native returned true. After 45 ticks, outfit `0xCE8DD7BA` and all 20 items matched the default. |
| 10 | Re-request the same outfit | Already loaded, same handle. All 23 items matched. This run could not establish pending cancellation. |
| 11 | Cancel a pending request for `0x6709FC7C` at the Kuku layer | Late readiness at tick 9 was discarded with zero writes. A fresh request on binding `0025:013` loaded by tick 13. The single apply preserved `0xEA5E0F7A` and all 37 items at 45 ticks and again 45 ticks after release. |

The successful path passed the model request to `INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED`. Compare sorted full hashes including duplicates and body inventory. These runs verified reapplication of the member's own whole outfit. They do not establish safe substitution of an arbitrary different body or independent access to every named body slot. All 17 collection and seven request release calls returned without throwing. Eviction is unobservable here.

**09.10 remains open.** The installed helper exposes tracked object creation, but the tested reader validates ped lifetimes only. Require independent object identity through attachment, detachment and confirmed absence. Never infer ownership by proximity.

### 09.11 · Health and native behavior

Requests 12 and 15 both started at 150/150. A request for 145 read back 145 immediately and after waiting. A request for 155 returned 155 and raised maximum health to 155. Restoring current health to 150 left the maximum at 155 in the second run. Treat maximum drift as an error. This does not certify an independent maximum setter.

From a baseline with no active scenario, each member received one native scenario `0x5C7082E0` with a 3,000 ms duration. Exact use was observed after 5,350 and 5,796 ms. Both returned to no scenario by 7,384 and 7,381 ms and held that state for another second with health 150. Neither needed a clear or reissue. Read back actual activity instead of assuming the duration covers startup and exit.

### 09.12 · Placement

The dry allocator at this site denied the occupied player position (0/3), accepted three separated candidates (3/3), and accepted just one duplicate location (1/3). No dry run dispatched. Live requests 13–14 reserved two slots with two outstanding requests before polling. After 45 ticks, two were present, none pending or quarantined. Spacing measured 4.948 m against a 4 m minimum.

| Anchor XYZ | Measured origin Z | Floor error | Horizontal error | Airborne |
| --- | ---: | ---: | ---: | --- |
| −6319.924, 3282.349, 4.377 | 5.298 | 0.000 | 0.000 | No |
| −6323.685, 3285.563, 4.481 | 5.428 | 0.000 | 0.000 | No |

### 09.13, 09.15 and 09.16 · Living territory

| Mode | Requests | Evidence |
| --- | --- | --- |
| Route | 16 | Three metres out and back. Arrivals at 4,199 and 9,800 ms, errors 0.513 and 0.545 m, dwell 1,501 and 1,500 ms. Two orders. |
| Wander | 17 | One native area order over 17 s. Peak radius 3.930 m within 6 m. 215 moving ticks and a 4,667 ms pause. |
| Social | 18–19 | Two reserved spots 2.474 m apart. Arrival errors 0.473 and 0.048 m. Both heading cosines exceeded 0.90. Both used dance `0x2D4B22B4` together for 1,001 ms. Interrupt one, stop its partner, confirm both scenarios ended and both reservations cleared. |
| Schedule | 22 | A tracked walker supplied the observer position to the territory watch. Clock minute 921 to 922 changed all_day to busy. Target rose from one to two on the second visit. Two activations, two retirements, pauses of 1,200, 2,600 and 1,201 ms, three movement orders. |
| Blocked | 23 | Interrupted a moving member after 0.615 m. It stopped short of its goal. A separate destination occupied by the player triggered checks at 681,662, 682,663 and 684,696 ms. Two backoffs then terminal exhaustion, zero dispatches into the exclusion zone. |

The route and dance probes measure native capabilities with diagnostic tolerances. Production alignment still requires 0.35 m and fresh task evidence. The blocked run exercised the packaged retry logic on a real occupied endpoint. A hard navmesh obstruction was not tested. The schedule test verified observation and target changes, without moving the player or spawning a second population.

### 09.18 · Two lost clients, one surviving keeper

Both runs observed pending then active before changing the clients. On the first loss tick each keeper recorded `active -> cleanup-ready`, one slot, zero outstanding requests and one bound handle.

| Client change | First joint observation | Terminal evidence |
| --- | --- | --- |
| Remove both files | missing/missing | 1 issued, 1 released, 1 delete, 0 gameplay callbacks, all counters empty |
| Replace both files | unclaimed/unclaimed | Same counts. Fresh clients could not adopt the old binding. |

This requires one surviving keeper and an uninterrupted world. Pending dual loss, total host loss and physical return from a story load remain unproven. Before testing an active conflict across a load, establish a teardown and new-world signal independent of the player handle. Compare member ID, look, last health and position, and elapsed event time against the checkpoint.

### Cleanup and 09.14 incident

The 13 member runs issued 15 requests. Each ended with matching release and delete counts, five distinct absence frames per retirement and zero slots, requests, tickets, guard entries, handles and tokens. The two keeper runs drained separately. The cancellation harness's gameplay counter measures denied callbacks during cleanup. The diagnostic's write counter records actual test mutations.

At 19:03:14 local time, **after all these retirements**, the game crashed during a separate read-only object survey. Windows reported `tequila.exe`, exception `0x80000003`, offset `0xD3BBEF`. The last lines were name resolutions before an object-pool snapshot and enumeration. No completion marker was written. The failing call is unknown. Do not repeat the broad scan. The probe and temporary plugin were removed, and a clean relaunch reached active story ticks with existing mods.

For 09.14, use a single authored fixture with known model, position and interaction transform. Check local availability, verify a solo activity by readback, withdraw its availability in Kuku only and observe fallback and released reservations. Leave the world object untouched.

## Reproduction

1. In a disposable story session verify the native target and run the [lifetime checks](ped-lifetime.md) before a write. Stay in the same world. Stop if any identity check fails.
2. Generate one disarmed file at a time with `node experiments/cancellation/bundle.mjs <mode> <new-file>`. Modes are `look`, `retry`, `health`, `site`, `route`, `wander`, `blocked`, `social` and `schedule`. Only arm a temporary copy after checking the site. Retry depends on an actually pending request. A warm cache can make the observation inconclusive.
3. Monitor the trial result and final ledger separately. Wait for terminal cleanup before removing the disposable script or starting another run. A timeout, missing readback, failed release, quarantine or changed world requires investigation.
4. For [dual loss](ped-recovery.md#two-client-loss-and-save-boundaries), use three fresh bundles on a unique channel. Start both clients before the keeper. After confirmed binding remove both clients together, then repeat with replacement on a new channel. Preserve the keeper until drained.

## Offline regression

`node tests/run.mjs` passed twice in fresh VISE Offline 0.1.0 VMs with 2,831 assertions per VM and 653 runner checks overall. All nine disarmed bundles compile and return before touching the host. Regression cases cover request inventory mismatch, maximum drift, occupied retries, missed ground, airborne observations and the measured 0.947 m origin offset. Checkpoint snapshots now require an exact supporting floor and grounded evidence. Routine adapters must likewise supply floor-level positions. The live experiments did not exercise a production end-to-end adapter.
