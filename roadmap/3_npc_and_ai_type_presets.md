# 3. NPC and AI type presets

## Goal

Add reusable NPC presets and AI type presets to the faction system. Territory presets specify how many members of each type belong at a location. Members of the same type share recognizable visual features and consistent gameplay settings.

This document defines data, editor features and integration requirements. Detailed AI types and their behavior logic will have their own later documents.

## How the presets fit together

| Record | Owns |
| --- | --- |
| Faction preset | Identity, available NPC presets and faction defaults from Part 1. |
| NPC preset | A compatible model, clothing, wearable accessories and visual identity. |
| AI type preset | Gameplay attributes and a reference to a behavior profile. |
| Member type | A named combination of an NPC preset and an AI type preset within a faction. |
| Territory preset | The location and the requested count of each member type from Part 2. |
| Member record | A stable member ID and the selected member type, plus persistent changes when supported. |

For example, a faction may have a member type called Harbor Regular with a consistent blue jacket and cap. Several territories can reference that type with different population counts. A second type may share the same AI profile and use a different appearance.

[Part 1](1_factions_and_presets.md#identity-and-selection-rules) supplies approved model and look pairs. An NPC preset selects one pair and may narrow the variations. A member type connects that visual choice to an independent AI type. The [territory](2_faction_territories.md) references a member type in its owning faction. Do not copy an entire faction into each territory.

## Feature list

### NPC presets

- [ ] Create, duplicate, rename, edit and save a named NPC preset.
- [ ] Select a model and a compatible whole outfit or verified set of clothing pieces.
- [ ] Select wearable accessories and optional cosmetic props.
- [ ] Define the visual features that every member of this preset must share.
- [ ] Allow optional minor variations from an explicit compatible list.
- [ ] Preview the complete look and show missing assets or unsupported combinations.
- [ ] Reuse a preset across member types where the faction permits it.
- [ ] Keep built in presets read only and allow custom copies.

### AI type presets

- [ ] Create, duplicate, rename, edit and save a named AI type.
- [ ] Configure maximum health and initial health as gameplay attributes.
- [ ] Default to the game's native behavior. Allow an optional Kuku profile for specific supported adjustments.
- [ ] Reserve an optional normalized accuracy attribute for future gameplay design. Define its meaning and supported application before enabling it in the editor.
- [ ] Add optional attributes only when their units, valid range and runtime support are documented.
- [ ] Show which attributes are supported, unavailable or still awaiting integration.
- [ ] Keep AI type settings independent of model and clothing choices.
- [ ] Allow multiple member types to share one AI type preset.

### Faction member types

- [ ] Give each faction a list of named member types with stable IDs.
- [ ] Link each member type to an NPC preset and an AI type preset.
- [ ] Allow a member type to reference a small approved set of looks when the identifying features remain consistent.
- [ ] Show a preview and attribute summary together in the faction editor.
- [ ] Prevent removal of a referenced preset until its references are replaced or removed.
- [ ] Duplicate a member type for local changes without changing other types.

### Territory composition

- [ ] Add a list of member type IDs and counts to each territory.
- [ ] Allow an explicit fixed count for each type. The sum is the territory's target population.
- [ ] Validate counts as nonnegative integers and check the total against the territory maximum.
- [ ] Show requested, active and pending counts separately in future runtime diagnostics.
- [ ] Keep each member's type assignment stable across streaming and reload.
- [ ] Define how edits affect existing members. Start with an explicit refresh action for applying changed presets.
- [ ] Later, support optional time profiles or count ranges when fixed compositions work reliably.

## Visual consistency

The player should be able to recognize a type from its appearance.

- Mark key features as required, such as a particular outer layer, color scheme or accessory.
- Keep required pieces fixed for every member of that type. Select minor variations only from the preset's approved options.
- Use compatible model and outfit pairs. Different models can need different clothing pieces to achieve the same visual style.
- Choose a look when creating a member record and save the selection. Reapply it when the member returns.
- Give each type a preview of its required features and all allowed variations.
- If a required item is unavailable, use a named fallback look and flag the mismatch. Do not silently substitute an unrelated look.
- Treat visual recognition as a design goal that needs in game review across distance, lighting and animation.

## Attribute definitions

| Field | Proposed meaning | Validation |
| --- | --- | --- |
| `maxHealth` | Maximum health for the member. | Positive integer within a verified host range. |
| `initialHealth` | Health on first creation. | Positive integer at or below maximum. Define separately how saved health is restored. |
| `behaviorProfileId` | Defaults to `vanilla_default`, which leaves the game's behavior in control. Optional Kuku profiles define limited adjustments. | Must be a supported profile. |
| `accuracy` | Optional abstract gameplay rating on a 0 to 1 scale. | Finite number in range. Keep disabled until the intended semantics and host support are verified. |
| `npcPresetId` | Reference to the visual preset in a member type. | Must exist and have a compatible look. |
| `aiTypeId` | Reference to the AI type preset in a member type. | Must exist. |

Omit both health fields to inherit the game's values. In the first version require them together for an override. Validate the verified range and readback capability before enabling the override. Apply the maximum first, confirm it, then set and verify current health. If either fails, report exactly what changed and suspend further writes until reconciliation. A member's first initialization, later restoration and explicit editor refresh are distinct operations.

Record initialization once per logical member. Restore only a confirmed saved value within the supported range and eligible member status. If the saved value is unknown, leave the current value untouched and report the gap. Never reset to full on every stream-in or silently increase an existing member's health on a preset edit. Keep `accuracy` absent while its meaning and host support are unresolved.

## Example data

Apply this offline fixture to the revision 1 Harbor records in Parts 1 and 2. Add the two named presets, set `memberTypes` on the faction and set `composition` inside the existing population. Each patch requires its expected revision and advances the edited record to revision 2. Other fields, including both anchors, stay intact. The default look makes no promise about a blue jacket.

~~~json
{
  "schemaVersion": 1,
  "npcPresets": [
    {
      "id": "harbor_regular_look",
      "revision": 1,
      "name": "Harbor Regular Look",
      "model": "a_m_y_skater_01",
      "lookId": "default"
    }
  ],
  "aiTypes": [
    {
      "id": "regular_profile",
      "revision": 1,
      "name": "Regular Profile",
      "behaviorProfileId": "vanilla_default"
    }
  ],
  "factionPatch": {
    "id": "custom_harbor",
    "expectedRevision": 1,
    "memberTypes": [
      {
        "id": "harbor_regular",
        "name": "Harbor Regular",
        "npcPresetId": "harbor_regular_look",
        "aiTypeId": "regular_profile"
      }
    ]
  },
  "territoryPatch": {
    "id": "custom_harbor_courtyard",
    "expectedRevision": 1,
    "composition": [
      { "memberTypeId": "harbor_regular", "count": 6 }
    ]
  }
}
~~~

The target and composition total must agree. If the global population budget or valid spawn anchors cannot satisfy the requested count, keep the composition request and report the shortfall. Do not silently replace a missing type with another type.

### Composition and reconciliation

- A member type ID is scoped to its faction. NPC presets and AI types each have their own catalog. Resolve and pin the faction, NPC and AI revisions when creating a member. Match `model` and `lookId` to the faction pool. If present, `variationIds` name approved additional look IDs on that same model. Every option must meet `requiredFeatures` and all local restrictions.
- For a typed population, require distinct member type IDs and nonnegative integer counts. Compute the target from the sum and reject a conflicting stored target. `modelPool: "inherit_faction"` defines allowed combinations. It never authorizes a second draw that overrides a selected type. An absent composition retains Part 2's untyped pool selection.
- Preserve legacy IDs and resolved selections during migration. Assign an untyped member to a type only with an unambiguous match or explicit choice. Validate both patches and all references together on a copy. A stale faction or territory revision rejects both patches.
- Allocate member IDs once from a persisted world counter. Keep `homeTerritoryId`, `factionId`, optional `memberTypeId`, selected model and look, pinned revisions and status. On a count increase, reuse retained eligible members of the type before creating new records. On decrease, retire unreserved surplus in descending creation order. Defer reserved members until [Part 5](5_modular_event_system.md) releases them. Preserve history and never recycle IDs.
- A transfer in [Part 4](4_persistent_faction_conflicts.md) needs a compatible composition for the new owner. If none is supplied, mark the population pending and show the missing mapping. Existing members retain their own faction. Never resolve an old local type ID under a new faction by spelling alone.

**Offline check.** Create six Harbor Regular records, reserve the newest pair for an event, then lower the target and count to four. The two newest unreserved records retire. Repeating the same reconciliation or reloading the same checkpoint creates no new members and keeps the pair's IDs intact.

## Editor and validation

- [ ] Add separate lists for NPC presets, AI types and faction member types.
- [ ] Show references and affected territories before saving changes to a shared preset.
- [ ] Offer duplicate for editing a single faction or territory without altering other references.
- [ ] Preview the look and display required features and variation options.
- [ ] Show the territory's count per member type and total against its cap.
- [ ] Reject missing references, duplicate IDs, invalid health values and invalid counts.
- [ ] Preserve built in definitions and store versioned custom records through VISE storage.
- [ ] On load, report missing catalog entries and retain the last valid configuration.
- [ ] Plan schema migration from Part 1's model and look pools and Part 2's inherited population settings.

## Runtime integration requirements

- Resolve the territory composition into stable member records. Apply the chosen appearance and supported attributes after a confirmed spawn.
- Require the [ownership gate](../docs/VISE_RESEARCH.md#ownership-gate) before any live creation or mutation. The stock director can modify a candidate before the callback. Track physical requests against both local and global limits.
- Keep the desired settings and the observed live state separate. Record an application failure and use the documented fallback.
- Apply shared visual requirements consistently. Store a variation as the resolved `lookId` and keep temporary fallbacks separate.
- On reload, discard old runtime bindings. Reapply the saved selection only to an independently confirmed replacement. If only the appearance job fails, retry that job on the same verified binding.
- Keep the behavior profile reference separate from game task state. Let the game retain its normal decision logic by default. Apply only explicitly configured, supported adjustments.
- Treat Kuku behavior profiles as optional settings layered over native behavior. Document which settings are inherited, which are overridden and when each override ends. Leave unspecified settings alone.
- When a temporary Kuku task ends or loses its context, release our task ownership and allow normal game behavior to resume where supported. Avoid continually reissuing tasks.
- Treat native group membership and relationship groups as distinct concepts. Neither replaces our persistent faction or member IDs.

## VISE findings

- `scripts/lib/vise_helpers.luau` includes `set_entity_health` and relationship group helpers. Its health helper reports whether the call succeeded. Read back values and verify actual effects in the game.
- The public C++ wrapper in `include/vise_game.hpp` lines 617–654 exposes health and maximum health accessors. A Luau integration for setting maximum health needs verification against the installed native ABI.
- VISE distinguishes a live ped group handle from a 32-bit relationship group hash. Relationship settings can affect the wider game. Scope changes carefully and record ownership of any resources.
- `npc_director` provides spawn lifecycle and basic ambient tasks. `anim_graph` provides animation state transitions. Neither is a complete faction AI type system.
- No verified interface for replacing a vanilla NPC behavior tree was found in the inspected SDK. See [the research notes](../docs/VISE_RESEARCH.md#vanilla-ai-and-behavior-trees).

## Behavior direction

Kuku will usually build on the game's existing NPC behavior. Start with `vanilla_default` and add small, optional adjustments as their support is verified. A profile can describe the desired ambient activity or a temporary task and its duration. The detailed profiles will be designed later.

The editor should show inherited settings and explicit overrides. A missing or unsupported override falls back to the vanilla default with a diagnostic. Preserve the member's configured attributes and visual identity independently of any temporary task.

We will only consider a larger custom decision layer for a specific requirement that native behavior cannot cover. Any such layer needs a documented reason, a clear ownership boundary and a path back to normal game behavior.

## Delivery order

1. Define IDs, references and versioned data for NPC presets, AI types and member types.
2. Add built in definitions and custom preset editing with previews.
3. Add territory composition counts and validation.
4. Verify health and appearance application on the target host.
5. Design the behavior profiles and any additional supported attributes in later documents.

## Acceptance criteria

- A player can duplicate a preset, change its look or attributes and save it.
- A territory can request a specific count of each faction member type.
- Members retain the recognizable features and selected variations of their type after respawn.
- Shared edits show affected references and require an explicit refresh for existing members.
- Unsupported attributes and failed appearance applications are visible in diagnostics.
- Saved custom presets and composition counts survive reload.
