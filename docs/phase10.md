# Phase 10 · Offline authoring walkthrough

The [menu harness](../tests/phase10.luau) uses the shipped menu callbacks and a controlled clock, storage and UI bridge. The tests also check that the bundled example matches all six design fixtures. All sample coordinates, assets and weights are for offline work. Live preview remains disabled.

1. Create a new world. Under Presets choose Duplicate Harbor Crew. Adjust weights, choose a model-owned default, or use the character slider, Append and Backspace to edit the name. Save faction. Invalid model pools disable Save. New faction creates a separate editable model pool. Copy faction produces a new ID. Deletion is guarded by references.
2. Duplicate Harbor Courtyard. Center edits translate dependent points. Distances are game units, headings are radians, windows are minutes of day and dwell is in seconds. Edit anchors, routes or social slots. Align slots explicitly to supply approach and facing. Preview anchors allocates only an isolated logical ledger. Cancel, suspend, save or 300 ticks retires it. Save territory.
3. Link Harbor member types. Use the original model and target of six for this fixture. Inspect shared preset references and the per-member refresh summary before refreshing. Members keep existing revisions until explicitly refreshed.
4. On Automation choose Assign routine. This applies a policy to the owning faction. Schedule 80% provides a one-minute observation. With no gameplay adapter use Step offline 5 seconds to run the decision clock. An ordinary tick processes queued admission. Request the same corner manually to see a seat-busy deferral. Inspector shows receipts, claims, exclusions and the latest decision. Replay latest choice uses the immutable pre-choice state kept in this session. Advance 30 seconds and allow completion to run. Inspector retains the outcome after receipt retirement.
5. Save now, suspend and open the same slot. Confirm the name, revision, roster, claims and cooldown. A save rejection leaves the slot dirty. An admission failure retains the draft. A new session invalidates old commands and previews.

## Pending live work

The installed host has no verified menu bridge, player position or entity ownership. The readout labels the site and coordinates in the menu. An actual in-game map label, live population counters, readback errors, verified clothing catalog and applied look inspection need Phase 9. Profile edits are limited to locally supported fields. A vanilla profile stays vanilla. The conflict control starts an abstract test encounter with no live participants. The offline example has one model-default look. No verified outfit is bundled.

The VISE test host stops callbacks above 120,000 steps. Separate reload and completion tests use separate callbacks. Repeated field names now use a bounded cache during storage measurement. For larger worlds the integration workload and capacity limits still apply.
