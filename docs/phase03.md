# Phase 03 · Territories

[Checklist](roadmap/03_territories.md) · [Part 2 design](../roadmap/2_faction_territories.md) · [Offline scenarios](../tests/phase03.luau)

## Harbor Courtyard

The runner loads the original revision 1 JSON before applying the Part 3 composition patch. At the example center, six supplied members received six logical reservations, three at each anchor. The population cap of nine did not add physical places. With one anchor disabled, three members stayed unplaced. With both anchors and only five global slots, one stayed unplaced.

| Simulated observation | Result |
| --- | --- |
| 25 and 26 units from center at Z 14 | Inside and outside the authored circle respectively. |
| 90.01 then 90 units | Inactive, then one activation request. |
| Exactly 120 units | Remains active. |
| Nine seconds above 120 followed by 120 | Resets the pending exit. |
| Invalid coordinates during another pending exit | Keeps the active state, clears the timer and defers placement. |
| 9,999 then 10,000 continuous milliseconds above 120 | Grace, then one retirement request. Continued distance emits no duplicate. |
| Same XY on a separate floor | Height limits distinguish the two sites independently of horizontal distance. |

The conversation has two logical slots for one pair. Harbor supplies no precise seat transforms. Its slots stay unaligned. A separate test adds two approaches, positions and headings, an ordered route and a night schedule before saving and reopening. The complete territory row matched after reload. Both fresh VMs also matched on owner references, anchor IDs, routes and spot data.

## Authoring and ownership

[Territories](../packages/kuku/scripts/lib/territories.luau) validates immutable definitions before the [world coordinator](../packages/kuku/scripts/lib/world.luau) commits them. The first save initializes `owners[id]` from `factionId`. Later initial-owner changes leave current ownership intact. Both factions remain referenced. A local model pool or anchor restriction can narrow the faction catalog. An edit that removes a required look is rejected.

The [sandbox menu](../packages/kuku/scripts/lib/ui.luau) can duplicate **Tideworks Quay**, assign an existing custom faction, set the radius and target, and warn about limited anchors or overlapping activation areas. This fictional template reuses illustrative Harbor coordinates. It is an unverified starting point. Shrinking the radius to five puts a waypoint outside the circle and preserves the rejected draft. Changing it to twenty allows the retry. The fake UI verified this flow without native calls. The detailed map, route and activity editors remain in [Phase 10](roadmap/10_editors.md).

## Allocation rules

[Geometry](../packages/kuku/scripts/lib/geometry.luau) separates containment from activation. The caller supplies a point, eligible member lists and world time. [Placement](../packages/kuku/scripts/lib/placement.luau) preserves existing reservations and sorts sites and members by ID. One pass grants at most one slot per site, starting after the last successful site. The caller chooses up to eight passes per tick. A failed member is attempted at most once per tick.

- Enabled compatible anchors with free slots rank by the next occupancy divided by weight. Lower scores win. Anchor ID breaks ties. Zero weight excludes an anchor.
- Each placement tests at most eight points across eligible anchors. It tries centers first, then bounded offsets. Default spacing is one world unit. Only explicitly marked external access points may lie beyond the circle.
- Pending, uncertain, active, retiring and preview bindings count against physical limits. Previews do not satisfy resident demand. Reserve before dispatch. A proven failure or confirmed departure frees the exact token once. An ambiguous dispatch retains capacity.
- Authored, exact, approximate and fallback heights remain distinct. The simulated live gate requires exact ground evidence, a matching floor and a traversable location. The gate alone cannot authorize NPC creation. [Live ownership and navigation](roadmap/09_live.md) still require game verification.

## Movement, activities and schedules

[Activities](../packages/kuku/scripts/lib/activities.luau) validates stationary activity, bounded wander and ordered routes with loop, reverse or stop endpoints. A route can request a return anchor or external access. Offline checks reject missing references, invalid waits and known unreachable points. Actual pathfinding and animation alignment remain unverified.

Each spot defines its participant capacity, duration, cooldown and object requirement. The offline reservation model claims all requested slots together. Missing or mismatched existing objects invalidate their claims without deleting furniture. Decorations can be described but cannot be activated. Polygon authoring checks cover edges, crossings and height overlap. Polygon activation, interior matching and owned decoration placement remain disabled.

Time windows include their start and exclude their end. The sample night window covers 22:00 through 01:59. Unknown time selects the all-day target. Weather-specific windows require verified observations. The offline default changes the requested population by one per elapsed world second. This rate, the placement limits and the template are provisional. Actual activity execution and coordinated event claims belong to [Phase 07](roadmap/07_events.md).

## Verification record

Implementation `19cc047` ran from a clean detached Git worktree on Windows x64 with Node.js 24.24.0 and VISE Offline Luau 0.1.0. See [SDK setup](../README.md#offline-tests) and run `node tests/run.mjs` from the repository root.

- Fixture revision `c08e6f11e2c2859e`, seed 42. The original package loaded. Each of two fresh sessions initialized 12 modules and passed 697 Luau assertions across Phases 01–03.
- All 187 runner checks passed, including exact comparisons of normalized snapshots, facts, random streams, Harbor selection and courtyard data. Exit code was 0. The worktree stayed clean.
- For a negative control, the temporary checkout expected seven courtyard placements. Scenario `courtyard` reported six for check `placed` and exited 1. The test change was restored.

These are offline results using in-memory saves and simulated observations. No GTA session, live NPC spawn or persistent storage write was required.
