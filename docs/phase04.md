# Phase 04 · Member types and population reconciliation

[Checklist](roadmap/04_members.md) · [Part 3 design](../roadmap/3_npc_and_ai_type_presets.md) · [Offline scenarios](../tests/phase04.luau)

## Harbor result

The original Part 3 fixture enters Luau as data. One world update creates the visual and AI presets and advances both the faction and territory from revision 1 to 2. The original anchors remain unchanged. A stale revision on either patch rejects the whole operation.

| Step | Observed result |
| --- | --- |
| Reconcile six Harbor Regulars | Six logical members with IDs `member_1` through `member_6`. Each pins faction revision 2 and visual and AI revisions 1. |
| Reserve the newest pair for patrol | Members 5 and 6 keep their original IDs and cannot be reassigned. |
| Lower the count and target to four | Member 4 retires first, then member 3. |
| Reconcile twice and reopen the in-memory save | Members 1, 2, 5 and 6 remain eligible. The counter stays at six and the appearance stream does not advance. |
| Raise the count back to six | The two retained members return before any new ID is allocated. |
| Change a shared visual definition in a separate scenario | The previous selection stays pinned. An explicit refresh changes only the selected member and its appearance job generation. |

## Definitions and editing

[Profiles](../packages/kuku/scripts/lib/profiles.luau) stores visual presets and AI profiles separately. The same local name can exist in both registries. A member type belongs to its faction. All approved looks must resolve on the preset model, include each required feature tag and respect the territory pool. Tags describe authored requirements. Their real appearance still needs in-game review. Anchor restrictions are checked during placement.

Typed creation uses only the approved options. A fixed look needs no draw. Multiple approved options use one weighted appearance draw in stable ID order. A saved member retains the chosen variation, resolved look, AI settings and source revisions. Editing a profile affects future selections. A missing type blocks dispatch and remains visible by member ID through reload.

The [sandbox menu](../packages/kuku/scripts/lib/ui.luau) can create a Regular type for a custom faction and its untyped territory, display the linked presets and inherited attributes, and adjust fixed counts. The total updates with the rows. The fake bridge exercised this path without native calls. Detailed preset editors and live previews are later work in [Phase 10](roadmap/10_editors.md).

## Population rules

[Members](../packages/kuku/scripts/lib/members.luau) separates logical residents from the [physical ledger](../packages/kuku/scripts/lib/placement.luau). A three-slot test gave three pending bindings and three unplaced residents. Uncertain bindings stay counted and appear as unknown. A retiring binding occupies capacity until confirmed departure.

- Keep eligible records first, reactivate retained surplus next, then allocate new IDs only for shortages. A death remains in history and its ID cannot be recycled.
- Retire the newest unclaimed surplus first. If a claim protects excess members, mark the reduction deferred. Releasing the claim queues another pass.
- Process one queued territory per tick with up to eight new logical members per pass. This provisional bound was tested by reopening a nine-member request between passes. Blocked sites wait for a data change before another automatic attempt.
- Fixed compositions take precedence over time windows. Unambiguous migrations keep the existing appearance. Ambiguous matches require an explicit choice. The tests cover both.
- A transfer without a compatible mapping pauses placement. Reusing the same type name under a different faction never changes an existing member's allegiance. Explicit mappings create or reuse members of the new owner. Conflict-driven ownership changes remain in [Phase 06](roadmap/06_conflicts.md).

## Behavior and health

[Attributes](../packages/kuku/scripts/lib/attributes.luau) checks the current session, active ticket, member status, territory ownership and independent adapter confirmation. The offline fake is the only tested adapter. No game health range or accuracy controls have been enabled.

- `vanilla_default` leaves behavior and unspecified attributes alone. The fake temporary adjustment lasted 500 ms, restored the prior activity at expiry or interruption, and left an intervening combat activity alone.
- Overrides require both health fields and a supported range with readback. The fake adapter used 1–200. With maximum 150 and initial health 115, an observation of 63 restored 63 on a new confirmed binding. Unknown health prevented restoration.
- A failed current-health write after a confirmed maximum of 150 produced `health-write-failed`. The same binding remained unique, current health stayed unknown and additional writes were suspended. Reconciliation read back 75 without a new write.

## Verification

Run `node tests/run.mjs` after the [offline SDK setup](../README.md#offline-tests). Implementation `4952a95` passed in a clean detached Git worktree on Windows x64 with Node.js 24.24.0 and VISE Offline Luau 0.1.0. The six-fixture revision was `c08e6f11e2c2859e` with seed 42.

The unmodified package loaded. Both instrumented sessions initialized 15 modules and passed 977 Luau assertions each across Phases 01–04. The runner passed 236 checks, including comparisons of survivor IDs, selections, reservations, counter and stream state. Exit code was 0 and the worktree stayed clean.

As a negative control, the temporary checkout expected five survivors instead of four. The runner identified `resident-reload`, check `survivors`, observed four and exited 1. The temporary edit was restored.

All reloads used in-memory snapshots. [Durable checkpoints](roadmap/05_checkpoints.md) and [live game verification](roadmap/09_live.md) remain open.
