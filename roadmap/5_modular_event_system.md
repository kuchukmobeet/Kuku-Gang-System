# 5. Modular faction event system

## Goal

Build a reusable event system that turns an accepted faction decision or world occurrence into a persistent, observable game event. Events are assembled from reusable parts and can change as the world changes. Multiple events can overlap, interrupt one another or lead to follow-up events.

[Part 6](6_faction_action_ai.md) ranks proposals by utility, with optional planning for multi-step goals. Part 5 validates requests, creates instances and runs accepted events through completion. The event system must also work with manually triggered decisions and authored world events.

## Relationship to earlier parts

| System | Responsibility |
| --- | --- |
| [Factions](1_factions_and_presets.md) | Faction identities and presets. |
| [Territories](2_faction_territories.md) | Locations, boundaries and population configuration. |
| [NPC and AI types](3_npc_and_ai_type_presets.md) | Member identity, appearance and supported attributes. |
| [Persistent conflicts](4_persistent_faction_conflicts.md) | Live and offscreen conflict state, handoff and persistence. |
| Part 5 event system | Runs accepted event instances and publishes confirmed changes. |
| [Faction action AI](6_faction_action_ai.md) | Selects and proposes a request. Only Part 5 can accept it. |

## Vocabulary

| Term | Meaning |
| --- | --- |
| Decision request | A proposed action from a faction, editor or script. It may be rejected or deferred. |
| Event definition | A versioned template describing allowed parts, inputs, conditions and lifecycle. |
| Event instance | One running or completed occurrence with its own ID, participants, state and revision. |
| Component | A reusable piece of event lifecycle logic with declared inputs and outputs. |
| World fact | A confirmed change such as a territory ownership revision or an event completing. |
| Notification | A transient message announcing a fact to interested systems. |

Keep these concepts separate. Publishing a notification does not create a durable event instance. A decision request does not prove an event has started. A live observation and an offscreen result both enter the same authoritative world state through validated updates.

## Feature list

### Definitions and authoring

- [ ] Provide built in event definitions and allow players to duplicate and edit supported definitions.
- [ ] Define typed parameters, required roles, allowed components and validation rules.
- [ ] Support reusable conditions, time limits, completion rules, cancellation and cleanup.
- [ ] Allow sequential steps, independent parallel steps and explicit join conditions.
- [ ] Allow optional parts and bounded follow-up events with declared inputs and outputs.
- [ ] Show references to factions, territories, member types and other definitions.
- [ ] Preview the assembled event and explain invalid combinations before saving.

### Runtime

- [ ] Accept requests from scripts, editor tests and the faction decision system through one entry point.
- [ ] Validate current state, reserve required resources and return an accepted, deferred or rejected result.
- [ ] Track each instance's lifecycle, progress, reason for waiting and terminal result.
- [ ] Recheck relevant conditions when world state changes and at defined checkpoints.
- [ ] Support interruption, cancellation and controlled changes to future steps.
- [ ] Run nearby live effects only when capabilities and streaming permit them.
- [ ] Advance offscreen instances using abstract state according to Part 4.
- [ ] Bound concurrent instances, work per tick, retries and follow-up chains.
- [ ] Save instance progress and restore without repeating committed effects.

## Event families

These are proposed categories for game content. Their names identify event types. Detailed live NPC behavior is a separate integration.

| Family | Example | State managed by the event layer |
| --- | --- | --- |
| Territory conflict | Faction H contests territory G owned by faction A | Participants, territory reference, conflict status and recorded result. |
| Additional faction participation | A third faction joins an existing conflict | Parent conflict reference, membership change and revision. |
| Patrol | A faction starts a patrol | Assigned member IDs, territory reference, progress and completion reason. |
| Patrol interruption | Another faction's encounter interrupts a patrol | Parent and child references, interruption status and whether the patrol can resume. |
| Vehicle encounter | An abstract encounter linked to a vehicle | Participant references, lifecycle status and a high level result. |
| Routine activity | Members gather at an activity spot | Participants, spot reservation and duration. |
| Recovery | A territory returns to normal activity | Territory status and release of temporary reservations. |

