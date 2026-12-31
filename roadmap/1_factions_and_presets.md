# 1. Factions and gang presets

## Goal

Players can select an included faction preset or create, edit, duplicate and save their own. A faction defines its identity and a pool of compatible character models and looks. Members can share a recognizable style while retaining variation.

This is a proposed feature design based on the local VISE SDK and the VISE cookbook. The appearance workflow still needs verification in our target game host. In this roadmap, gear means wearable accessories and attached cosmetic props.

## How the six parts fit

| Part | Owns | Supplies to the next layer |
| --- | --- | --- |
| 1. Factions | Identity and approved model/look combinations | Stable IDs and weighted choices |
| [2. Territories](2_faction_territories.md) | Authored boundaries, initial owner and capacity | A location and a population request |
| [3. NPC and AI presets](3_npc_and_ai_type_presets.md) | Visual presets, AI settings and type counts | Resolved member records |
| [4. Persistence](4_persistent_faction_conflicts.md) | World clock, checkpoints, conflict progress and territory ownership | Versioned world observations and results |
| [5. Events](5_modular_event_system.md) | Request admission, reservations and event lifecycle | Accepted commitments and confirmed changes |
| [6. Faction decisions](6_faction_action_ai.md) | Preferences, selection and memory | Proposals submitted to Part 5 |

The Harbor examples form one offline fixture. Start with a faction and a territory, then apply the typed composition in Part 3. Save an explicit Kuku world using Part 4. Use Part 5 to admit a routine event and Part 6 to produce its request. The pure-data path can be tested without spawning a character.

## What the research tells us

### Models and looks

- A ped model is the underlying character model. A look is the appearance applied to a ped. Keep the model and its compatible outfits together in the catalog.
- The SDK's `npc_director` requests a model, waits for streaming, queues creation and searches for the resulting ped. It provides nonblocking `Director:spawn_async` and requires `Director:tick(dt)` to advance it. It can change a nearby same-model ped before notifying the caller. Follow the [ownership gate](../docs/VISE_RESEARCH.md#ownership-gate) before enabling live creation or preview.
- Model hashes are 64-bit values represented as hex strings in Luau. The SDK uses `vise.mm3_64` for model names. Item and outfit identifiers often use 32-bit hashes. Store each in its proper form and never convert arbitrary 64-bit hashes to Luau numbers.
- The game uses outfit collections. A collection copied from a ped includes body items as well as clothing, including head, skin and hair. Preserve body items when changing clothes. A full copy can change the target's appearance substantially.
- VISE documents requesting a model's own outfit with `VISE::_REQUEST_MODEL_OUTFIT`, polling `MISC::_HAS_OUTFIT_REQUEST_LOADED`, then releasing the request. The outfit hash must belong to that model. Many models may share an outfit name but have different pieces.
- Pieces must be streamed before a collection accepts them. Requesting a model alone does not establish that all its outfit pieces are ready. A request can be refused. Release only requests and collections our mod created.
- `VISE::_GET_OUTFIT_COLLECTION_ITEM` can read the packed variant and item pairs from a collection. The cookbook describes checking tags by removing tagged items from a temporary collection. Tags can overlap or be absent. There is no proven complete catalog of all compatible clothing in the supplied SDK.

### Applying clothing

