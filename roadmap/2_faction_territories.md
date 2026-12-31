# 2. Faction territories

## Goal

Extend faction presets from [Part 1](1_factions_and_presets.md) with territories. Ship curated territories and let players create, duplicate, edit and save their own. A territory describes its boundaries, faction, population, spawn locations, movement preferences and opportunities for members to interact with their surroundings and one another.

The aim is a lively place with varied activity. This document defines the configuration and editor. [Part 3](3_npc_and_ai_type_presets.md) supplies member types. [Part 4](4_persistent_faction_conflicts.md) owns runtime ownership, and [Part 5](5_modular_event_system.md) arbitrates activities and reservations. Movement and interaction adapters still need live verification.

## Relationship to factions

- A faction may own multiple territories. Each territory has a stable ID and references one initial `factionId` from Part 1.
- Store territories as separate records so players can edit a location without replacing the whole faction preset.
- Built in factions and territories are read only by default. Duplicate or create an editable override with a clear reset option.
- A territory selects from its faction's model and look pool. Optional restrictions can narrow that pool to compatible entries.
- Renaming a faction or territory keeps its ID and references intact. Removing a faction with territories requires choosing a replacement or explicitly removing those territories.
- The editor changes the initial owner for new worlds. In an existing world, use an explicit transfer through Part 4. Never reassign existing members just because an authored preset changed.

## Feature list

### Built in territories

- [ ] Ship named locations with stable IDs, faction assignments, boundaries and map labels.
- [ ] Include curated spawn anchors, roaming areas, routes and activity spots for each location.
- [ ] Give each location a population profile and compatible faction model pool.
- [ ] Include different location styles such as a neighborhood corner, waterfront gathering place, workshop yard and apartment courtyard.
- [ ] Record the game build and verification status for coordinates and interaction spots.
- [ ] Allow players to duplicate a built in territory, change its faction and save the copy.
- [ ] Offer reset to the shipped definition and show when a location has local changes.

### Territory editor

- [ ] Create a territory at the player's position or from a selected map position.
- [ ] Choose a faction, name, color, description and optional map marker.
- [ ] Draw a circular boundary first. Add polygon editing for irregular locations once supported by our geometry layer.
- [ ] Adjust center, radius or vertices, height limits and optional interior or floor labels.
- [ ] Place, move, rotate, duplicate and remove spawn anchors, route points and activity spots.
- [ ] Show the boundary, anchor headings, route order, spot type and capacity in a world preview.
- [ ] Edit population limits, activation distances, movement patterns and activity weights.
- [ ] Preview with a temporary population, then remove only the preview's owned entities on exit.
- [ ] Validate before saving, keep draft edits after a failed preview and support cancel and revert.
- [ ] Save, duplicate, rename, delete and restore custom territories. Warn when an active territory is affected.

## Configuration

The following fields are proposed Kuku settings. They describe desired behavior for future systems. Numerical defaults are starting values for tuning and require in game measurement.

### Identity and boundaries

| Setting | Purpose |
| --- | --- |
| ID, name, faction ID | Stable reference, display label and owning faction. |
| Shape | Circle with center and radius, or polygon with ordered XY vertices. |
| Height range | Minimum and maximum Z to distinguish nearby floors, bridges and streets. |
| Interior label | Optional authored context for locations that overlap vertically. Requires a verified way to identify the interior before use. |
| Entry and exit margins | Separate boundaries for activation or occupancy checks to reduce flicker. |
| Map display | Optional marker, label, color and boundary visibility. |

Use world units for coordinates, radians for `headingRadians` and seconds for authored durations. Confirm any real-world conversion on the target build. The SDK's `WorldNav.ZoneWatch` supports circles or spheres with optional height limits and separate entry and exit radii. Polygon containment, edge margins and interior matching require our own logic or a verified integration.

Start with circles for simple sites. Use polygons for streets and courtyards where a circle spills into neighboring spaces. Reject self intersecting polygons, fewer than three distinct vertices, invalid coordinates and inverted height ranges. Count boundary points as inside for authoring, including vertices. Reject zero-length edges and zero-area polygons. Defer polygon runtime activation until containment and distance-to-edge agree with the editor.

### Boundary and activation rules

**Proposed first implementation.** Keep three queries separate.

