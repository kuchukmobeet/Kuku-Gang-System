# Phase 02 · Faction presets and saved looks

[Checklist](roadmap/02_factions.md) · [Design](../roadmap/1_factions_and_presets.md) · [Offline tests](../tests/phase02.luau)

## What works

The offline sandbox can load the original Harbor faction, duplicate an included concept, edit a custom definition and select a compatible appearance for a logical member. It keeps an immutable in-memory save. Closing the host discards that save. [Phase 05](roadmap/05_checkpoints.md) adds durable checkpoints.

The draft menu lists both concepts, duplicates them into the current world and edits model weights. To exercise rejection, set the only weight to zero and save. The draft stays open with the validation issue. Restore a positive weight to save. The fake menu bridge covers this editing path offline. Full text, model and wardrobe controls belong to [Phase 10](roadmap/10_editors.md).

### Candidate presets

| ID | Visual requirement | Status |
| --- | --- | --- |
| `tideworks` | Teal dock jackets, pale work trousers, boots | Untested concept, offline only |
| `ember_lane` | Orange racing vests, black denim, low shoes | Untested concept, offline only |

These fictional names and styles are proposals. The concept model IDs are placeholders. No combination has been verified for live selection. A custom verification label cannot enable native work. Harbor uses the illustrative model from Part 1, which timed out in the [earlier experiment](VISE_RESEARCH.md#live-experiment-26-december-2026). A model default records the absence of an override. It cannot guarantee identical randomized clothes on respawn.

## Definition and selection

[Catalog](../packages/kuku/scripts/lib/catalog.luau) compiles a draft into a frozen copy. Model keys and look IDs use lowercase ASCII letters, numbers, dashes and underscores. A look belongs to a single model. A repeated look ID across models is valid. The model hash field preserves a `0x` prefix and 16 hex digits. Outfit, item and variant hashes carry eight hex digits.

Each model and look carries its own declared revision, source, build, verification status and conflicts. Omitted revisions start at one. Omitted provenance is marked custom, unknown build and untested. The faction revision advances at each save. Source revisions describe the referenced catalog content. The saved selection also pins the resolved look and variation.

Pool order follows stable IDs. A filter can exclude incompatible pairs before drawing. Models with no remaining looks drop out. A draw at a cumulative boundary belongs to the next positive interval. An assignment consumes one model draw and one look draw from the appearance stream. A shortfall or failed batch consumes none. Use `Catalog.liveAllowed` for live eligibility. It excludes every current candidate.

## Commands and ownership

Use [Factions.command](../packages/kuku/scripts/lib/factions.luau) with a menu snapshot and submit through [the queue](../packages/kuku/scripts/lib/ui.luau). For example, this submits a duplication using the current session and world revision.

```luau
local Factions = require("@/factions")
app:menu(function(view, submit)
    submit(Factions.command(view, "duplicate", "tideworks", {name = "East Dock"}))
end)
```

| Action | Payload and result |
| --- | --- |
| `save` | Supply a complete `draft` at revision one for a new ID or at the current revision for edits. A stale or invalid save leaves the original and draft intact. |
| `duplicate`, `rename` | A copy receives a fresh ID and revision one. Renaming preserves the ID. Built-ins are read only and excluded from saved definitions. |
| `assign` | Supply a list of new IDs in `members`. Each appearance gets a world row keyed by `appearance_` plus the member ID. Member IDs can use up to 69 characters. |
| `refresh` | Resolve the selected members’ existing model and look keys against the current definition, without new draws. Missing keys reject the whole operation. |
| `reroll` | Sample the selected members again. A one-choice pool can produce the same result. |
| `delete` | Block in-use deletion unless a compatible `replacementId` resolves all dependent selections. Move all supported references and retire the old ID in one commit. Other record kinds block deletion until their own migration exists. |

[Appearance](../packages/kuku/scripts/lib/appearance.luau) keeps logical jobs and reported results outside the save. An explicit refresh advances the selected generation and cancels prior work. The pending token, current session and immutable row must still match at completion. A confirmed fallback displays “Original model appearance” without replacing the desired look. An unknown result never claims a successful fallback.

Preflight keeps the current head, skin, hair, eyes and body data when supplied. It rejects missing variants, body edits, duplicate slots, model mismatches, slot restrictions and declared conflicts. Accessory and cosmetic attachment gates are separate and disabled. The default owned prop budget is zero. The test uses a one-object budget to verify stale releases cannot reclaim a new reservation. Native application and visual confirmation remain [Phase 09](roadmap/09_live.md) work.

## Verification

Implementation `6afcfda` ran in a clean detached Git worktree on Windows x64 with Node.js 24.24.0, VISE Offline Luau 0.1.0, fixture `c08e6f11e2c2859e` and seed 42. From the root, follow the [SDK setup](../README.md#offline-tests) and run `node tests/run.mjs`.

- The unmodified package loaded. Each of two fresh instrumented sessions initialized eight modules and passed 407 Luau assertions across both phases. The runner passed 144 assertions and returned exit code 0.
- Both runs matched on the normalized world, ordered facts, streams and reopened Harbor member. Revision 1 yielded `dock_1`, `custom_harbor`, `a_m_y_skater_01`, `default`, variation `base`. Reopening created a new session without advancing the stream.
- Removing the final model returned `empty-models`. Revision 1 and the unsaved name “Unfinished” survived. A corrected draft advanced to revision 2.
- Refreshing member A moved its variation from teal to orange at generation 2. Member B stayed teal. A late completion for A failed while the new job and B’s original job remained valid.
- The worktree was clean before and after testing. Changing the expected refresh source revision from 2 to 3 in the temporary test produced exit code 1 with scenario `refresh`, check `new-source` and observed value 2. The temporary change was restored.
