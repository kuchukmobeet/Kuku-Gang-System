# VISE research for Kuku Gang System

**30 December 2026 · Offline follow-up.** Two client VMs were removed or reloaded together through the VISE offline watcher. A third script retained the original reservation. [Keeper trials](ped-recovery.md#two-client-loss-and-save-boundaries) document the simulated NPC results. The tagged [script lifecycle API](https://github.com/letilav0/VISE/blob/v1.2.0/sdk/luau/vise.d.luau#L9077-L9106) distinguishes reload, removal and shutdown. None of these proves that a story save has changed or an old NPC has disappeared. Keep physical gameplay disabled until that boundary is independently observable.

**Phase 9 update, 29 December 2026** — On build 1.0.2.1, VISE 1.2.0 supplied [exact creation results](tracked-peds.md). An experimental, build-specific reader then verified [ped generation changes and a script observer reload](ped-lifetime.md). The older director findings below concern the untracked path. [Pending cancellation](ped-cancellation.md) passed in story mode with an active owner. The 1.2.1 source still omits public cancellation. A [surviving supervisor](ped-recovery.md) recovered six requests after loss of the issuing script. Recovery across loss of the supervisor or a change of world remains unverified.

## Scope and evidence

Use the following evidence when deciding whether to enable a feature.

| Evidence | What it supports | Limit |
| --- | --- | --- |
| Local archive `VISE-Offline-Luau-0.1.0-windows-x64` | The README, examples, headers, profile and Luau source establish how these particular helpers are written. SDK paths below are relative to this root. | The package label, ABI revision and target game build are different version numbers. An exported name does not establish that a host implements it. |
| [VISE v0.9.10](https://github.com/letilav0/VISE/releases/tag/v0.9.10) | Tagged documentation and source are the comparison point for the recorded host version. | A tag alone cannot prove the installed binary, scripts or configuration match upstream. |
| [Recorded local experiment](#live-experiment-26-december-2026) | Two probes exercised a VISE 0.9.10 host targeting build 1.0.2.1. The notes report a temporary change in navigation readiness. | The retained scripts are source artifacts. Raw run logs are absent from this workspace. No additional game run was performed for this review. |
| [Parts 1–6](../roadmap/1_factions_and_presets.md) | Kuku's proposed schemas, policies and tests. | These remain design work. None of the example models, coordinates, timings or budgets is a certified live preset. |

For each live capability, record the host version, game build, module version, observed result, failure reason and test date. Track `unavailable`, `untested` and `verified` separately. Invalidate verification on a relevant build or asset change. A successful offline test validates Kuku logic only.

## Runtime and packaging

- `README.md` describes a cooperating host with `script_tick` registration. The included `vise-offline-demo.exe` and `vise-sdk-host.exe` exercise host interfaces offline. Their presence does not establish an installed game loader or live native bridge.
- `examples/hello.luau` shows `vise.on_tick`, a persistent local counter and `vise.wait`. `examples/starter/reminder.luau` uses a yielding loop with `WAIT`. The demo revisions illustrate successful reload versus retaining the last working script.
- `examples/sdk-consumer` shows C11 and C++20 plugins, CMake package discovery and init/shutdown. C++ uses the C ABI at module boundaries. Use the headers for the installed ABI: `include/vise.h` declares major 1, minor 10, while parts of the README describe earlier ABI revisions.
- A package is `packages/<id>/vise.mod.json` with `schema` set to `vise.mod.v1`, matching folder and id, and `entry` usually `scripts/main.luau`. Package modules go under `scripts/lib` and assets under `assets`. `require("@/name")` resolves a package module and `require("name")` resolves the shared library. Use the actual package layout when installing into a watched scripts directory's sibling `packages`.
- Flat scripts and packages have separate VM state. A package entry owns its modules. Shared module files are loaded into each consuming VM; do not assume a Lua table is shared across scripts. Coordinate through `vise.events` when needed.
- The watcher confirms stable changes using two snapshots at least 250 ms apart. Failed initialization keeps the previous VM. Package module edits reload the entry; adding or removing package folders requires restarting the watch session. Assets are not polled.
- Source defaults to 256 KiB, each VM to 8 MiB and 20,000 safepoints per init or resume. The README lists eight tick and eight unload handlers per script. Keep handlers short and bound loops.

## Execution and native calls

- `vise.on_tick(function(dt_seconds) ... end)` is the place for native calls and simulation updates. `vise.wait(ms)` yields a handler and resumes using positive host time. Zero waits until the next tick. A handler error retires that handler.
- `vise.native.available()` checks the host capability. `vise.native.resolve(name)` returns a 64-bit hex string or nil. `vise.native.call(name_or_hex, signature, ...)` uses signatures such as `"h->b"` and `"->h"`. A failed host call raises a Luau error, so use `pcall` at the boundary and check returned values as well.
- Slots include `i32`, `u32`, `b`, `f32`, `i64`, `u64`, `h`, `v3`, `str` and argument `buf`. Handles are 16-byte strings. A nonzero 16-byte string is structurally valid but does not prove the entity still exists. Use `vise.native.handle_valid` and an existence check where applicable.
- Preserve 64-bit values as hex strings. Luau numbers cannot represent all 64-bit integers exactly. `vise.joaat` is a 32-bit hash, while the SDK's model helpers use `vise.mm3_64` for model names. Do not substitute one hash family for the other.
- `vise.ui.on_menu` and `vise.ui.on_hud` run in UI callbacks. Native calls are unavailable there. Read a snapshot and enqueue an intent for the next tick. Check `vise.ui.available()` for the overlay bridge.
- `vise.on_unload` receives `reload`, `removed` or `shutdown`. Reload and removal permit native cleanup. Shutdown does not. Cleanup handlers cannot wait. Successful replacement starts a fresh VM and stops suspended handlers.

## NPC lifecycle

Primary source is `scripts/lib/npc_director.luau`, especially `resolve_model_hash`, `request_model`, `configure_spawned_ped`, `Director:spawn_async`, `Director:tick` and `Director:cleanup`.

**Local call order.** In `npc_director.luau` lines 877–937, `spawn_async` rejects invalid inputs with ID 0 and may call the error callback immediately. A positive ID identifies a pending director request. Its initial model request is guarded and the result is ignored. A model timeout alone cannot distinguish an invalid model, a refused call or slow streaming. The default timeout is 3,500 ms **per stage**. A successful queue resets that timer. Tick uses up to 0.5 s per call and substitutes 1/30 s for invalid or nonpositive deltas. Do not derive world time from this timer.

| Stage | Local implementation | What remains unknown |
| --- | --- | --- |
| Queue | Lines 619–653 interpret `VISE::_CREATE_PED` returning 1 as acceptance. The [tagged cookbook](https://github.com/letilav0/VISE/blob/v0.9.10/docs/luau-cookbook.md) also describes asynchronous creation. | No created handle or request-to-entity association is returned at this point. |
| Find | Lines 559–617 and 955–1011 use a nearest match within a default 8-unit search, or a supplied `async_candidates` list. The latter samples before queueing and accepts the first newly listed matching model outside this director's tracked set. | A same-model ambient arrival can pass. The custom path omits the normal player exclusion. Its callback is called directly, so a thrown error can break the tick. |
| Configure | Lines 501–555 and 1012–1017 call `configure_spawned_ped` and `track` **before** `on_ready`. Visibility, mission claim and ground placement default on. Even with these off, the helper attempts to set event blocking. | Rejecting an ambiguous match inside `on_ready` is too late to prevent writes. A tag, claim, successful existence check or `entity_meta` binding cannot establish creation provenance. |
| Retire | Lines 206–218 and 1040–1120 can prune a handle on a failed existence query. The default cleanup removes tracking and attempts deletion. Pending work is cleared without a guaranteed callback. | The cleanup count measures removed tracking entries. It does not confirm disposal or cancellation of an already queued game operation. |

Normal success, timeout, rejection after streaming and director cleanup attempt to release model references. On shutdown natives are unavailable. The synchronous helper also configures inferred matches. The local `spawn_hooks.observe_peds` forwards notifications without establishing a documented correlation to a particular director request.

### Ownership gate

**Proposed Kuku policy.** Use a fake creation adapter for development. For live creation, first require a verified adapter returning a definitive created handle or a request-specific completion token bound to it. There is no such guarantee in the inspected director path. Until verified, disable autonomous live creation, including preview populations. Keep catalog editing, geometry previews and abstract records usable. A candidate scan can support diagnostics only.

1. Reserve one slot before dispatch. Record `worldId`, runtime session, member ID, binding generation and request ID. Treat immediate rejection and a synchronous error callback as one failure.
2. Before any write, validate correlation, current generation, existence, non-player identity, expected model and exclusive binding in both directions. Recheck before delayed appearance work, task assignment and cleanup. Unknown or reused identity blocks mutation. Track only confirmed bindings.
3. A definite pre-queue failure frees the slot. An accepted request with uncertain arrival or disposal holds a quarantined slot and blocks automatic replacement until reconciled or a verified world teardown. Never adopt or remove a nearby match to repair the count.
4. Invalidate callbacks on retirement or session change. Dispose only resources still proven to belong to that operation. Keep an independent pending ledger because director cleanup can omit callbacks. Test a same-model arrival, missing player query, stale callback, repeated cleanup and lost native access. The expected number of writes to unconfirmed entities is zero.

## AI and movement

The SDK supplies ambient behavior helpers in `npc_director.luau`. `set_ambient_wander(ped, opts)` supports a center and radius, or standard wandering. `set_scenario(ped, scenario, opts)` resolves a scenario hash and starts an in-place scenario. Their boolean results indicate that the guarded call succeeded, which does not prove the task completed. Avoid issuing a task every tick because it can reset the current behavior.

For [existing-object interaction](phase09-fixtures.md), require independent object, point occupancy and NPC activity observations. VISE 1.2.0 flags the occupant getter's handle signature as critical. An in-place animation cannot establish that an NPC occupied a specific seat. No approved fixture or live interaction adapter is bundled.

The native map `profiles/natives.1.0.2.1.json` and `include/vise_natives.hpp` list navigation and task names, including `TASK::TASK_FOLLOW_NAV_MESH_TO_COORD`, `TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY`, `TASK::TASK_GO_TO_ENTITY`, `TASK::GET_SCRIPT_TASK_STATUS`, `TASK::GET_NAVMESH_ROUTE_RESULT` and `TASK::GET_NAVMESH_ROUTE_DISTANCE_REMAINING`. PATH entries include `PATH::NAVMESH_REQUEST_PATH` and requested-path query names. The map records hashes and RVAs, not complete Luau signatures. A name in the map does not establish the argument layout or live availability. Confirm signatures from a verified binding or documentation before calling.

No complete pedestrian route planner was demonstrated in the inspected Luau helpers. `world_nav` handles math, zones, ground and map guidance. GPS routes and blips are player-facing guidance and do not move an NPC along a route.

Suggested movement controller for ordinary companion and ambient routines

- Keep desired behavior separate from the current game task. Use states such as idle, walking to a point, waiting, wandering and suspended.
- Issue a movement task on state entry or when the destination changes materially. Poll status and actual position at a modest interval. Define an arrival radius and require a short dwell to prevent oscillation.
- Track last progress and elapsed time. If movement stalls, retry with a bounded budget, choose a nearby valid destination, or suspend the member. Avoid teleporting visible NPCs as a routine recovery.
- For a moving companion target, update only after a distance threshold and cooldown. Handle missing targets, interior transitions, vertical separation and streamed-out areas explicitly.
- Budget updates across frames. Prefer local checks for active members over scanning all world entities every tick.
- Treat path availability, door accessibility and ground collision as separate conditions. A valid ground height alone does not establish a walkable route.

These controller rules are proposed architecture. Live task status meanings, native signatures and route behavior remain unverified.

## Coordinates, zones and map guidance

`scripts/lib/world_nav.luau` provides `dist2d`, `dist3d`, `heading_between`, `offset_from_heading` and angle helpers. Its heading math uses radians. Check the units of each native before passing a heading.

- `player_coords()` returns success plus x, y and z. Check success before updating zone state.
- `ZoneWatch.new(x,y,z,enter_radius,exit_radius,opts)` creates a pure math watcher. `:update(px,py,pz)` returns `entered`, `inside`, `exited` or `outside`. Exit radius is clamped to at least the enter radius. The default is max(enter × 1.25, enter + 1.5). Optional `use_2d` and `max_dz` support horizontal areas with a height limit. Entry includes the radius and height limits. Exit requires distance strictly greater than the exit radius or height difference strictly above 1.25 times `max_dz` (lines 320–344). Invalid coordinates retain the previous inside/outside state. Use an explicit height test for asymmetric floors.
- Zones are circles or spheres. For irregular territories, implement polygons or collections of zones in our own pure Luau layer. Add hysteresis and a capture or ownership delay to prevent boundary flicker. Persist ownership by stable territory ID.
- `resolve_ground_z(x,y,hint_z,fallback_z,opts)` requests collision and probes several heights, then tries approximate height and finally the supplied fallback. The second return value is true only for an exact ground probe. It may use approximate or fallback heights when collision is not streamed. Do not assume the returned height is exact.
- `BlipTracker.new()` scopes coordinate, entity and radius blips, waypoints and GPS slots. Call `:tick()` and `:cleanup()`. The tracker owns only the resources it creates. GPS slots 1–255 avoid the player waypoint slot 0. Clearing global waypoints can affect other mods, so use scoped markers where possible.
- `scripts/lib/door_helpers.luau` exposes world door registry queries and state helpers. It does not provide a full NPC navigation controller. Native-calling helpers belong in the tick.

## Entity metadata and persistence

`scripts/lib/entity_meta.luau` supports `scope(namespace, opts)`, `set`, `patch`, `get`, `entities`, `on_prune` and `tick`. Stores are keyed by live handles and can prune despawned, optionally dead, or expired records. Call tick to advance the store clock and prune. Native checks must run on the script tick.

`bind_id(handle, stable_id)` associates a live handle with a durable ID and merges previously loaded fields that are missing. `save` writes snapshots for stable IDs through `vise.storage`. `load` loads snapshots and merges missing fields into already bound entities. It does not spawn entities or discover their new handles. Rebind after a new spawn. Use `forget_id` to remove a snapshot and save explicitly.

Use the [Part 4 checkpoint protocol](../roadmap/4_persistent_faction_conflicts.md#checkpoint-protocol) for authoritative world data. `entity_meta` lines 412–440 can silently move a stable ID from another handle and merge missing fields. Its separate `save` and `load` routines do not provide an atomic world save. Treat it as a disposable cache after checking the binding registry.

### Storage guarantees by version

- **Local archive.** README lines 153, 197–209 and 269–279 describe a package store at `<scripts_dir>/.data/<id>.json`, staged initialization, atomic file replacement, and an outgoing reload handler whose storage writes return false. Initialization staging applies to a candidate VM. Tick-time writes are separate operations. The [tagged plugin guide](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/README.md) describes the same distinction.
- **Tagged v0.9.10 source.** [Storage limits](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/src/storage.hpp#L12-L21) and [Luau conversion](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/src/plugin.cpp#L1025-L1148) specify 64 KiB default file size, 256 top-level keys, 128-byte key limit, 1,024 nodes per stored value, 16 KiB per string and depth 0–8 including leaf values. Count one node per table and scalar. Use finite numbers, string-keyed maps or dense 1-based arrays. Empty tables serialize as objects. Omit absent optional fields, restore empty lists by schema, and avoid NUL bytes.
- **Write behavior.** [The Luau setter](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/src/plugin.cpp#L6734-L6761) can throw on invalid data, return false for unavailable or frozen storage, and interpret nil as removal. Require both a successful protected call and true return. [Tagged storage implementation](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/src/storage.cpp#L893-L1016) serializes the candidate store and, for a disk-backed store, attempts temporary-file replacement before updating memory. A memory-only host can accept a write without a file. An unreadable or malformed file can leave the store empty. Missing keys alone cannot establish a fresh install.
- **Version difference.** The [moving upstream guide](https://github.com/letilav0/VISE/blob/main/docs/modding-guide.md) describes a background writer. Keep this separate from the tagged synchronous path. Measure write latency and verify a cold restart on the selected host. Neither a same-session readback nor a successful API return proves survival of power loss, association with a game save, or a transaction across separate calls.

## Missions and coordination

`scripts/lib/mission_flow.luau` provides `MissionFlow.new(name, opts)` and `:state(name, hooks)`. A flow starts with `:start(initial_state, data)` and advances with `:tick(dt_seconds)`. Hooks use `on_enter`, `on_tick(ctx, dt_ms)` and `on_exit`. The context contains `data` and methods for transitions, timeouts, completion, failure and abort.

- State entry resets the stage timer. The flow bounds transitions per tick. Termination runs exit and registered cleanup, then the terminal callback. Track owned blips, entities and custom cleanup functions explicitly.
- Opt-in guards support player death and distance abandonment with grace and entry gating. Set appropriate conditions per stage. Cleanup may skip natives at shutdown.
- Use flows for recruitment and delivery sequences. Keep permanent gang records outside the flow so a failed mission cannot erase membership. Commit rewards once at completion.
- `vise.events.on(name, fn)` returns a token, `off(token)` unsubscribes and `emit(name, payload)` publishes marshaled values. The host caps recursion and cleans subscriptions on unload. Use a project prefix and versioned payloads. Treat delivery as transient. The [tagged event implementation](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/src/plugin.cpp#L6593-L6630) invokes the event bus during the call and returns a delivery count. The payload uses the general 512-node budget and 4 KiB per string, separate from storage limits. Send small revision notices. Queue responses for the next tick to avoid reentering a world update.

## UI and interactions

- `scripts/lib/ui_kit.luau` provides game styled menus, rows, alerts, HUD and notifications. Build with `UI.menu`, `UI.action`, `UI.toggle`, `UI.choice` and `UI.submenu`. Call `UI.tick(dt)` once per tick. `UI.open_with` binds keyboard or pad input. Its tick integrates game UI and focus coordination.
- `scripts/lib/game_ui.luau` is a facade with fallback and optional native bridge features. Some surfaces require `vise.gameui`. Check capabilities and avoid assuming every surface is installed. Call `GameUI.update()` once per tick and close owned UI on teardown.
- `scripts/lib/phone_app.luau` provides app shells and canvases. `scripts/lib/phone_comms.luau` provides contact rows, messages and calls. It registers its own tick and unload handlers, so do not also tick it manually. Message threads are in memory unless our mod persists them.
- `scripts/lib/prompt_hub.luau` arbitrates prompts by group, priority, distance and lexical ID. Register position or entity prompts with a `when` predicate and `on_press` callback. Call `PromptHub.tick(dt)` on the script tick. The hub coordinates claims across scripts and unregisters displaced or out-of-range prompts.
- Overlay widgets through `vise.ui` are an alternative for diagnostics. Queue actions for the tick. Input helpers include `vise.input.just_pressed` and pad edge/axis methods. Check for collisions with existing controls.

## Appearance, animation and world context

- `scripts/lib/wardrobe_shop.luau` wraps wardrobe related operations. Review its capability requirements before selecting it for member outfits. Persist selections as data and reapply after spawn where supported.
- `scripts/lib/anim_graph.luau` offers layered clip states, parameters, triggers, transitions and timed events. It advances via `graph:tick(dt)` and releases clips on stop or destruction. Transition priority, specific source and declaration order determine selection. It requires animation capabilities. Avoid overlapping graph and ambient task ownership on the same ped.
- `scripts/lib/pose_helpers.luau` and `body_rig.luau` concern pose and rig controls. Treat them as optional presentation tools. Check ownership and restore modified state on reload.
- `scripts/lib/spawn_hooks.luau` provides optional spawn observation and filtering. Declarative rules run in the host; callbacks run synchronously on the script thread. Rules belong to the script and are removed on unload. Prefer explicit ownership over global spawn changes for the initial mod.
- `scripts/lib/world_helpers.luau` exposes entity pools and nearest/radius queries, plus world settings. Pool enumeration is capped by optional max counts. Use infrequent scans and check availability. `scripts/lib/vehicle_helpers.luau` provides telemetry and unit conversions useful for member vehicle status. Vehicle operations require the tick.

## Diagnostics and offline work

- `scripts/lib/debug_draw.luau` projects world shapes onto the overlay and registers its own tick and HUD handlers when required. Its projection work is capped at 4,096 points per tick. Draw zone boundaries and target positions during development.
- `scripts/lib/debug_inspect.luau` and `anim_visualizer.luau` are additional diagnostic helpers. Keep diagnostics optional and disable expensive drawing in normal play.
- `scripts/lib/vise_test.luau` describes `*.test.luau` files and a fake game runner, with `T.fake`, `T.calls`, `T.wait` and assertions. Unfaked natives return zero values and output buffers are unchanged. The README documents the included offline executables, but the full `vise-manage test` command described by this helper is not present in this ZIP's bin directory. Confirm runner availability before relying on it.
- Offline hooks in modules such as NPC director, world navigation, metadata and mission flow allow deterministic stand-ins. Test pure state transitions and failure paths separately from actual game behavior. Offline results cannot verify streaming, native signatures, pathing, animation or UI integration in the game.

## Proposed project structure

A single package entry owns the world coordinator and tick. Keep authored catalogs, territory geometry and member definitions from [Parts 1–3](../roadmap/1_factions_and_presets.md#how-the-six-parts-fit) in pure modules. [Part 4](../roadmap/4_persistent_faction_conflicts.md) supplies the save, clock and conflict transitions. [Part 5](../roadmap/5_modular_event_system.md) runs instances and [Part 6](../roadmap/6_faction_action_ai.md) submits proposals. The UI reads a snapshot and queues intents.

Suggested tick order

1. Confirm world identity and pause state. Sample verified observations and consume a bounded batch of earlier intents and callbacks.
2. Advance due conflict and event work under one world writer. Keep handoff cutoffs, outstanding work and claims intact across ticks.
3. Evaluate due factions from a consistent snapshot. Submit proposals through the event queue, revalidate references and commit admitted changes.
4. Run bounded physical work for verified bindings only. Checkpoint dirty records on schedule and publish small post-commit notifications. Expose save errors separately from the in-memory world revision.

Build the Harbor fixture with fake adapters first. Verify ownership and storage before enabling any production live population. The historical probes below are evidence of the initial test scope only.

## Example of territory observation

This illustrates the SDK interface for a circular zone. Coordinates are placeholders. It requires the shared `world_nav` module and a host with natives. It has not been run in game.

~~~luau
local Nav = require("world_nav")
local zone = Nav.ZoneWatch.new(120, -440, 14, 20, 25, {
    use_2d = true,
    max_dz = 6,
})
local elapsed = 0

vise.on_tick(function(dt)
    elapsed += dt
    if elapsed < 0.25 then
        return
    end
    elapsed = 0
    local ok, x, y, z = Nav.player_coords()
    if not ok then
        return
    end
    local state = zone:update(x, y, z)
    if state == "entered" or state == "exited" then
        vise.log("Territory boundary: " .. state)
    end
end)
~~~

This observes the player only. Ownership changes need a separate rule and persistence step. The sample's quarter second interval is a proposed starting value.

## Source index

Useful locations in the local SDK for follow-up work

- `scripts/lib/npc_director.luau` at 241, 284, 366, 399, 877, 937 and 1096 for model resolution, streaming, ambient tasks, async requests and cleanup.
- `scripts/lib/world_nav.luau` at 235, 267, 320, 402, 543 and 832 for coordinates, zone state, ground probing and marker lifecycle.
- `scripts/lib/entity_meta.luau` at 412, 470, 499 and 565 for stable ID binding, saves, loads and pruning.
- `scripts/lib/mission_flow.luau` at 524, 697 and 844 for state registration, start and tick.
- `scripts/lib/ui_kit.luau` at 291, 358 and 541 for menu construction, input binding and updates.
- `scripts/lib/anim_graph.luau` at 1795, 1891 and 2067 for graph start, tick and destruction.
- `profiles/natives.1.0.2.1.json` for native names, hashes and RVAs. The file labels its source platform as Xbox Series. Treat compatibility with a Windows game host as an open question.

## Open integration questions

- Which capabilities are available on the exact target host? The historical VODKA run exercised specific native calls. UI, appearance and reliable entity identity remain open.
- Which native signatures and task status values are verified for the actual installed game build?
- Can the host return a definitive created entity handle instead of relying on nearby matching?
- How do scene transitions, interiors and collision streaming affect task completion and ground probes?
- Which wardrobe, animation and game UI bridges are available in the target host?

## Vanilla AI and behavior trees

### What is established

The inspected SDK exposes script level tasks, entity attributes, relationship helpers and animation tools. It does not document a complete vanilla NPC decision tree or a supported API for replacing that tree. The underlying game's exact decision structure remains unverified. Avoid assuming that a task list or animation graph reveals the full AI architecture.

- `scripts/lib/npc_director.luau` wraps model streaming, spawning, lifecycle and basic ambient tasks. A task request can succeed while the resulting behavior is interrupted or incomplete.
- `scripts/lib/vise_helpers.luau` includes health and relationship helpers. The health helper at line 466 uses a build specific native signature. Its return indicates that the call did not raise. Verify current and maximum values in game.
- The same file distinguishes a ped's relationship group hash from the live ped group handle. Relationship settings can affect other entities using those groups. Keep mod owned identifiers and cleanup separate from global game state.
- `include/vise_game.hpp` exposes health and maximum health accessors in the C++ wrapper. Verify the equivalent native signatures before using them from Luau. Health ranges and clamping can vary by entity and build.
- The native map lists script task status and navigation route queries. Their names alone do not establish status meanings or argument signatures. Verify those on the target build.
- The native header also lists ped blackboard getters and setters, including `_GET_PED_BLACKBOARD_AI_HASH`, and typed blackboard entries. A name in the table does not establish a safe key, its meaning, its owner or a supported way to alter the vanilla decision system. No complete key catalog or tree replacement contract was established.

### Different kinds of graphs and state

| Mechanism | What we can establish |
| --- | --- |
| Vanilla NPC decision logic | Internal structure and priorities remain unverified. The SDK does not expose a verified complete tree. |
| Script tasks | Requests to the game for a particular action. Track task progress and interruption separately from our desired state. |
| Luau behavior state | A state machine we can own, persist and inspect. It can choose when to request an available task. |
| `anim_graph` | A Luau animation state machine with parameters, transitions, layers and clip events. It controls animation playback. |
| `vise.anim.graph` and `anim_visualizer` | The visualizer describes mounted MoVE animation networks and their blackboards. This is animation tooling. No vanilla NPC decision tree access was established. |
| `mission_flow` | A mod owned state machine with a context table, transitions, timers and cleanup. Its context is separate from the game's ped blackboard. |

In general, a behavior tree organizes decisions into nodes. A sequence runs children in order, a selector chooses among alternatives, and conditions check state. Actions commonly report running, success or failure. This is a general design pattern. It does not establish that GTA VI uses a particular tree layout or exposes those nodes to scripts.

For Kuku, use vanilla behavior as the default. Keep AI type definitions as data with a stable behavior profile reference. Apply small, explicitly supported adjustments when a feature needs them. Define ownership and interruption rules so updates do not repeatedly override game tasks. Release temporary tasks when their context ends and allow normal game behavior to resume where supported.

Use `vanilla_default` for members with no behavior overrides. Document each optional adjustment, its capability requirements, duration and restoration behavior. Report unsupported settings in the editor. Do not assume the blackboard names in the native map provide a supported extension point. Consider a mod owned state machine only for a specific gap that cannot be covered by verified native behavior.

### Attribute and appearance limits

- Separate the NPC visual preset, AI type preset and faction member type. A territory can then specify counts of member types. Save each member's selected look so it remains consistent after respawn.
- Treat accuracy as a proposed gameplay field until its meaning, scale and supported integration have been verified. No portable mapping was established in this review.
- Health settings need validation and readback. Store intended maximum and initial health separately. Define restoration rules for existing members before applying edits.
- Clothing compatibility and streaming are covered in [Part 1](../roadmap/1_factions_and_presets.md). Territory composition is described in [Part 3](../roadmap/3_npc_and_ai_type_presets.md).

### Evidence and open questions

The local SDK files above were inspected. The upstream [gameplay libraries guide](https://github.com/letilav0/VISE/blob/v0.9.10/docs/gameplay-libs.md) documents the NPC director and world navigation. The [animation visualizer guide](https://github.com/letilav0/VISE/blob/v0.9.10/docs/anim-visualizer.md) describes animation graph inspection. Upstream documentation may be newer than the local archive.

Live verification is still needed for health limits, attribute readback, task interruption, relationship lifetime and any documented blackboard keys. We have not inspected or verified a complete vanilla AI tree in a running game.

## Distant world persistence and simulation

### Question

Can the game keep a distant area active with real entities, navigation and ongoing AI while the player is elsewhere, without rendering that area? This is unverified. The inspected SDK provides useful streaming controls but no documented independent headless world or guarantee of simultaneous full simulation in distant regions.

### Evidence

- `include/vise_game.hpp` at approximately 4018 describes the Streaming wrapper. It exposes scene loading, loaded and active checks, scene stop, collision requests, focus position or entity and clearing focus. The header notes that some calls early exit during a player switch.
- The same header at approximately 4963 exposes a navmesh loaded in area query and an all regions loaded query. These are readiness checks. They do not promise that a loaded region continues to run NPC AI or physics.
- The native map lists `PATH::NAVMESH_REQUEST_PATH`, `PATH::IS_NAVMESH_LOADED_IN_AREA`, `STREAMING::SET_FOCUS_POS_AND_VEL`, `STREAMING::SET_FOCUS_ENTITY` and scene loading names. The map contains names and hashes. A listing alone does not establish support for multiple independent foci.
- The `PersChar` wrapper at approximately 5537 exposes persistent character identity, readiness and spawn related operations. It deals with the game's persistent character subsystem. Its existence does not establish that arbitrary spawned peds stay loaded and active across the map or across saves.
- `npc_director` claims mission entities by default and prunes missing handles. Mission ownership may affect cleanup eligibility. It does not establish continuous distant AI updates, collision or navmesh availability.
- `entity_meta` saves mod data under stable IDs and removes live bindings when entities disappear. It cannot keep the underlying game entity active.

The earlier installation review reported a VISE 0.9.10 bundle targeting 1.0.2.1 in the VODKA installation. Its log records a matching game image and native registry discovery. The game directory contains `navmeshes.rpf`, which establishes that navmesh assets are present on disk. Neither the archive nor the log proves distant navmesh residency or simulation. That initial inventory used directory listings, the manifest, documentation and selected log lines. The later live experiment is recorded separately below.

### Interpretation

Rendering, entity existence, AI updates, physics, collision and navigation are separate questions. An entity can exist while its task is paused or its surrounding collision is absent. A scene load or focus change may affect the player's normal streaming region and memory budget. The SDK does not document an independent per-region simulation switch or a headless rendering mode for a second area.

The most defensible conclusion is that full distant simulation is not currently established through the documented VISE interface. This is not proof that the engine can never do it. A focus change alone is insufficient evidence. We should not promise continuous offscreen simulation until a controlled live experiment demonstrates it.

### Proposed feasibility check

Use a small nonviolent movement scene as the initial probe. Do not change game files or save state for the probe.

1. Establish a nearby baseline with a few mod owned peds walking between known points. Record existence, position changes, task progress and navigation readiness.
2. Move the player far away. Observe the same measures over time without changing the streaming focus. Distinguish disappearance from a live but stationary or interrupted entity.
3. In a separate controlled session, investigate documented scene and focus capabilities with bounded duration. Check whether the player's own region remains functional and whether the remote region has collision and navigation. Release any focus or scene state the probe owns.
4. Compare elapsed movement, route completion, memory and frame time with the nearby baseline. Test return to the remote area and cleanup after reload.
5. Treat failure or uncertain results as a capability limit. A readiness flag or surviving handle alone is insufficient. Repeat across distances and scene transitions before making a product promise.

These are proposed checks, not results. Any full simulation would still depend on the engine updating the entities and their environment. A saved record can preserve identity and outcomes, but cannot prove that game entities continued acting while unloaded. If the requirement excludes all abstract simulation, report the feature as unavailable whenever continuous live simulation cannot be verified.

### Live experiment, 26 December 2026

The original experiment notes report a launch through VODKA with two temporary Luau probes on the local VISE 0.9.10 bundle. The player remained near the original position. The remote test point was 2,000 units along the world X axis from that position. The ground probe could not resolve exact ground there, so this was a readiness test at an arbitrary point, without a verified walkable destination.

| Observation | Result |
| --- | --- |
| Before changing streaming focus | Player-area navmesh query true, remote query false. |
| During a short remote focus and scene request | Scene loaded reported true. Remote navmesh query true and original player-area query false at approximately 2, 4 and 6 seconds in the first probe. |
| After stopping the scene and clearing focus | A follow-up observation reported player-area true and remote false. |
| NPC spawning | The director's model streaming step timed out for both nearby and remote attempts using `a_m_y_skater_01`. No spawned NPC movement was verified. |
| Existing NPC observation | A closest-ped query did not yield a usable non-player handle at either point. This does not establish that no NPCs existed there. |

The reported navigation change coincided with a combined focus and scene request. This test did not isolate either operation. They do not establish that all distant areas are unloaded, that the player area stopped all simulation, or that simultaneous full simulation is impossible. We did not verify continuous distant NPC movement, AI updates, physics or combat. No rendering performance measurement was taken.

The temporary installed script was removed after the probes logged completion. The workspace retains [the spawn probe](../experiments/stream_probe.luau) and [the observation probe](../experiments/stream_observe.luau). The spawn probe's candidate lookup was corrected after the run and that correction has not been validated in game.

The retained scripts query boxes extending 8 units either side horizontally and 5 vertically. The spawn probe uses a ground result or fallback at the remote point, whereas the observation probe uses the initial player Z. They may sample different volumes. Both accumulate capped tick deltas, so the recorded seconds are approximate. A model timeout precedes candidate lookup. The revised lookup still samples only a single closest ped and the script still uses director cleanup. **Do not reuse the spawn probe as an ownership test.**

For Kuku, treat simultaneous distant live simulation as unverified and avoid depending on a global focus switch for normal territory operation. A further test needs a confirmed walkable remote location, a model that successfully streams on this build, a reliable owned-entity handle, and movement and task-progress measurements in both regions over time.