| Query | Rule for a circle | When data is missing |
| --- | --- | --- |
| Is a point inside? | XY distance from center ≤ radius and `minZ ≤ z ≤ maxZ`. Match an authored interior if present. | Return unknown for a missing required interior or coordinate. Never mark the point verified. |
| Should the player activate this territory? | Measure horizontal distance from the center, **not the boundary**. Enter at or below `activationDistance`. Require compatible height and interior. Leave only after continuous distance above `deactivationDistance` or incompatible context for the configured grace period. | Hold the prior state, reset the exit timer and defer new placements. |
| Can this member be placed? | Check the actual sampled point, spacing, context, ground policy, anchor and both budgets on the current tick. | Keep the member pending with a reason. Never interpret an approximate probe as exact. |

Require positive radius, finite ordered heights, `radius ≤ activationDistance < deactivationDistance` and nonnegative delay. Reset the exit timer on a valid sample back within the outer bound. A distance transition asks [Part 4](4_persistent_faction_conflicts.md#runtime-ownership) for a handoff. The zone watcher alone cannot change ownership or create a member. Local `world_nav.luau` lines 320–344 use a symmetric `max_dz` with an extra 25% exit margin. Apply the explicit floor check for authored limits.

### Population

| Setting | Purpose |
| --- | --- |
| Target population | Desired number of active members for the location. |
| Maximum population | Hard cap including pending spawns. |
| Minimum population | Optional desired floor while active. It remains subject to global limits and valid spawn locations. |
| Population variation | Optional range or time profile for a location that changes during the day. |
| Model and look selection | Inherit the faction pool or select a compatible subset with weights. |
| Activation distance | Distance from the player at which the territory may become active. |
| Deactivation distance and delay | Larger distance and grace period to avoid repeated spawning at the edge. |
| Global budget | Shared cap across active territories, with pending requests counted. |

Keep desired population separate from the number actually present. A location can be below target because of streaming, invalid anchors or the global budget. Show the reason in diagnostics. Validate minimum ≤ target ≤ maximum, finite distances and nonnegative weights. Choose conservative defaults and let the editor display the estimated total across overlapping active areas.

### Spawn anchors

Each anchor has an ID, position, heading and optional radius for placement variation. Anchor and spot IDs are unique within a territory. A saved reference always includes the territory ID.

| Setting | Purpose |
| --- | --- |
| Enabled and weight | Include or exclude an anchor and influence how often it is selected. |
| Capacity | Maximum members associated with the anchor at once. |
| Allowed looks | Optional subset of the faction's compatible model and look combinations. |
| Ground policy | Use authored Z or request a ground probe. Record whether a fallback height was used. |
| Context | Optional street, interior or elevated location label for validation. |
| Placement constraints | Minimum spacing from other members and a bounded search radius. |

Allow multiple anchors across a territory. A player should be able to place an anchor precisely or define a small area. Reject anchors outside the configured boundary unless explicitly marked as external access points. The SDK's ground helper can fall back to an approximate or supplied height. A ground result alone does not prove that a location is walkable or that a floor is correct.

### Movement and roaming

| Setting | Purpose |
| --- | --- |
| Movement mode | Stationary activity, bounded wander, authored route or a weighted mix. |
| Roaming area | Center and radius or an authored area within the territory. |
| Route points | Ordered positions with optional facing and wait duration. |
| Route style | Loop, reverse at the end or stop at the final point. |
| Movement pace | Walk pace preference where supported by a verified task. |
| Pause range | Minimum and maximum time between activities or movement segments. |
| Boundary policy | Prefer staying inside, return to an anchor or allow a configured access area. |
| Group size | Optional range for members sharing a social activity or moving together. |

Routes describe intent. The SDK's `npc_director` wraps bounded wander and in place scenarios. `world_nav` provides geometry, ground probes and map guidance. The native map lists path and task functions, but their names alone do not verify signatures or behavior. A route editor does not guarantee the game can traverse every segment. Validate route segments in the target host before marking them verified.

### Activity spots

An activity spot is a place where a member may perform an activity. Examples include sitting on a bench, chatting near a table, leaning at a suitable surface or browsing a notice board. The configuration should describe the opportunity and its requirements.

| Setting | Purpose |
| --- | --- |
| ID and type | Stable reference and activity category. |
| Position and heading | Where the member should stand or sit and which way to face. |
| Capacity | Number of participants or available seats. |
| Activity reference | Verified scenario or animation ID, when available. |
| Duration range | How long a visit may last. |
| Weight and cooldown | Relative frequency and delay before reuse. |
| Object reference | Optional authored object ID or nearby object type. |
| Interaction anchor | Optional approach position and usable position for a seat or object. |
| Requirements | Whether the activity needs a specific object, a partner, a time window or a compatible model. |
| Fallback | Alternative activity or skip if requirements cannot be met. |

Treat sitting, leaning and using an object as separate capabilities. An animation at a coordinate may look plausible while failing to align with furniture. Mark a spot verified only after checking the location, animation and object alignment together. An existing world object can disappear when streamed out. The editor should allow a manual anchor when automatic object matching is unavailable.

### Social opportunities

- [ ] Define conversation spots with participant count, facing positions and duration range.
- [ ] Allow solo activities and paired or small group activities to have separate weights.
- [ ] Define whether a spot requires a partner or may fall back to a solo activity.
- [ ] Set minimum time between visits and maximum simultaneous participants.
- [ ] Allow optional social groups within a faction for future coordination.
- [ ] Reserve individual seats or participant slots in the configuration so later logic can prevent double booking.

These are scene settings. Selecting partners, reserving slots, synchronizing animations and recovering when a participant leaves are future runtime work. The SDK's in place scenario helper can start a scenario on one ped. It does not establish a coordinated conversation or prove that an object is being used.

### Activity schedule and atmosphere

- [ ] Offer optional time windows for daytime, evening or custom periods, with an all day default.
- [ ] Let profiles influence population targets, roaming and activity weights.
- [ ] Support a small set of named profiles such as quiet, normal and busy.
- [ ] Allow variation in pauses and activity duration to reduce synchronized movement.
- [ ] Keep weather restrictions optional until the target host's weather data is verified.

Use in-game minutes 0–1439 with inclusive starts and exclusive ends. A window from 22:00 to 02:00 crosses midnight. Reject equal endpoints and overlapping windows in one profile. Use an explicit all-day default if game time is unknown. The schedule selects preferences. Part 4's elapsed world time drives cooldowns and delays.

### Objects and decorations

Support two kinds of object references in the design.

- **Existing world objects** can be referenced by an authored position and expected type. They belong to the game. Never remove them during cleanup.
- **Mod owned props** can be optional decorations with a model ID, transform, visibility distance and ownership record. They require separate streaming and cleanup.

An existing object can add a `fixture` record containing exactly `model`, `headingRadians` and `scenario`. Use catalog identifiers for the model and scenario. The object's `position` is its origin. The activity references the object through `objectId` and supplies one aligned slot with the interaction position, heading and approach. Never store a handle, current occupant, lifetime or point token in this record. See [09.14 verification](../docs/phase09-fixtures.md) for matching and fallback rules. Live use still requires evidence for the specific placement and adapter.

Start with existing objects and manually placed activity anchors. Add mod owned props only after validating creation, streaming, placement and removal. The SDK exposes world pool queries and a body attached prop helper. Pool queries can be unavailable, and an empty result can mean the capability is missing. The body prop helper attaches objects to a ped, so it does not provide a general furniture interaction system.

## Example configuration

This is a proposed data format. Coordinates, distances, IDs and activity names are illustrative. They require in game verification before shipping.

~~~json
{
  "schemaVersion": 1,
  "id": "custom_harbor_courtyard",
  "revision": 1,
  "name": "Harbor Courtyard",
  "factionId": "custom_harbor",
  "boundary": {
    "type": "circle",
    "center": [120, -440, 14],
    "radius": 25,
    "minZ": 10,
    "maxZ": 20
  },
  "population": {
    "target": 6,
    "max": 9,
    "activationDistance": 90,
    "deactivationDistance": 120,
    "deactivationDelaySeconds": 10,
    "modelPool": "inherit_faction"
  },
  "spawnAnchors": [
    {
      "id": "courtyard_entry",
      "position": [118, -438, 14],
      "headingRadians": 0,
      "radius": 2,
      "capacity": 3,
      "weight": 1,
      "groundPolicy": "probe"
    },
    {
      "id": "courtyard_west",
      "position": [108, -444, 14],
      "headingRadians": 1.57,
      "radius": 3,
      "capacity": 3,
      "weight": 1,
      "groundPolicy": "probe"
    }
  ],
  "roaming": {
    "mode": "bounded_wander",
    "radius": 15,
    "pauseSeconds": [3, 12]
  },
  "activitySpots": [
    {
      "id": "conversation_corner",
      "type": "conversation",
      "position": [125, -440, 14],
      "capacity": 2,
      "durationSeconds": [15, 45],
      "weight": 2,
      "requiresPartner": true,
      "fallback": "skip"
    }
  ]
}
~~~

The two anchors provide six nominal places for six requested members. The cap of nine grants no extra anchor capacity. Actual spacing, model compatibility and ground checks can reduce six further. The conversation spot supports one pair and needs separate live alignment checks.

### Population allocation

1. Resolve the [Part 3 composition](3_npc_and_ai_type_presets.md#composition-and-reconciliation) against the current owner. Keep the authored target distinct from the number of currently eligible members.
2. Reserve anchor and global capacity together before issuing any live request. Count each binding once while creating, active, retiring or awaiting reconciliation. Count temporary previews against the same physical budgets. A logical member waiting for capacity holds no physical slot.
3. Preserve existing valid assignments. In the initial scheduler, give each active territory at most one new slot per pass, ordered by territory ID and rotating after the last grant. Break member ties by member ID and use only compatible anchors with remaining capacity. Cap passes per tick. A failed assignment records its cause and cannot spin.
4. Keep an anchor slot for the lifetime of the physical binding, including when roaming. A confirmed retirement releases it. An ambiguous request follows the [ownership gate](../docs/VISE_RESEARCH.md#ownership-gate). Activity reservations are separate. Give a shared physical spot one canonical territory and spot ID so both territories request the same seats.

**Offline checks.** At the example center Z, a point 25 units away is inside and a point 26 units away is outside. Both may activate the territory. At 90 units an inactive territory activates. At exactly 120 an active one stays active. Nine seconds beyond 120 followed by a sample at 120 resets the timer. Ten continuous seconds beyond 120 request one exit. With five global slots available, six eligible members yield at most five physical reservations and at least one shortfall.

## Validation and persistence

- Validate unique IDs, faction references, finite coordinates, bounds and capacities.
- Warn about overlapping territories. Let the player explicitly choose which territory owns a shared activity spot or whether the spot is shared.
- Warn when spawn capacity or activity capacity is lower than expected. Activity capacity can be lower than population when some members roam.
- Validate routes and spots against the boundary and height range. Flag missing objects and unverified scenarios.
- Apply the shared rotating allocator to overlapping activation areas. A member retains one home territory and one physical binding.
- Save authored data and schema versions through VISE storage. Store no live ped, object, blip or request handles.
- Keep built in definitions separate from user overrides. Migrate saved records and preserve the last valid data if a write fails.
- Import and export can follow the preset sharing feature in Part 1, with size limits and reference validation.

## VISE research and limitations

- `scripts/lib/world_nav.luau` provides `ZoneWatch`, distance math, ground probing and tracked map markers. Its zone watcher reports entry and exit with hysteresis. It does not implement territory ownership, polygons or population management.
- `scripts/lib/npc_director.luau` provides asynchronous spawn requests, tick based progress, ambient wandering, in place scenarios and cleanup. Spawn identification can be ambiguous near matching peds. A successful task call does not prove arrival or interaction.
- `scripts/lib/world_helpers.luau` provides optional pool snapshots and nearby entity queries. Use bounded queries for editor discovery. The pool bridge may be unavailable.
- `scripts/lib/anim_graph.luau` provides clip state transitions and events when animation capabilities exist. Coordinating several participants and object alignment still requires our own design.
- `scripts/lib/prompt_hub.luau` coordinates player interaction prompts. It does not coordinate NPC conversations or furniture use.
- `scripts/lib/debug_draw.luau` can draw points, boxes, spheres and lines for editor previews. Polygon outlines and editable handles would be our own UI layer.
- Verify scenario IDs, usable objects, seating positions and path traversal in the target game. No complete, verified activity catalog is included in the local SDK.

## Delivery order

1. Define territory records, faction references, built in data and validation.
2. Add circular boundary editing, spawn anchor placement and save/load.
3. Add population settings, roaming areas and route editing.
4. Define activity spots, social slots and schedules in the editor.
5. Verify representative locations and activity types in game. Add polygon editing and optional props as the supporting features become ready.
6. Integrate the runtime with Parts 3–5. Keep population previews disabled until the ownership gate is met.

## Acceptance criteria

- A player can duplicate a built in territory, assign a custom faction, edit its boundary and save it.
- The saved territory retains its anchors, population settings, routes and activity spots after reload.
- Invalid configurations show actionable errors and preserve the previous valid save.
- The editor displays boundaries and activity locations clearly and identifies unverified content.
- Preview cleanup affects only resources created by the preview.
- The configuration can express a location with a mix of roaming, solo activity and social activity without requiring every member to use the same spot.

## Sources

- [VISE gameplay libraries](https://github.com/letilav0/VISE/blob/v0.9.10/docs/gameplay-libs.md) documents NPC lifecycle and zone helpers.
- [VISE Luau cookbook](https://github.com/letilav0/VISE/blob/v0.9.10/docs/luau-cookbook.md) describes native calls and runtime patterns.
- Local SDK sources are the files named in the research section. Upstream links target VISE v0.9.10. The Harbor coordinates and activities have no live verification.