The event layer manages state and lifecycle for these categories. It does not define detailed combat, vehicle or NPC action procedures. Unsupported live effects must be reported as unavailable. An explicitly enabled abstract mode can still record a valid offscreen result.

## Request contract

All producers submit a plain record through one queue. Assign a monotonic `requestSeq` within the world and derive a unique `requestId`. Keep both through retries. Pin the definition revision, parameters, priority, creation and expiry times and observed world revision. Process a bounded batch per tick by descending priority then ascending sequence. Re-evaluate eligibility against current state when a revision changes. Recheck affected revisions immediately before applying changes.

| Result | Meaning | Next action |
| --- | --- | --- |
| `accepted` | One instance, its logical claims, receipt and any faction commitment have been committed together. | Return the instance ID. Physical readiness may still be pending. |
| `deferred` | A temporary condition prevents admission. No instance, claim or commitment exists. | Keep the request with a retry time and expiry. No producer resubmission is needed. |
| `rejected` | Invalid data, unsupported mode, expiry or a permanent conflict. | Record the reason. A changed proposal needs a fresh ID. |

Look up the receipt by world and request ID **before** new admission. An identical duplicate returns the current receipt. A different payload using that ID is invalid. Expire at `worldTimeMs >= expiresAtWorldTimeMs`. Preserve unresolved receipts in the [Part 4 checkpoint](4_persistent_faction_conflicts.md#checkpoint-protocol). Compact only a contiguous prefix of settled sequences after their instances and producer commitments are settled. Save the highest retired sequence and reject anything at or below it as retired. Bound queue and receipt growth through admission limits.

## Composition

An event definition combines components with explicit contracts. Begin with a small catalog and validate every combination.

| Component | Contract |
| --- | --- |
| Eligibility | Reads a world snapshot and returns eligible, deferred or rejected with a reason. |
| Participants | Resolves role references to eligible faction, territory or member IDs. |
| Reservation | Claims exclusive or shared resources under a defined policy. |
| Lifecycle step | Tracks a bounded unit of progress and returns running, complete, failed or interrupted. |
| Effect | Proposes a validated world-state change with an idempotency key. |
| Completion | Checks required step results and selects a declared terminal outcome. |
| Follow-up | Proposes a new event request with a parent ID and validated inputs. |
| Cleanup | Releases reservations and owned temporary resources on every terminal path. |

Each component declares its input and output types, required capabilities and whether it supports live and offscreen operation. Use stable IDs for references. Validate missing inputs, incompatible outputs, unbounded loops and cycles before enabling a definition.

### Composition rules

- A sequence starts the next step after the previous step completes successfully.
- Parallel steps may run together only when their resource claims are compatible. A join specifies all required results or an explicitly allowed first result.
- Optional steps may be skipped with a recorded reason. Required steps must have a failure policy.
- Follow-up events are new instances with their own validation. A parent completing does not guarantee a child can start.
- Limit nesting, transitions per tick and total follow-ups. Reject cycles in authored definitions unless they have an explicit bound.
- Share reusable components, while keeping each instance's mutable state isolated.

### Runtime assembly

Support both authored templates and assembly from an allowlisted component catalog. A request can supply parameters and select optional parts. The builder resolves these against a world snapshot and produces a concrete instance graph.

1. Resolve the definition revision and typed references.
2. Select compatible optional components using declared conditions.
3. Connect outputs to required inputs and validate dependencies, resource claims and bounds.
4. Return a preview or a reason for rejection. Revalidate the world revision before starting.
5. Pin the definition, chosen component IDs, order, options and component revisions. For a fixed sequence, the immutable definition revision and chosen step IDs suffice.

For a running instance, allow only declared changes to unstarted parts. Build and validate the replacement graph before switching revisions. Keep completed steps and their effects intact. If the change cannot be applied safely, keep the current graph or suspend according to its policy.

### Example of a changing event

Faction H starts an accepted territory conflict involving faction A and territory G. The instance records the two factions, territory and current revision. A later accepted request adds faction B to that conflict.

- Validate the parent instance and the new participant reference.
- Check the definition permits additional participation and that the request is still current.
- Ask Part 4 to validate the participant change and update the existing conflict and parent instance in one commit. Increment their revisions and notify interested systems.
- Revalidate any affected pending components. Preserve completed steps and the existing conflict ID.
- If the parent has already completed, reject the join or request a separate event under an explicit policy.

A patrol can likewise be suspended when a separate encounter instance claims a member. Its resume policy determines whether it continues, expires or is cancelled after the claim is released. The scheduler records the link and prevents double assignment.

## Instance lifecycle

| State | Meaning |
| --- | --- |
| `starting` | Admission is complete and claims are held. Prepare resources under a startup deadline. |
| `running` | Active steps progress under one authoritative execution owner. |
| `suspended` | Progress is paused with a reason and a defined resume or expiry policy. |
| `completing` | Validate and commit the final effects once. |
| `completed` | Result committed and logical claims released. Physical cleanup can remain pending in the binding ledger. |
| `cancelled` / `failed` | Stop progression, record the reason and release owned resources. |

Only accepted requests enter this lifecycle. The normal path is `starting → running → completing → completed`. An active instance can suspend and resume through revalidation, or end in `cancelled` or `failed`. Failure and cancellation release logical claims in the same terminal update. Track uncertain physical cleanup separately.

Define timeouts for waiting and suspension. A terminal instance cannot resume. If a later occurrence is needed, create a new instance with a new ID and an optional link to its predecessor.

## Dynamic changes and conflicts

World state can change between request, start and completion. Validate against a specific revision and recheck before committing effects.

1. Receive a relevant world fact or reach a scheduled checkpoint.
2. Identify affected instances by their faction, territory, member or parent references.
3. Re-evaluate only the declared conditions for their current and future steps.
4. Continue, suspend, cancel or replace an unstarted step according to the definition's allowed transitions.
5. Record the reason and increment the instance revision. Publish the committed change after state is updated.

Do not rewrite completed steps or reverse committed effects silently. Corrections use a new explicit effect. A proposed change may require a new decision from Part 6. The event runner does not invent a faction goal.

### Shared resources and ordering

Track reservations for members, activity spots and exclusive event slots. Define whether a reservation is exclusive, shared or preemptible. Acquire required claims together in a deterministic order. If acquisition fails, release partial claims and defer or reject according to policy.

A higher priority request may interrupt only if the current owner permits it. Stage suspension of the old instance, release of its affected claims and grant to the new one together. On failure preserve the original state. A suspended instance must reacquire released claims before resuming. Physical work stays blocked until prior tasks have safely relinquished the member.

Represent logical claims as a member ID or a canonical `(territoryId, spotId, seatIndex)` from [Part 2](2_faction_territories.md#population-allocation). Use a separate territory conflict slot. A paired activity requires both members and both seats in one grant. Choose the lowest eligible IDs and seat indices for deterministic fixtures. Conflicting claims on load put affected instances on hold before physical work.

## Live and offscreen execution

For a linked conflict, Part 4 owns the progression mode, generation, clock, result and territory ownership. The instance stores `conflictId` and follows [Part 4's mode](4_persistent_faction_conflicts.md#runtime-ownership) without an independent progress timer. For standalone activities, use the same handoff rules with their own `mode`, `generation` and `lastProcessedWorldTimeMs`. Both adapters share one instance ID, lifecycle and set of effects.

- The live adapter observes supported game state on the script tick and tracks confirmed resources. It may request supported native behavior through a separate integration.
- The offscreen adapter advances abstract progress using world time and bounded rules. It does not require loaded entities.
- During handoff, freeze progression, capture last-known state, increment the generation and transfer ownership once.
- On return, restore only eligible resources and resume at the current committed step. Never replay already committed effects.
- Reject stale callbacks by instance ID and generation. Missing entities are unknown until verified.
- An event may have several territories in different streaming states. Start with one owner for the entire instance and treat unavailable portions as pending. Add per-part ownership only after a tested need and a conflict-free contract exist.

For a suspended or partially restored event, define whether world time continues to count toward deadlines. Save this policy with the instance. Default to pausing physical step timers during handoff while retaining world-time expiry for requests.

## World effects and notifications

Effects are validated changes to authoritative Kuku records. Examples include reserving a spot, recording a participant change or asking Part 4 to validate a proposed conflict result.

- Use a stable key comprising instance ID, step ID, persisted occurrence number and effect index. Retries retain the occurrence number. An authorized loop iteration receives the next one. Applying the same key twice must not repeat the change.
- Check the expected world revision and relevant invariants before committing. On mismatch, re-evaluate or defer.
- Commit related record changes together in memory. Persist a consistent snapshot or use a verified transaction mechanism if available.
- Publish notifications only after the authoritative update. Subscribers such as the map UI and diagnostics may refresh from state.
- Keep notification delivery separate from durability. If a notification is lost or duplicated, consumers must be able to recover from the current snapshot.
- Do not make irreversible live side effects depend solely on a notification. Track pending and confirmed application separately and reconcile after interruption.

## Proposed data format

This offline fixture assumes the patched Harbor records and six eligible members. It shows a paired activity at the two-seat spot. The request and later instance are shown together for reference. The accepted receipt links their IDs. Live conversation support remains unverified.

~~~json
{
  "schemaVersion": 1,
  "definition": {
    "id": "routine_activity",
    "revision": 1,
    "parameters": ["factionId", "territoryId", "spotId"],
    "components": [
      { "id": "validate", "type": "eligibility", "revision": 1 },
      { "id": "reserve", "type": "participant_reservation", "revision": 1 },
      { "id": "activity", "type": "timed_activity", "revision": 1 },
      { "id": "finish", "type": "completion", "revision": 1 }
    ],
    "sequence": ["validate", "reserve", "activity", "finish"],
    "allowOffscreen": true,
    "interruptionPolicy": "suspend_then_revalidate"
  },
  "request": {
    "worldId": "world_harbor",
    "requestSeq": 42,
    "requestId": "request_0042",
    "expectedWorldRevision": 17,
    "definitionId": "routine_activity",
    "definitionRevision": 1,
    "priority": 0,
    "createdAtWorldTimeMs": 120000,
    "expiresAtWorldTimeMs": 130000,
    "parameters": {
      "factionId": "custom_harbor",
      "territoryId": "custom_harbor_courtyard",
      "spotId": "conversation_corner"
    }
  },
  "instance": {
    "id": "event_0042",
    "requestId": "request_0042",
    "definitionId": "routine_activity",
    "definitionRevision": 1,
    "revision": 3,
    "generation": 1,
    "state": "running",
    "mode": "offscreen",
    "parameters": {
      "factionId": "custom_harbor",
      "territoryId": "custom_harbor_courtyard",
      "spotId": "conversation_corner"
    },
    "memberIds": ["member_0001", "member_0002"],
    "seatIndices": [1, 2],
    "resolvedStepIds": ["validate", "reserve", "activity", "finish"],
    "currentStepId": "activity",
    "activeElapsedMs": 0,
    "durationMs": 30000,
    "lastProcessedWorldTimeMs": 120000,
    "committedEffectKeys": ["event_0042/reserve/1/1"]
  }
}
~~~

Admit before 130,000 ms. After admission, request expiry has no effect on the running event. With no pause, interruption or handoff the activity completes at 150,000 ms and releases both seats once. A second equivalent request with a fresh ID must wait for capacity or expire. Replaying `request_0042` returns its receipt until compaction.

Persist stable references and serializable step state. Keep native handles and callbacks in memory. Use definition revisions to prevent editing a template from silently changing an active instance. Offer explicit migration or finish the instance on its original revision.

## Save, load and recovery

- Save the world identity, schema version, instance IDs, definition revisions, lifecycle state, step state, reservations, processed effect keys and time markers.
- Associate saves with the correct game save or an explicit Kuku world slot, as described in Part 4.
- Checkpoint on meaningful transitions and coalesce writes. Validate storage limits and retain the last valid snapshot on failure.
- On load, validate references and rebuild reservations from accepted instances in stable order. Resolve conflicts explicitly.
- Restore live bindings through Part 4. Do not assume handles survived a reload.
- Retain a bounded event history for debugging and replay. Compact only after a checkpoint includes the relevant effect keys and sequence position.
- If a definition is missing, suspend the instance with a diagnostic. Do not substitute a different definition silently.

## VISE research

- The local SDK's `mission_flow.luau` provides state hooks, timers, bounded transitions and scoped cleanup. It is useful for an individual flow. Kuku still needs its own cross-instance scheduler, durable records and reservation rules.
- `vise.events.on`, `off` and `emit` provide runtime notifications. Use a Kuku namespace and versioned payloads. Use [small revision notices](../docs/VISE_RESEARCH.md#missions-and-coordination) after commit. A listener queues future work instead of starting a nested update. A delivery count cannot acknowledge a saved world change.
- `vise.on_tick` is the place for bounded native work. Keep the event model testable without native calls and avoid long loops on the game tick.
- `npc_director` and `world_nav` provide lifecycle and location helpers. Successful requests do not prove an observed activity finished. Verify supported capabilities on the installed build.
- `entity_meta` can associate stable IDs with live handles. `vise.storage` can persist data within host limits. Check the installed bundle's limits and write behavior.
- Flat scripts and packages can have separate VM state. Prefer one Kuku owner for authoritative state. Use notifications for other consumers rather than assuming shared Luau tables.

See [local VISE research](../docs/VISE_RESEARCH.md) for inspected SDK details and live streaming measurements. The VISE references below use the v0.9.10 tag for comparison.

## Diagnostics and testing

- [ ] Display instance ID, definition revision, current step, owner, participants and wait reason.
- [ ] Show reservations, parent and child links, last committed effects and recent transitions.
- [ ] Explain rejection, deferral, cancellation, unsupported capabilities and storage failures.
- [ ] Test a simple patrol and routine activity with a fake world adapter before live integration.
- [ ] Test concurrent requests for the same member and verify only one exclusive claim succeeds. A two-seat request with one seat free holds no claims.
- [ ] Test a third participant joining an existing conflict without duplicating the parent.
- [ ] Test interruption, expiry, stale callbacks and rapid live/offscreen handoffs.
- [ ] Test duplicate effect delivery, save/load and definition changes during an active instance.
- [ ] Test missing presets, failed restoration and bounded follow-up chains.
- [ ] Measure tick cost and backlog with many offscreen instances.

## Delivery order

1. Define versioned requests, definitions, instances and effect contracts with offline tests.
2. Implement lifecycle, reservations and deterministic scheduling.
3. Add a small component catalog and authoring validation.
4. Integrate Part 4 persistence and handoff with fake live observations.
5. Connect verified VISE adapters and test streaming and cleanup in game.
6. Add editor previews, diagnostics and built in definitions.
7. Connect the Part 6 decision producer through the request interface.

## Sources

- [VISE gameplay libraries](https://github.com/letilav0/VISE/blob/v0.9.10/docs/gameplay-libs.md) describes the available flow and NPC helpers.
- [VISE modding guide](https://github.com/letilav0/VISE/blob/v0.9.10/docs/modding-guide.md) describes runtime events and storage.
- [Microsoft event-driven architecture](https://learn.microsoft.com/en-us/azure/architecture/guide/architecture-styles/event-driven) explains producers, consumers and transient notifications.
- [Microsoft event sourcing pattern](https://learn.microsoft.com/en-us/azure/architecture/patterns/event-sourcing) covers ordering, snapshots and idempotent processing. Kuku can begin with snapshots and bounded history.
- [Epic StateTree overview](https://dev.epicgames.com/documentation/en-us/unreal-engine/overview-of-state-tree-in-unreal-engine) provides a reference for state, task and transition separation. It is not a GTA VI integration.