The [v0.9.10 cookbook](https://github.com/letilav0/VISE/blob/v0.9.10/docs/luau-cookbook.md) demonstrates dressing the player. The proposed NPC adapter would follow this sequence on the script tick after ownership is verified.

1. Check native availability and validate the target ped.
2. Request the model outfit if required and wait for it to load. Reject a zero request. Streaming the outfit makes pieces available. A catalog entry must still specify the intended pieces or a verified collection source.
3. Create a collection with `MISC::_REQUEST_OUTFIT_COLLECTION` and copy the target's current outfit with `MISC::_COPY_PED_OUTFIT_TO_COLLECTION`.
4. Insert compatible streamed pieces with `MISC::_INSERT_OUTFIT_COLLECTION_ITEM`. Check each result. Preserve body pieces and avoid conflicting clothing in the same slot.
5. Check acceptance of `VISE::_LOAD_OUTFIT_COLLECTION`, get the appearance request via `MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION` and poll until loaded. Recheck the binding, then check the boolean result of `INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED`. Track visual verification separately.
6. Release an owned collection once after application or on failure, timeout, cancellation or reload. Its appearance request belongs to the collection. Release an accepted model-outfit request separately after the last piece insertion. Leave borrowed collections alone. Native cleanup is unavailable at shutdown.

The cookbook reports successful in-game examples for build 1.0.2.1. That is upstream evidence. We have not run this workflow in our game. Native availability and compatible pieces must be checked on the installed build.

### What the wardrobe shop does

The local `scripts/lib/wardrobe_shop.luau` registers clothing items and store entries, with player ownership and equip handling. Its equip path obtains the player ped and inventory, checks protagonist restrictions and may schedule a collection load. It is not a general `equip arbitrary NPC` API.

The shop copies a template item's worn mesh and icon. The `model`, `drawable` and `texture` fields on a registered item are metadata in the helper and do not create new meshes. The helper's successful equip return can precede completion of its asynchronous outfit job. Do not use it as proof that an NPC is dressed.

For our first release, use a dedicated NPC appearance adapter around the documented collection workflow. Start with verified whole outfits per model. Add individual pieces only when compatibility and visual results are established. A game-style drawable index from older GTA titles is not a portable outfit identifier.

### Accessories and gear

- Hats, glasses, watches, necklaces and similar items may be part of an outfit collection when the game supplies compatible pieces.
- For cosmetic objects outside the wardrobe, `scripts/lib/body_prop.luau` attaches a streamed object to a bone. It supports position and rotation offsets and calibrates bone axes. The helper has its own streaming, attachment and cleanup lifecycle.
- Attached props are separate entities. Budget them, validate attachment and remove owned objects when a member despawns. The helper notes that a late-created object can outlive a cancelled request or script unload. Avoid treating a successful request as proof of attachment.
- For [delayed prop creation](../docs/phase09-object-gates.md#delayed-prop-creation), keep the reservation until the exact request fails without an object or disposal is independently confirmed. Drain late arrivals before retiring the member. Use a fresh token for each attempt.
- Start with outfit accessories. Offer attached props as a later feature after checking performance, clipping, movement and cleanup. Custom mesh creation and streaming require a separate asset workflow.

## Feature list

### Included faction presets

- [ ] Ship several fictional presets with stable IDs, display names, colors and descriptions.
- [ ] Give each preset a curated model pool and one or more verified looks per model.
- [ ] Support a default look and optional weighted variations. Keep combinations tied to compatible models.
- [ ] Mark shipped presets as built in. Let players duplicate them into editable custom presets.
- [ ] Include a safe fallback for missing models or unavailable outfits. Show a clear warning when a preset is degraded.

### Player creation and editing

- [ ] Create a faction with a name, short description, color and stable ID.
- [ ] Add or remove model entries and choose their relative spawn weights.
- [ ] Choose one or more compatible looks for each model. Set a default and optional weights.
- [ ] Preview a model and look in a controlled preview session, with loading status and a cancel action.
- [ ] Save, duplicate, rename and delete custom presets. Confirm deletion when a preset is in use and offer a replacement.
- [ ] Validate empty names, duplicate IDs, empty model pools, invalid weights and incompatible looks before saving.
- [ ] Preserve unsaved edits when preview fails. Restore the original preview appearance and release preview resources on exit.
- [ ] Show clear labels for unavailable models, missing assets and unsupported clothing operations.

### Appearance selection

- [ ] Support a model's default appearance as the minimum fallback.
- [ ] Support verified model outfit IDs when the host exposes the necessary hooks.
- [ ] Support saved piece selections only for tested model and body combinations.
- [ ] Offer a curated clothing catalog with labels, slot or category, variant, compatibility and preview status.
- [ ] Keep skin, head and other body items intact during clothing edits. Validate combinations and fall back if a piece is refused.
- [ ] Select a member's model and look once, then persist that selection so it survives respawn and reload.
- [ ] Allow explicit rerolling in the editor. Do not reroll on every tick or every stream in.
- [ ] Optionally assign different look pools by member role or rank once the basic editor works.

### Persistence and sharing

- [ ] Store custom presets in versioned JSON using VISE storage. Keep built in definitions read only.
- [ ] Store stable model and look identifiers or lossless hashes. Never save live ped handles or outfit request handles.
- [ ] Track whether a member uses a preset default or a specific saved look.
- [ ] Validate loaded data and migrate old schemas. Keep the last valid save if a write fails.
- [ ] Plan import and export of preset data as a later feature. Validate size, schema and references before accepting imports.
- [ ] Apply edits to future members. Offer an explicit, validated refresh for existing ones.

## Suggested data shape

This is our proposed schema. Names below are illustrative catalog IDs. They are not verified game hashes.

~~~json
{
  "schemaVersion": 1,
  "id": "custom_harbor",
  "revision": 1,
  "name": "Harbor Crew",
  "color": "#337A86",
  "models": [
    {
      "model": "a_m_y_skater_01",
      "weight": 3,
      "defaultLookId": "default",
      "looks": [
        { "id": "default", "kind": "model_default", "weight": 1 }
      ]
    }
  ]
}
~~~

The sample model timed out in the [recorded experiment](../docs/VISE_RESEARCH.md#live-experiment-26-december-2026). It exercises references only. `model_default` means no outfit override. A default appearance does not guarantee the same randomly generated clothing after respawn. Recognizable fixed clothing requires a verified explicit look.

A verified outfit entry can use a model specific outfit hash. A piece based look can store packed item and variant hex strings alongside catalog metadata. Keep the original model association. Store member selections separately using faction ID, member ID, model ID and look ID.

### Identity and selection rules

- Use immutable, lowercase ASCII identifiers within each record kind. Allocate fresh IDs on duplication and keep IDs unchanged on rename. Distinguish the file format (`schemaVersion`) from the definition's positive integer `revision`. Include the expected revision in edits and reject stale drafts.
- Within a faction, `model` is the unique catalog key and `lookId` refers to a look's `id` within that model. Resolve the tuple `(factionId, factionRevision, model, lookId)`. A repeated name such as `default` across different models is valid. Keep model hashes as fixed-width 64-bit hex strings and component hashes as 32-bit hex strings.
- Filter by territory, anchor and member type before sampling. For untyped members, exclude models with no eligible looks, select a model by its weight and then a look by its weight within that model. Sort by stable key at both levels. Weights must be finite and nonnegative with a finite positive eligible total. An empty eligible set leaves a documented shortfall. The default look must exist and remains subject to the same restrictions.
- Persist the selected tuple once per member. Use an independent versioned random stream for creation, separate from Part 6. On edit, retain referenced definition revisions or their resolved data until refresh. Refuse a deletion or refresh that would strand an active reference. Preview uses a draft and never consumes a world draw.
- Keep built-ins outside the save. Write custom definitions and the world that references them through the [shared checkpoint](4_persistent_faction_conflicts.md#checkpoint-protocol). Validate the full draft against storage limits before accepting changes.

## Catalog research and editor approach

We do not yet have a verified full list of model names, outfits and compatible clothing. The SDK's NPC director lists a small set of known model hashes. Its native map contains names and hashes and does not provide a clothing catalog.

Build a curated catalog first. Record the source, game build, model, outfit ID or piece pairs, supported categories and visual verification status. Use an in game preview to validate a model and look before marking it available. A future capture tool can copy a nearby ped's outfit into a temporary collection and read its items. A captured collection includes body data and needs careful classification before offering individual clothing pieces.

For arbitrary user supplied IDs, validate syntax and capabilities, then attempt a bounded preview. A valid hash alone cannot prove that a look exists or fits. Show partial failure and preserve the previous selection. A curated browser should be the default editor experience.

## Runtime design

- Separate faction definitions, member records and live ped handles.
- Require verified creation provenance before enabling the live adapter. After a confirmed spawn, queue appearance application and record the apply result separately from the member's saved choice.
- Process a limited number of appearance jobs per tick. Give jobs timeouts and explicit cancellation. Track each owned request until release is attempted or reported unavailable.
- Recheck the ped and member identity before applying a completed job. Ignore stale jobs after despawn, replacement or preset edits.
- Keep the original look or a safe model default available for failed edits. If rollback fails, report the observed appearance as unknown until the fallback is verified.
- Use deterministic weighted selection with a stored result. Reject zero total weight and invalid values.
- Queue UI actions for the script tick because overlay UI callbacks cannot call natives.
- Avoid multiple simultaneous appearance jobs on the same ped. On reload, clean up owned resources when natives are available.

## Delivery order

1. Built in data, custom preset CRUD and validation with no live appearance editor.
2. Model pool selection, default looks and persistent member selections.
3. Verify whole outfit requests and implement bounded collection loading with fallback.
4. Add preview and capture of tested looks, then a curated piece editor.
5. Add optional attached cosmetic props and preset import and export.

## Acceptance criteria

- A player can duplicate an included preset, change its name and model pool, save it and find it after reload.
- A member retains the same selected model and look after despawn and recreation. An editor preview consumes no world draw. A stale draft cannot overwrite a newer revision.
- An incompatible look produces a useful message and leaves the previous valid selection intact.
- Failed streaming, cancellation and reload release owned resources without modifying unrelated peds.
- Preview does not change the player's own character or leave preview entities behind.
- The editor clearly distinguishes verified looks from unsupported or unverified entries.

## Sources

- [VISE Luau cookbook](https://github.com/letilav0/VISE/blob/v0.9.10/docs/luau-cookbook.md) covers dressing a ped from a collection, requesting a model outfit and reading collection items.
- [VISE wardrobe shop SDK](https://github.com/letilav0/VISE/blob/v0.9.10/docs/ui/wardrobe-shop-sdk.md) describes template clothing and shop registration.
- [VISE gameplay libraries](https://github.com/letilav0/VISE/blob/v0.9.10/docs/gameplay-libs.md) describes the NPC director and lifecycle.
- Local SDK files `scripts/lib/npc_director.luau`, `scripts/lib/wardrobe_shop.luau`, `scripts/lib/body_prop.luau` and `profiles/natives.1.0.2.1.json` were inspected. The upstream links target the version named in the experiment. Check each capability in the actual host.
