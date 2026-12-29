# Phase 9 · Live readiness

**Live result** — A [tracked request](tracked-peds.md) identifies a newly created NPC. [The lifetime test](ped-lifetime.md) verified that identity after request release, through slot reuse and across a read-only observer reload. [Pending cancellation](ped-cancellation.md) passed while the owning script stayed loaded. A [separate supervisor](ped-recovery.md) then recovered pending, ready and active NPCs after issuer loss. Autonomous live writes remain disabled. These tests require an uninterrupted supervisor and a single loaded world.

## Test ledger

| Local date | Launcher and host | Build and script | Location | Capability | Result |
| --- | --- | --- | --- | --- | --- |
| 2026-12-28 | Vodka Continued 1.1.2, installed VISE 0.9.10 ABI 1.1 | Target 1.0.2.1, capability_probe v1 | Americas player selection | Initialization, player, clock pause, ground, navmesh, streaming | Blocked. No registration or new VISE log output. No gameplay position was observed. |
| 2026-12-28 | Installed Luau library review | Same bundle, npc_director and spawn_hooks | No game location | Spawn correlation | Unavailable on inspected path. Queue acceptance and inferred arrival only. |
| 2026-12-28 | Windows Offline Luau 0.1.0 | Kuku 0.1.0, synthetic adapter | Harbor fixture | Identity and reservation | Passed under fake evidence. No production adapter enabled. |
| 2026-12-28 | VISE 1.2.0 Windows runner, target 1.0.2.1 | Installed files and upstream bfa75e3 | No game session | Tracked creation API | Core, Luau and request names verified on disk. Previous runtime observations do not transfer. |
| 2026-12-28 | Vodka Continued 1.1.2 Normal, VISE 1.2.0 | 1.0.2.1, KukuTracked v1 and Kuku09 v1 | Story mode, (−2555.70, −5936.91, 3.39) | Host, position, ground, navigation, model validation | 6,829 native handlers verified, 10/10 probe names resolved. Two samples returned exact ground Z 2.35848 and 2.35884, navigation ready and clock unpaused. Skater hash `0x4BEC7AD8E68C98D3` rejected before streaming. |
| 2026-12-28 | VISE Offline Luau 0.1.0 | Kuku 850a2d0 | Harbor fixture | Tracked requests and read-only probe | 1,654 assertions per VM, 485 runner checks. Test transport and simulated lifetime only. |
| 2026-12-28 | Vodka Continued 1.1.2 Normal, VISE 1.2.0 | 1.0.2.1, no Kuku scripts running | Manual save load | Startup | Crash before testing. The stack included native_input.dll. Causality was not established. |
| 2026-12-28 | Same host, native_input.dll excluded at startup | 1.0.2.1, KukuTracked v1, KukuModels v1, Kuku09 v2, KukuPause v1/v2 | Story mode autosave, (−2558.78, −5932.23, 3.40) | Position, terrain, clock and streaming | 10/10 names. Exact ground Z 2.37232 twice, navmesh ready. Model validated, streamed and released. Pause transition unverified. |
| 2026-12-28 | Same story session | 1.0.2.1, KukuOwner single bab8d15 and pair 69be1cd | Targets below | Tracked creation and normal cleanup | Three requests, three positive owner checks, three deletes, zero request slots left held by the tests. |
| 2026-12-28 | Windows VISE Offline Luau 0.1.0 | Kuku 69be1cd | Synthetic fixtures | Guard regression | 1,734 assertions per VM and 493 runner checks. Includes staggered results, swapped locations, duplicate IDs and duplicate handles. |
| 2026-12-29 | Vodka Continued 1.1.3 Normal, VISE 1.2.0 | 1.0.2.1, KukuGeneration 0.1.0, Kuku 03c6c1f | Story mode autosave, points A and B in [lifetime results](ped-lifetime.md#story-mode-measurements) | Generation, reuse, observer reload | Five tracked peds, two slots reused with generation increments, 180 old-handle checks, five confirmed retirements, zero requests held. Owner remained live. |
| 2026-12-29 | Windows VISE Offline Luau 0.1.0 and MSVC x64 | 03c6c1f, VISE 1.2.0 header | Synthetic fixtures | Lifetime guard | 1,779 assertions in each VM, 497 runner checks, native reader tests passed. Injected a same-handle replacement and player generation loss. |
| 2026-12-29 | Vodka Continued 1.1.3 Normal, VISE 1.2.0 | 1.0.2.1, KukuGeneration 0.1.0, KukuCancel initial and 5b9b8ff | Story mode autosave, [targets A and B](ped-cancellation.md#story-mode-results) | Pending cancellation | Four runs, six pending requests. Each late ped verified and deleted once. Five absent frames each, no outstanding slots. |
| 2026-12-29 | Windows VISE Offline Luau 0.1.0 | 5b9b8ff | Synthetic fixtures | Cancellation and failure paths | 1,900 assertions in each VM, 503 runner checks. Includes the assembled test script, failed releases, stale identity and ambiguous deletion. |
| 2026-12-29 | Vodka Continued 1.1.3, VISE 1.2.0 | 1.0.2.1, KukuGeneration 0.1.0, KukuRecovery e5704ed | Story autosave, (−2558.16, −5935.67, 2.29) | Issuer replacement, removal and tick failure | Six registered IDs recovered. Two pending after reload, two ready after reload, one active after removal and one stalled issuer. No unconfirmed writes, duplicate bindings or residual reservations. [09.17 evidence](ped-recovery.md#story-mode-results) |
| 2026-12-29 | Windows VISE Offline Luau 0.1.0 | e5704ed | Synthetic fixtures | Recovery | 2,003 assertions per VM and 513 runner checks. Five scenarios, plus identity, generation, session, result and ownership changes. |

Treat each game, VISE, script or asset revision as a new test key. The packaged host starts with all live verification disabled, carries no live approvals in checkpoint data and cannot promote a successful probe to a write permission.

## Tracked creation in story mode

The manual save attempt crashed before the probes loaded. On the retry the game loaded its autosave. All results below come from that retry with the Normal renderer. The input DLL and next-launch Native setting were restored and all temporary scripts removed after testing. The test did not enable any shipped Kuku writes.

**Streaming (09.03).** The VISE catalog model `a_m_m_aa_touristhigh_mixed_mixed_high_00` (`0xFD8BE3600D59CC8B`) passed both model and ped checks. It was initially unloaded. The no-spawn check requested it, observed it loaded and called the release native successfully. A later read before the pair found it unloaded again. This does not establish an eviction time. The earlier skater rejection happened before any request. Missing request capability and a ten-second timeout were reproduced only in the offline harness, with distinct results and one release after timeout.

| Request | Target X, Y, Z | Result | Cleanup |
| --- | --- | --- | --- |
| 1, single | −2558.16, −5935.67, 2.64 | State 2, matching model and owner | Released, deleted, absent for five ticks |
| 2, pair | −2558.16, −5935.67, 2.64 | Read second, horizontal error 0.000, Z difference +1.000 | Released, deleted, absent for five ticks |
| 3, pair | −2555.33, −5931.62, 2.72 | Read first, horizontal error 0.000, Z difference +1.000 | Released, deleted, absent for five ticks |

Each ready request returned a stable 16-byte result on repeated reads within its completion tick. All three existed, were peds, differed from the player, passed the on-foot check and reported positive script ownership. The pair had distinct handles. Reverse polling tests lookup by ID. The actual order in which the engine completed the tasks is unknown. The vertical offset was observed at creation. Ground settling was not measured.

The probes deleted only those three confirmed subjects and issued no write against an unconfirmed subject. Each model release call succeeded. Both retirement checks required the original player to remain present. No long-lived binding, appearance change, cancelled creation, script reload or world transition was tested in these initial runs.

**Pause (09.02).** During play the game timer advanced while both `CLOCK::_IS_CLOCK_PAUSED` and `MISC::_GET_PAUSE_STATE_FLAGS` returned false. The menu did not open in this input configuration. Repeat with working pause input and record the visible pause and resume transitions alongside [the observer](../experiments/pause_observe.luau). Never infer active gameplay solely from the clock flag.

## Reproduction and next checks

1. Start story mode through Vodka's Normal renderer. Verify a fresh VISE bootstrap, matching build and script ticks in the runner log. Load [the name check](../experiments/tracked_capabilities.luau) and [the read-only model check](../experiments/model_observe.luau) under temporary names through the script watcher. Never adopt a nearby handle. Match the candidate hash against the [1.2.0 catalog](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/vise-menu/src/ped_catalog_data.hpp), then require both validity and ped type from the running game.
2. Run [the streaming check](../experiments/capability_probe.luau) and compare two position, ground and navigation samples. Treat a missed ground query as unknown. Use [the clock observer](../experiments/pause_observe.luau) while entering and leaving the pause menu. A stopped callback cannot report a pause transition. Record invalid model, inaccessible request, timeout, loaded and release separately. A successful release call does not establish eviction.
3. Inspect installed `scripts/lib/npc_director.luau` around lines 636–652 and 877 onward. The native returns integer 1 on acceptance. The director's local queue ID never reaches that native. Its subsequent search excludes earlier candidates and checks model and proximity. An ambient ped can satisfy those tests. A spawn observer subscription token identifies the listener. No request-specific identity was established. See [host research](VISE_RESEARCH.md).
4. Keep the gate closed until an adapter proves a created handle or correlated completion and a repeatable identity check. [Ownership](../packages/kuku/scripts/lib/ownership.luau) requires an exact reservation ticket, session, generation, request token, model, existence and a known different player before any callback. Timeouts retain capacity. [Fake tests](../tests/phase09.luau) force ambiguity, lost identity and reuse. Only a verified adapter may supply evidence in production.
5. Then repeat 09.09–09.18 in order, beginning with one owned default-look member and cleanup. No outfits, stats, paths, social tasks, previews or live continuity are certified. A menu plugin was absent from the installed plugins directory during this check. Verify its availability separately before using a live editor.
