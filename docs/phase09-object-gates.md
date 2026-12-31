# Phase 9 · Object ownership and save boundaries

**Status on 2026-12-31.** Revision `db4c682`, Tequila Native 1.1.0-rc1, installed VISE host targeting game 1.0.2.1. Source comparison uses VISE v1.2.0. The session remained in story free roam near the salon. No object was spawned, enumerated, attached or deleted. No save change was initiated. The three remaining [live checks](roadmap/09_live.md) stay open.

## 09.10 · Cosmetic object lifetime

The [diagnostic](../experiments/prop_capabilities.luau) resolved all 15 requested names in the running game. The initial summary was dropped by the host's 16-line per-tick limit. Combining the summary and save API availability produced a complete repeat. Resolution verifies names only. It cannot establish behavior or argument safety.

| Check | Native names | Resolved IDs in order |
| --- | --- | --- |
| Exact request | VISE create object tracked, result, release | `5649534554524F31`, `5649534554525231`, `5649534554525831` |
| Type, existence, model, script ownership | ENTITY checks | `5C8A0210F5D85AB9`, `D1F0E9882BD42914`, `6DEF2C9A2589560C`, `341ECCCD9DD4E67F` |
| Attach, check attachment, check parent | ENTITY attachment calls | `54F86920946442C7`, `6B68FAC1EAB5C3AD`, `75A99B7EA928EC77` |
| Detach and delete | ENTITY detach, OBJECT delete | `4071352C9B321629`, `78DD3D9C6CE6EBD9` |
| Existing fixture and scenario | Closest object of type, current point, current point type | `B6C9BC961EBC05DD`, `90ADCA6520866CCA`, `AA78625DD2FA8E44` |

The [VISE pool definitions](https://github.com/letilav0/VISE/blob/v1.2.0/core/include/vise/entity_pools.hpp#L43-L72) distinguish type 4 objects from type 3 pedestrians. The [experimental reader](../experiments/lifetime/ped_generation.cpp) now builds separate plugins with separate channels. The object variant checks a 272-byte stride and capacity at most 65,536. It inspects only the supplied handle. A round trip must recover the same identity while the occupied slot and pool layout remain stable. Wrong type, changed slot, unknown layout or a failed read cannot prove disappearance. The object channel reports missing only for two null resolutions within a previously verified pool. A lifetime token is session-local and cannot prove who created the object.

[Wardrobe](../packages/kuku/scripts/lib/wardrobe.luau) holds both reservations if two tickets claim one identity. After deletion, it requires missing state, negative existence and missing lifetime over five distinct frames. Interrupted evidence resets the count. Regression of the frame number or replacement keeps the reservation charged. Repeated cleanup cannot issue another delete.

**Remaining live proof.** This session has native plugin watching disabled. The new objects and pause plugins were built outside the game and have not been loaded. In an isolated start, recheck ped generation with the new build first. Use a single tracked creation and wait for the exact result. Check object type, model, ownership, generation and member binding before every write. Confirm the precise attachment parent and a later detached state before one deletion. Require all five absence samples and an empty ledger. No nearest-object ownership inference is allowed. The live adapter for asynchronous prop creation and attachment is still needed.

## 09.14 · Existing fixtures

The [object survey incident](phase09-members.md#cleanup-and-0914-incident) rules out the broad survey for this test. The three name lookups in the last table row above made no object calls. Use a known authored model and transform, verify occupancy and activity independently, then withdraw Kuku's local availability and observe its fallback. Never delete, move or claim a world fixture. No verified fixture was available in this session.

## 09.18 · Save generation is a warning signal

Four local startup logs each recorded a new generation when the title read a story save. Three also logged a repeated read classified as the same load. These are different game starts. They do not establish teardown within one running world.

The host exposes `vise.gameui.save_get`. This check only inspected its type. [VISE's save implementation](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/save_blob.cpp#L191-L216) can combine matching reads of the same container within [60 seconds](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/save_blob.cpp#L40-L43). A changed generation should stop old writes. An unchanged number cannot authorize them. [Registering a name](https://github.com/letilav0/VISE/blob/v1.2.0/core/include/vise/save_blob.hpp#L11-L34) participates in future save handling, so the capability probe avoids calling the getter or any setter. Never infer old-world destruction from an increment, player change or stopped callbacks alone.

The remaining proof requires a trusted teardown signal and a distinct ready world. With those established, compare the resumed event's logical member, appearance, health, position and elapsed time against the committed checkpoint. Keep unresolved reservations isolated until then.

## Regression

- [Native build and synthetic tests](../experiments/lifetime/build.ps1) passed for both readers with the pinned 1.2.0 header on Windows x64. Tests include pool layout, wrong type, capacity, reuse, disappearance and a changing generation.
- `node tests/run.mjs` passed 2,886 assertions in each of two VISE Offline 0.1.0 VMs and 653 runner checks. Tests include conflicting claims, duplicate replies, maximum object slot, repeated frame, interrupted absence, replacement quarantine and the resolution-only probe's log budget.
- The game continued ticking after removing the temporary diagnostic. No experimental binaries are shipped.
