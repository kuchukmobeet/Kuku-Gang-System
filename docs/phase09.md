# Phase 9 · Live readiness

The [tracked ped investigation](tracked-peds.md) supersedes the earlier director-only assessment for VISE 1.2.0. Its core can return an exact created handle. Kuku still requires independent lifetime evidence and verified late-arrival cleanup before live writes.

## Test ledger

| Local date | Launcher and host | Build and script | Location | Capability | Result |
| --- | --- | --- | --- | --- | --- |
| 2026-12-28 | Vodka Continued 1.1.2, installed VISE 0.9.10 ABI 1.1 | Target 1.0.2.1, capability_probe v1 | Americas player selection | Initialization, player, clock pause, ground, navmesh, streaming | Blocked. No registration or new VISE log output. No gameplay position was observed. |
| 2026-12-28 | Installed Luau library review | Same bundle, npc_director and spawn_hooks | No game location | Spawn correlation | Unavailable on inspected path. Queue acceptance and inferred arrival only. |
| 2026-12-28 | Windows Offline Luau 0.1.0 | Kuku 0.1.0, synthetic adapter | Harbor fixture | Identity and reservation | Passed under fake evidence. No production adapter enabled. |
| 2026-12-28 | VISE 1.2.0 Windows runner, target 1.0.2.1 | Installed files and upstream bfa75e3 | No game session | Tracked creation API | Core, Luau and request names verified on disk. Previous runtime observations do not transfer. |
| 2026-12-28 | VISE Offline Luau 0.1.0 | Kuku 850a2d0 | Harbor fixture | Tracked requests and read-only probe | 1,654 assertions per VM, 485 runner checks. Test transport and simulated lifetime only. |

Treat each game, VISE, script or asset revision as a new test key. The packaged host starts with all live verification disabled, carries no live approvals in checkpoint data and cannot promote a successful probe to a write permission.

## Reproduction and next checks

1. On a setup where VISE loads into story mode, temporarily copy [the isolated probe](../experiments/capability_probe.luau) to the VISE scripts directory under an unused name. Launch normally with the existing profile. Inspect the VISE log for the Kuku09 registration and sample lines. Remove only the test file afterward. This run exited at the player prompt and the probe copy was removed.
2. At a known walkable point compare two coordinate samples, ground hit and navmesh readiness. A miss is unknown. Clock pause alone does not establish that gameplay is active. Compare actual play and pause before wiring a clock. For the SDK model example record validation rejection, unavailable request, timeout, loaded and release results separately. A successful release call alone cannot prove eviction.
3. Inspect installed `scripts/lib/npc_director.luau` around lines 636–652 and 877 onward. The native returns integer 1 on acceptance. The director's local queue ID never reaches that native. Its subsequent search excludes earlier candidates and checks model and proximity. An ambient ped can satisfy those tests. A spawn observer subscription token identifies the listener. No request-specific identity was established. See [host research](VISE_RESEARCH.md).
4. Keep the gate closed until an adapter proves a created handle or correlated completion and a repeatable identity check. [Ownership](../packages/kuku/scripts/lib/ownership.luau) requires an exact reservation ticket, session, generation, request token, model, existence and a known different player before any callback. Timeouts retain capacity. [Fake tests](../tests/phase09.luau) force ambiguity, lost identity and reuse. Only a verified adapter may supply evidence in production.
5. Then repeat 09.09–09.18 in order, beginning with one owned default-look member and cleanup. No outfits, stats, paths, social tasks, previews or live continuity are certified. A menu plugin was absent from the installed plugins directory during this check. Verify its availability separately before using a live editor.
