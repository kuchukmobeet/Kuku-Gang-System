# Phase 10 · Offline authoring walkthrough

The [menu harness](../tests/phase10.luau) uses the shipped menu callbacks and a controlled clock, storage and UI bridge. The tests also check that the bundled example matches all six design fixtures. All sample coordinates, assets and weights are for offline work. Live preview remains disabled.

1. Create a new world. Under Presets choose Duplicate Harbor Crew. Adjust weights, choose a model-owned default, or use the character slider, Append and Backspace to edit the name. Save faction. Invalid model pools disable Save. New faction creates a separate editable model pool. Copy faction produces a new ID. Deletion is guarded by references.
2. Duplicate Harbor Courtyard. Center edits translate dependent points. Distances are game units, headings are radians, windows are minutes of day and dwell is in seconds. Edit anchors, routes or social slots. Align slots explicitly to supply approach and facing. Preview anchors allocates only an isolated logical ledger. Cancel, suspend, save or 300 ticks retires it. Save territory.
3. Link Harbor member types. Use the original model and target of six for this fixture. Inspect shared preset references and the per-member refresh summary before refreshing. Members keep existing revisions until explicitly refreshed.
4. On Automation choose Assign routine. This applies a policy to the owning faction. Schedule 80% provides a one-minute observation. With no gameplay adapter use Step offline 5 seconds to run the decision clock. An ordinary tick processes queued admission. Request the same corner manually to see a seat-busy deferral. Inspector shows receipts, claims, exclusions and the latest decision. Replay latest choice uses the immutable pre-choice state kept in this session. Advance 30 seconds and allow completion to run. Inspector retains the outcome after receipt retirement.
5. Save now, suspend and open the same slot. Confirm the name, revision, roster, claims and cooldown. A save rejection leaves the slot dirty. An admission failure retains the draft. A new session invalidates old commands and previews.

## Territory capacity and schedules

Revision `3d11888`, Windows x64 VISE Offline 0.1.0, 2027-01-01. The [editor tests](../tests/phase10.luau) passed with 3,639 assertions in each of two fresh VMs and 928 runner checks across the complete suite.

- Edit minimum, target or typed counts, cap, pause range and movement. The cap slider offers up to 128 members or an existing larger value. This is an editor range, not an approved live population limit. Choose stationary activity, bounded wander or a route. Toggle a social spot between paired conversation and independent rest.
- Set a schedule in minutes of day. Choose a profile name and target. The editor warns when a fixed roster overrides scheduled counts. In the test a target of seven with six anchor slots was short by one. The overnight busy profile required nine, raising the peak shortage to three. Its name and values survived a checkpoint round trip.
- Global slots come from the current world's shared placement ledger. Pending, active, retiring and uncertain reservations each consume one slot. The dispatched count identifies requests passed to a live-mode adapter, including uncertain outcomes. It cannot establish successful creation. Logical preview reservations remain separate.
- Simulated dispatch accepted one request, left one uncertain and refused one. The editor displayed two slots in use, one free and zero active. A subsequent logical reservation changed total usage without increasing dispatched usage. Departure updated the display immediately. A suspended, reopened or changed world reported unavailable until fresh placement data existed.

## Pending live work

The shipped director does not enable live placement. The readout labels the site and coordinates in the menu. Confirm the editor's counters against the shared placement ledger during actual game dispatch and retirement before closing 10.11. An in-game map label, readback errors, verified clothing catalog and applied look inspection remain open. Profile edits are limited to locally supported fields. A vanilla profile stays vanilla. The conflict control starts an abstract test encounter with no live participants. The offline example has one model-default look. No verified outfit is bundled.

The VISE test host stops callbacks above 120,000 steps. Separate reload and completion tests use separate callbacks. Repeated field names now use a bounded cache during storage measurement. For larger worlds the integration workload and capacity limits still apply.
