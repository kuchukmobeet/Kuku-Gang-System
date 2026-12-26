# 4. Persistent faction conflicts

## Goal

Keep faction conflicts consistent across distance, streaming and save/load. Nearby, a verified adapter may observe live NPCs. Far away, Kuku can advance an abstract conflict record. On return, eligible members can be restored only when the [ownership gate](../docs/VISE_RESEARCH.md#ownership-gate), placements and budgets permit.

This document defines the runtime contract and configurable persistence rules. Detailed NPC behavior profiles, activity coordination and live encounter behavior remain separate work. Offscreen progression is an approximation. It cannot reproduce the game's internal AI, physics or exact animations.

## Relationship to earlier parts

| Part | Input to this system |
| --- | --- |
| [1. Factions](1_factions_and_presets.md) | Stable faction IDs and definitions. |
| [2. Territories](2_faction_territories.md) | Boundaries, ownership, anchors, population limits and activation distances. |
| [3. NPC and AI presets](3_npc_and_ai_type_presets.md) | Member types, stable visual selections and supported attributes. |

Keep authored presets separate from the current world state. A territory's configured owner is its initial owner. A runtime ownership change belongs to the world save and must not rewrite the preset. A member's live entity handle is temporary and never serves as its persistent ID.

## Feature list

### Conflict configuration

- [ ] Ship built in conflict profiles and allow players to duplicate and edit them.
- [ ] Let a profile specify eligible factions and territories, start conditions, duration ranges and whether ownership can change.
- [ ] Configure abstract progression rates, bounded variation, recovery delays and maximum concurrent conflicts.
- [ ] Let players enable or disable offscreen progression and choose a pause policy for menus and loading.
- [ ] Validate references and show effective settings inherited from the world and territory.
- [ ] Preview a conflict record and its current mode in a debug view.

### Persistent world

- [ ] Assign stable IDs to conflicts and individual members.
- [ ] Record territory ownership, contest status, participating factions and member state.
- [ ] Capture supported live observations before streaming removes the entities.
- [ ] Advance offscreen records using elapsed game-session time with bounded work.
- [ ] Restore eligible members near verified anchors when the player returns.
- [ ] Preserve outcomes, appearance selections and event order across save/load.
- [ ] Handle failed spawns, unexpected despawns, interrupted handoffs and invalid preset references.
- [ ] Provide diagnostics for mode, last capture time, pending restoration and save errors.

## Runtime ownership

One conflict has one progression owner at a time. The following states are proposed Kuku states.

| State | Owner | Responsibility |
| --- | --- | --- |
| `live` | Live observation adapter | Read supported observations and record confirmed changes. Offscreen progression is paused. |
| `capturing` | Handoff coordinator | Stop new Kuku spawn requests, capture available observations and commit a handoff snapshot. |
| `offscreen` | Kuku record processor | Advance abstract state on scheduled intervals. No live entity handles are required. |
| `restoring` | Handoff coordinator | Freeze offscreen advancement at a recorded revision, validate placements and restore eligible members within budget. |
| `resolved` | World state | Preserve the result and ownership. No active progression is required. |

Use separate entry and exit distances with a grace period, following Part 2. Distance is a request to transition. Streaming readiness, pending operations and overlap with other active territories also affect the decision. Avoid switching modes every frame.

**One writer.** A single Kuku world coordinator accepts proposed updates on the tick. `mode` determines which producer may advance this conflict. A [Part 5 event](5_modular_event_system.md#live-and-offscreen-execution) linked by `conflictId` owns the event lifecycle and reservations. Only Part 4 computes conflict progress, resolution and the territory owner. Linked events observe that result and never advance a second conflict clock.

Validate `worldId`, session, conflict ID, expected conflict revision and generation at commit. Reject stale updates. Increment the conflict revision and `worldRevision` on a committed conflict change. Increment the generation on entering either transition and again when abandoning one. Validate delayed live observations against their member binding as well. A generation alone cannot detect a reused handle.

| Situation | Rule |
| --- | --- |
| Live exit at world time T | Enter `capturing`, freeze live progress at T and save the capture cutoff. The coordinator alone accepts final observations. On commit enter `offscreen` with the cursor at T. Count later eligible time only once. |
| Return requested at R | Record the cutoff R. Drain any outstanding abstract work through R under the tick budget, even when that takes several ticks. If resolved, skip restoration. Otherwise enter `restoring` and pause progress. |
| Partial restoration | Once at least one eligible binding is confirmed and activation still holds, commit `live` for the whole conflict. Other members remain pending. Pause time spent restoring and reset the cursor to the commit time. Never simulate pending members on a separate clock. |
| Exit during restoration | Invalidate pending jobs, enter `capturing` with a new cutoff and capture only confirmed bindings. Resume from that cutoff with the same member IDs. |
| No binding or adapter | A bounded restoration timeout returns to `offscreen` with a retry delay, or leaves progression paused if disabled. A return during capture finishes the capture before evaluating a fresh restore request. |
| Terminal result | `resolved` absorbs further progression, including late callbacks. Release exclusive claims through Part 5. Normal territory population can continue under the recorded owner. |

Each prepared change is applied once, without yielding, after all affected records pass validation. A failed validation publishes nothing. Physical disposal runs separately against the binding ledger and cannot authorize replacement when ownership is uncertain.

## Capturing the live state

1. While live, periodically update a last-known snapshot from verified observations. Record the observation time and which fields are known.
2. When the exit threshold and grace period are met, enter `capturing`. Stop issuing new requests for this conflict and settle or cancel pending requests where supported.
3. Read remaining valid handles on the script tick. Capture member ID, selected preset and look, supported health values, last known position and status. Store unavailable fields as unknown or retain the last confirmed observation.
4. Commit one in-memory snapshot with the new revision, handoff cutoff and progression owner. Release only Kuku-owned live resources when appropriate. Enter `offscreen` once ownership has transferred.
5. If an entity vanished first, use its last confirmed observation and mark the uncertainty. A missing handle alone does not establish a member's outcome. Never invent a final position or status.

Keep the live binding table in memory only. If persistence fails, retain the previous valid save and show a diagnostic. Keep the in-memory snapshot and retry persistence within a bounded policy. Do not claim the handoff is durable until storage has confirmed what the host can actually confirm.

## Offscreen progression

The processor works on records, with no requirement for loaded geometry or navigation. It tracks elapsed time, a coarse conflict phase, aggregate faction participation, territory status and recorded outcomes. It does not reproduce individual physical actions.

- Store integer milliseconds as `worldTimeMs` and `lastProcessedWorldTimeMs`. Convert authored seconds once. Accumulate finite positive tick deltas with a fractional remainder. Default to pausing during menus, loading and while the game is closed. If pause state is unavailable, freeze the clock with a diagnostic until a verified signal or explicit user policy is available.
- In `offscreen`, process due items by next due time then conflict ID. Each step consumes one interval from the cursor. Retain unconsumed time by leaving the cursor behind the target. Persist a pending return cutoff. Never count closed-game wall time. When offscreen advancement is disabled, move the cursor forward without accruing progress or later catch-up.
- Save `activeElapsedMs`, `durationMs`, the pinned profile revision and a versioned random stream per conflict. Select a duration once in the configured range. Use deterministic phase thresholds and no per-frame draws. A partial interval at a return cutoff contributes only its elapsed fraction. Never redraw a duration when restoring. Record live elapsed time through the capture cutoff separately from abstract intervals.
- For the first offline test, start in `active`, enter `winding_down` at 75% of the chosen duration and resolve at 100%. Consume only up to the terminal threshold. Apply threshold crossings in order, even in one batch. These invented test values exercise timing. They say nothing about the game's AI.
- Default to retaining the current owner. A transfer needs an enabled profile, an explicit validated outcome naming an eligible participant, the expected territory revision and a still-active conflict. If the owner changed meanwhile, re-evaluate or defer. In one world update, record the terminal result, any ownership change and a unique resolution key based on the conflict ID. Use [Part 3 reconciliation](3_npc_and_ai_type_presets.md#composition-and-reconciliation) for the resulting population.
- Admit at most one active conflict per territory initially. External changes, including a new participant, enter through Part 5. Revalidate conflicts and avoid double-counting members. Persist a bounded history of significant facts with sequence numbers. The checkpoint remains authoritative.

**Clock test.** Starting at 120,000 ms with 5,000 ms intervals, a cutoff of 137,000 and a budget of two intervals first commits through 130,000. The next pass processes 5,000 and a final 2,000. A reload after the first pass must add exactly 7,000 more. Repeating the return request adds zero. If the restore finishes at 140,000, its 3,000 ms pause contributes no progress.

## Returning to live play

1. When activation, capabilities and streaming permit, request a return cutoff. Finish due abstract work before committing `restoring`. Cancel the requested return if activation is lost while draining.
2. Resolve preset references and saved visual selections. Check territory and global population budgets, including pending requests.
3. Choose verified, currently usable anchors. Prefer a saved position only if the local scene and placement can be validated. A ground probe alone does not establish a walkable or correct interior position.
4. Restore eligible members in small batches. Bind each confirmed new handle to its stable member ID and apply only supported attributes. Read back settings where possible.
5. Resume `live` once for the conflict after the first confirmed binding and a final activation check. Keep unplaced members pending with an explicit reason and retry with backoff. Do not duplicate them or erase their records.
6. Keep abstract progression stopped throughout restoration and live observation. If restoration is incomplete, do not infer outcomes for unplaced members from missing handles. Define them as pending until a later handoff or an explicit policy resolves them.

If the player leaves during restoration, invalidate pending callbacks, capture confirmed members and return the rest to the offscreen record. If presets or assets are missing, retain the records and report the fallback or failure. Exact task stacks and animations are not restored.

## Configuration and data

The example is proposed Kuku data. Values are illustrative and require tuning. IDs refer to records defined in the earlier parts.

~~~json
{
  "schemaVersion": 1,
  "conflictProfile": {
    "id": "standard",
    "revision": 1,
    "name": "Standard",
    "enabled": true,
    "allowOwnershipChange": false,
    "offscreenEnabled": true,
    "durationSeconds": [180, 480],
    "offscreenIntervalSeconds": 5,
    "maxConcurrentPerTerritory": 1,
    "pauseInMenus": true,
    "advanceWhileGameClosed": false
  }
}
~~~

| Runtime record | Fields to retain |
| --- | --- |
| World | `schemaVersion`, `worldId`, `worldRevision`, `worldTimeMs`, ID counters, custom definitions, territory ownership, members, conflicts, Part 5 events and Part 6 decisions. |
| Conflict | ID, profile ID and revision, territory ID, faction IDs, mode, revision, handoff generation, phase, start and last processed times, seed and draw position, result. |
| Member | ID, faction and member type IDs, selected look, supported observed attributes, last known position and observation time, status and confidence. |
| Handoff | Source and destination mode, snapshot revision, pending member IDs, reason and retry state. |
| Event | Conflict ID, sequence, world time, kind and relevant values. |

Persist plain serializable data. Do not serialize native handles, buffers, task objects or callbacks. Separate profile definitions from runtime revisions so editing a preset cannot silently rewrite an active conflict. Apply edits at a defined boundary or require an explicit refresh.

## Checkpoint protocol

**Proposed first implementation.** Use an explicit Kuku world slot. The package ID determines the storage file and never identifies a game save. A game load, slot change or unknown association freezes updates. Require a selected Kuku slot before resuming. No automatic association or load detection is assumed. If a host cannot detect game loads, surface the active slot and provide an explicit suspend/switch action. A fresh world gets a new immutable `worldId`, even if its display name is reused.

1. A single writer assembles one self-contained value per checkpoint, including custom definitions and their pinned revisions, counters, random state, claims, pending requests and effect receipts. Keep built-ins external by ID and revision. Serialize absent optional fields by omission. Use a fresh runtime session on every load.
2. Keep two alternating values per world, keyed by `worldId` and bank A or B. Include a strictly increasing `checkpointSeq` separate from `worldRevision`. Preflight the complete proposed store including the other bank, all slots and any other package keys. Enforce the [observed source limits](../docs/VISE_RESEARCH.md#storage-guarantees-by-version), including depth and node count. Refuse an oversized edit or new persistent instance before admitting it. If an existing state outgrows the budget, stop growth, keep it in memory, and show an unsaved-state warning.
3. Write only the inactive bank in one protected `vise.storage.set` call. Require true, then read back and validate the complete value against the expected snapshot. No separate active pointer is needed. On a failure preserve the previous valid bank, mark the world dirty and coalesce bounded retries. Distinguish accepted in-session writes from confirmed cold-restart recovery. Checkpoint during normal ticks. The old VM cannot save from its reload handler.
4. On load validate both banks independently for identity, references, schema, bounds and invariants. Choose the highest valid sequence for the selected world. Report a fallback to an older bank. Stop on conflicting equal sequences or a newer unsupported schema. Migrate a copy and validate before writing. A missing or unreadable store enters recovery or explicit new-world creation. Never auto-seed over unknown data.
5. Discard all native bindings and invalidate prior callbacks. A saved `live`, `capturing` or `restoring` record resumes from the last committed state with progress frozen until reconciled. Preserve a committed offscreen cursor and its backlog. Rebuild logical reservations before physical restoration. After a hot reload, block replacements for possibly surviving entities until their retirement or environment teardown is verified.

Both banks share one file. They can recover from a bad logical record only while that file is readable. They cannot recover a lost file. The default 64 KiB file limit is shared, and each bank has its own 1,024-node ceiling. Measure the complete two-bank fixture before scaling. Larger worlds need a separately tested storage design.

**Offline sizing check.** For a reproducible lower-level test, put the six illustrative JSON blocks under keys `part1` through `part6` in one object. Compact JSON serialization of that object measured 4,104 ASCII bytes, 245 nodes and maximum depth 6 from root 0. Two such values under keys `A` and `B` measured 8,219 bytes together. This is a format check only. A real checkpoint must also fit the resolved members, receipts, timers, histories and additional world fields. Test both bank rotation and cold loading on the selected host before setting population limits.

### Save and load checks

- [ ] Associate runtime state with the correct game save or an explicit Kuku world slot. Verify whether the host exposes a reliable game-save identity before promising automatic association.
- [ ] Use versioned records and validate references and ranges on load. Preserve the last valid snapshot when a migration fails.
- [ ] Store snapshots on meaningful changes and on supported save events. Coalesce writes and avoid saving every frame.
- [ ] Record a revision and last processed time with each snapshot. On load, recreate bindings only when entities are confirmed, or restore through the normal handoff.
- [ ] Check storage capacity and write results. If the host cannot confirm durable writes or atomic multi-key updates, do not assume they exist. Use a validated snapshot format and a recovery strategy tested against interrupted writes.
- [ ] Keep event history bounded. If old events are compacted, retain a snapshot and the sequence from which the remaining events replay.
- [ ] Test older schema migrations, malformed data, missing presets and switching between saves. Never merge unrelated worlds implicitly.

## VISE findings

The [live experiment](../docs/VISE_RESEARCH.md#live-experiment-26-december-2026) moved streaming focus roughly 2,000 world units away. The remote navmesh query became true while the original player-area query became false. Both returned to their prior values after release. The remote point had no confirmed ground, and model streaming timed out for the attempted NPC model. The experiment did not establish simultaneous live simulation or continuous NPC movement.

- `vise.on_tick` is the integration point for native calls and bounded updates. Keep persistent processing independent of native availability.
- `npc_director` provides asynchronous spawn and cleanup helpers. Verify spawned identity and task results on the target build. The director can write before callback validation. Require the [ownership gate](../docs/VISE_RESEARCH.md#ownership-gate).
- `world_nav` provides distance, zone and ground helpers. Its readiness checks and ground probes cannot guarantee traversal.
- `entity_meta` can associate stable IDs with live handles and save metadata. It does not keep entities loaded or restore them automatically.
- `vise.storage` provides script storage. The inspected local documentation describes a default 64 KiB file cap and additional value limits. Verify the installed version and test limits before choosing a storage layout. Partitioning keys inside one file does not remove a file cap.
- `vise.events` can notify other modules of changes. Treat notifications as transient and persist authoritative state separately.

Keep the global streaming focus under game control during normal play. No verified interface in the inspected SDK guarantees two independently active world regions. Do not rely on a focus switch to run distant conflicts.

## Failure handling and diagnostics

| Condition | Expected response |
| --- | --- |
| Live handle disappears before capture | Keep the last known state and mark fields unknown. Do not infer an outcome. |
| Creation fails or appearance is rejected | Retry definite creation failures with backoff. Quarantine uncertain arrivals. Retry appearance on an existing confirmed binding without spawning a duplicate. |
| Player crosses the boundary repeatedly | Apply hysteresis and grace periods. Discard stale callbacks by generation. |
| Save fails or data is invalid | Retain the last valid snapshot, surface the error and avoid overwriting it with invalid data. |
| Conflict resolved during an update | Commit the result once, stop progression and update territory ownership if permitted. |
| Native capability unavailable | Continue safe record processing where appropriate and defer physical restoration. |

Expose current mode, revision, last processed time, pending count, transition reason and the latest error in a debug view. Track update cost and active entity count so limits can be tuned against real gameplay.

## Acceptance criteria

- [ ] Leaving an active territory produces one consistent snapshot and transfers progression ownership once.
- [ ] Returning during an ongoing conflict restores eligible members with their saved identities and looks, subject to valid placements and budgets.
- [ ] Returning after resolution shows the recorded territory ownership and does not reroll the outcome.
- [ ] A save/load cycle preserves the conflict revision, clock, result and selected appearances.
- [ ] Unexpected despawns, failed restores and rapid boundary crossings do not duplicate members or erase confirmed state.
- [ ] Replaying the same snapshot and inputs yields the same abstract result. Repeated event application has no additional effect.
- [ ] Multiple distant conflicts stay within the configured processing budget, with backlog visible.
- [ ] Unsupported host features and storage failures are reported clearly.

## Delivery order

1. Define versioned world, member and conflict records with offline tests.
2. Implement the handoff state machine and last-known snapshots using a test adapter.
3. Add bounded offscreen progression, deterministic replay and save/load validation.
4. Integrate verified live observations and restoration with VISE, then test streaming failures in game.
5. Add profile editing, diagnostics and built in defaults. Tune performance and transition distances on the target host.

## Sources

- [VISE gameplay libraries](https://github.com/letilav0/VISE/blob/v0.9.10/docs/gameplay-libs.md) describes the NPC director and navigation helpers.
- [VISE modder API](https://github.com/letilav0/VISE/blob/v0.9.10/docs/modder-dx.md) describes stable ID metadata and storage integration.
- [VISE modding guide](https://github.com/letilav0/VISE/blob/v0.9.10/docs/modding-guide.md) describes script storage and runtime APIs. The [tagged storage implementation](https://github.com/letilav0/VISE/blob/v0.9.10/plugins/luau/src/storage.cpp#L893-L1016) is the reference for this design. Installed behavior remains unmeasured.
- [Microsoft event sourcing pattern](https://learn.microsoft.com/en-us/azure/architecture/patterns/event-sourcing) describes snapshots, replay, ordering and idempotency. Kuku's bounded event history is a proposed design choice.
- [Local VISE research and live measurements](../docs/VISE_RESEARCH.md) records the installed SDK findings and experiment limitations.
