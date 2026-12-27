# 02. Factions, model catalogs and saved looks

[Milestone tracker](00_tracker.md) · Previous [01 · Project foundation and test harness](01_foundation.md) · Next [03 · Territory geometry, capacity and activity data](03_territories.md)

**Outcome**  Create a custom faction whose members retain their chosen appearance.

**Dependencies**  Foundation and fixture loader. Use an in-memory store until Phase 5.

**Design references**  [Part 1](../../roadmap/1_factions_and_presets.md) · [VISE evidence](../VISE_RESEARCH.md)

## Catalog and identity

- [x] **02.01** Implement the Part 1 versioned faction record with stable IDs, display name, description, color and weighted model entries.
- [x] **02.02** Index looks by model and look ID. Resolve each defaultLookId within its own model and reject cross-model references.
- [x] **02.03** Preserve model hashes as lossless 64-bit hex strings. Round-trip a value above the exact integer range of Luau numbers.
- [x] **02.04** Represent default, whole-outfit and piece-based looks separately. Record build, source, verification status and known conflicts for each entry.
- [x] **02.05** Validate nonempty names and pools, unique IDs, finite nonnegative weights, a positive selectable total and a compatible fallback.

## Selection and edits

- [x] **02.06** Select a model then a compatible look with the appearance stream. Save model, look, variation and source revisions on first assignment.
- [x] **02.07** Test zero-weight exclusion, one eligible choice, a boundary draw and missing catalog entries. Confirm a reload consumes no extra draw.
- [x] **02.08** Keep desired appearance separate from applied appearance. Report a named fallback without overwriting the original choice.
- [x] **02.09** Implement immutable built-ins and editable copies. Duplicate with a new identity and verify edits leave the original unchanged.
- [x] **02.10** Implement rename, explicit refresh, reroll and deletion with reference checks. Stage any replacement and dependent updates as one operation.

## Catalog preparation

- [x] **02.11** Prepare a candidate list of fictional built-ins with distinct visual requirements. Mark untested combinations visibly and keep unavailable entries out of live selection.
- [x] **02.12** Record body pieces that must survive clothing changes. Reject incompatible slots and missing variants before scheduling an appearance job.
- [x] **02.13** Track accessory and cosmetic prop support separately. Keep unverified attachments disabled and budget any owned prop separately.

## Milestone proof

- [x] **02.14** Load custom_harbor revision 1 and resolve the default look. Save and reload the record, then compare all selected IDs.
- [x] **02.15** Reject an edit that removes the last valid model. Verify the prior revision and unsaved draft both survive.
- [x] **02.16** Show that an explicit refresh changes only the selected members and invalidates older queued appearance work.

## Evidence log

| Check IDs | Revision and environment | Expected and observed result | Evidence or blocker |
| --- | --- | --- | --- |
| 02.01–02.05 | 7d9940c, Windows x64, VISE Offline Luau 0.1.0 | Both runs passed 220 Luau assertions each. Two models resolved their own defaults. A 64-bit hash survived recompilation. Default, outfit and piece records passed. Seventeen malformed catalog cases failed as expected. | Run `node tests/run.mjs` · [Catalog and validation cases](../../tests/phase02.luau) |
| 02.06–02.11 | c1f3749, same SDK and command | Each session passed 332 assertions. Selection used two draws, preserved source revisions and replayed without redrawing. Fallback retained the uniform. Copied and edited Tideworks via the fake menu. Verified atomic replacement and blocked unsafe deletion. Both fictional concepts are untested and live selection is disabled. | [Sampling, Harbor, copies, refresh and replacement](../../tests/phase02.luau) |
| 02.12–02.13 | 6afcfda, Windows x64, VISE Offline Luau 0.1.0 | Copied five body slots, blocked six malformed clothing cases at both validation stages, disabled unverified accessories and props separately, and rejected a stale prop release. | [Wardrobe and attachment tests](../../tests/phase02.luau) |
| 02.14–02.16 | 6afcfda, clean worktree, Node 24.24.0, same SDK | Reopened Harbor revision 1 with the same IDs and no draw. The empty model edit preserved the draft and saved state. Only the refreshed member changed and its late job failed. Both sessions passed 407 Luau assertions each and 144 runner checks passed. | [Command, results and negative control](../phase02.md) |
