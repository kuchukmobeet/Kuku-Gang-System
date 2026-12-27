# 03. Territory geometry, capacity and activity data

[Milestone tracker](00_tracker.md) · Previous [02 · Factions, model catalogs and saved looks](02_factions.md) · Next [04 · Member types, attributes and population reconciliation](04_members.md)

**Outcome**  Describe a populated location with reliable boundaries, placement and activity capacity.

**Dependencies**  Phase 2 faction records. Use simulated player coordinates.

**Design references**  [Part 2](../../roadmap/2_faction_territories.md) · [VISE evidence](../VISE_RESEARCH.md)

## Location and activation

- [x] **03.01** Create stable territory IDs with initial owner, label, display options, circle, height range and local overrides. Keep current ownership in world state.
- [x] **03.02** Validate finite coordinates, positive radii, ordered height limits and heading units. Test two overlapping floors with identical XY positions.
- [x] **03.03** Implement the Part 2 entry, exit and delay rules. Trace positions immediately below, at and beyond each boundary.
- [x] **03.04** Cancel a pending exit on reentry. Feed invalid player coordinates and verify no fabricated exit or new activation.
- [x] **03.05** Implement the documented priority for overlapping activations. Allocate shared capacity deterministically and report any shortfall.

## Placement and population

- [x] **03.06** Validate minimum, target and maximum counts. Include pending and uncertain arrivals in physical capacity checks.
- [x] **03.07** Resolve enabled anchors by ID, weight, heading, radius, floor, spacing, access policy and capacity. Limit attempts per placement.
- [x] **03.08** Create an occupancy ledger. Reserve before dispatch and release once on proven failure or confirmed departure.
- [x] **03.09** Mark authored, exact, approximate and fallback heights distinctly. Require separate ground, floor and traversal checks for live placement.
- [x] **03.10** Exercise a location requesting six members with only three usable slots. Report three unplaced members without creating substitutes.

## Movement and social configuration

- [x] **03.11** Validate bounded roaming, ordered routes, pauses, endpoint styles and the return policy. Reject unreachable references and invalid durations.
- [x] **03.12** Model activity spots with participant slots, duration, cooldown, object requirements, approach and facing positions. Validate a two-person conversation.
- [x] **03.13** Define schedule selection across midnight, a default on unknown time and gradual target changes. Keep weather filters conditional on validated data.
- [x] **03.14** Separate existing objects from owned decorations. Invalidate missing objects and release reservations without deleting world furniture.
- [x] **03.15** Track polygon geometry, interior matching and optional props as extensions. For polygons test edges, self-intersections and height overlap before enabling.

## Milestone proof

- [x] **03.16** Load Harbor Courtyard. Confirm two anchors of capacity three meet target six, maximum nine and a conversation capacity of two.
- [x] **03.17** Replay the Harbor activation trace using 90 and 120 units and a ten-second exit delay. Verify one activation and one retirement after sustained exit.
- [x] **03.18** Save, reload and compare anchor IDs, routes, spot configuration and ownership references.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 03.01–03.04, 03.17 | 8c181b2, Windows x64, VISE Offline Luau 0.1.0 | Both sessions passed 483 Luau assertions each. Editing the initial owner preserved world ownership. Tested two floors, all thresholds and invalid samples. One entry at 90 and one retirement after 10 continuous seconds beyond 120. | Run `node tests/run.mjs` · [Territory, geometry and activation tests](../../tests/phase03.luau) |
| 03.05–03.10 | 0806be3, same offline command and SDK | Each session passed 563 Luau assertions. Grants rotated across overlapping sites. Pending, uncertain, preview and retiring bindings consumed capacity. Wrong-floor checks stopped at eight attempts. Disabling one Harbor anchor left exactly three of six requests unplaced. | [Overlap, placement, capacity, probes and shortfall tests](../../tests/phase03.luau) |
| 03.11–03.15 | 9cdfb6e, same offline command and SDK | Each session passed 676 Luau assertions. Covered bounded movement and route failures, paired seats, midnight scheduling, gradual targets, weather gating and missing furniture. Polygon edges, crossings and height overlap passed offline. Runtime polygons, interiors and decorations remain disabled. | [Movement through extensions](../../tests/phase03.luau) |
| 03.16, 03.18 | 19cc047, clean worktree, Node 24.24.0, same SDK | Six reservations across two anchors, maximum nine and two social slots. Reopened the full enriched record and compared ownership, routes, spots and anchor IDs across fresh VMs. Each session passed 697 Luau assertions and the runner passed 187 checks. | [Run record and negative control](../phase03.md) |
