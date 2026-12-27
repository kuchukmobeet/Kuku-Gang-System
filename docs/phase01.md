# Phase 01 · Offline foundation

[Checklist](roadmap/01_foundation.md) · [Implementation tracker](roadmap/00_tracker.md)

## 01.01 · Local inventory

Paths start at the root of each distribution. This inventory is for Windows x64.

| Source | Relative evidence | Observed |
| --- | --- | --- |
| VISE Offline Luau 0.1.0 | `include/vise.h` lines 19–20, `bin/vise-offline-demo.exe`, `bin/vise-luau.asi` | ABI macros major 1, minor 10. The offline runner uses this distribution. |
| Installed VISE bundle | `vise-bundle.json`, `plugins/vise-luau.asi` | Bundle 0.9.10 declares packages, ABI string `1.1` and ViceHook ABI `0.30.0`. |
| Target build | Bundle `target_build` and offline `profiles/natives.1.0.2.1.json` | Both reference 1.0.2.1. Profile presence alone cannot verify the running build or a native. |

To repeat, compare the manifest fields with the header and profile name, then run PowerShell `Get-FileHash` on both Luau plugins. The SHA-256 digests were

- Offline `8929B7E567BB65C709CCC51CB1132A6472C22756E59F64612C5D8AB436117754`
- Installed `56441911C7A28698EEB5B6E52D3D7274AC346A69E27D8B42AF2D6A8348F5BC17`

The plugins differ. The offline header and installed ABI label also differ. Keep live capability checks separate in [Phase 09](roadmap/09_live.md).

## 01.02–01.05 · Package and host

```text
packages/kuku/
  vise.mod.json
  scripts/
    main.luau
    lib/
      host.luau
      records.luau
      sources.luau
      ui.luau
      world.luau
```

The entry registers a tick for an in-memory sandbox and an optional read-only menu. [Host](../packages/kuku/scripts/lib/host.luau) reports API availability separately from verification of gameplay behavior. Storage means get/set functions exist. Time means tick deltas exist. The clock waits for a positive playing signal. The package has no verified pause or load detector yet. Coordinate reads, NPC creation, wardrobe and task writes stay disabled pending Phase 09. A guarded call returns its execution status followed by the host result. Callers must check both. Only the most recent 16 diagnostics are held in memory.

[UI](../packages/kuku/scripts/lib/ui.luau) passes a deeply frozen view and submission function to a renderer. The queue holds up to 16 commands and removes at most four in order on each tick. A command accepts up to 256 data nodes, depth 10, and 16 KiB of strings and keys. These are initial offline bounds, subject to Phase 11 measurements. The [tests](../tests/suite.luau) exercise the menu path with a fake bridge. No in-game editor is shipped here.

## 01.06–01.10 · Update contract

| Field | Lifetime and increment rule |
| --- | --- |
| `worldId` | Fixed when creating a logical world. The entry currently opens `sandbox`. |
| `sessionId` | Fresh opaque identity per world opening, even for the same world ID. Never serialize or compare across VMs. |
| `worldRevision` | Starts at zero. Each accepted batch adds one. Clock steps, rejected proposals and publication add zero. |
| `revision` | Each record starts at one on insertion and advances once per accepted replacement. Supply expected revision zero for creation. |
| `bindingGeneration` | Starts at zero and advances once on each accepted explicit rebind, including the first binding. Ordinary edits preserve it. |
| `counters[kind]` | Last allocated serial per kind, initially absent. Auto IDs start at one, skipping occupied keys. Explicit IDs consume no serial. |
| `clock` | Finite positive playing deltas add milliseconds with fractional carry. Paused, unknown, invalid and overflowing steps preserve both values. |
| `streams` | Each named stream stores version 1 and an integer state. Only accepted draws advance it. |

[World](../packages/kuku/scripts/lib/world.luau) accepts a world ID, session token, expected world revision and ordered list of changes. Each change replaces a complete data payload and its reference list. Missing IDs request allocation. Staging validates all references against the final batch, including forward references. The coordinator swaps a single frozen state before publishing one fact per change in input order. An observer error records a diagnostic and delivery continues. Subscribers cannot commit recursively during delivery.

[Sources](../packages/kuku/scripts/lib/sources.luau) uses Park–Miller version 1 with multiplier 16807 and modulus 2147483647. The initial selection, timing, appearance and conflict seeds are offset by successive multiples of 104729 within the valid state range. The sandbox and replay seed is 42. Durable checkpoints and per-conflict instances belong to later phases.

## 01.11–01.16 · How to reproduce

Follow the [SDK setup](../README.md#offline-tests) and run `node tests/run.mjs`. [The runner](../tests/run.mjs) creates temporary package trees and removes them on exit. The first run loads the original package. Two additional processes load instrumented copies, count module initializations and execute [the Luau suite](../tests/suite.luau) with [fake adapters](../tests/fake.luau). The loader requires positive completion markers because the demo can exit successfully after a script error.

[Fixture extraction](../tests/fixtures.mjs) uses the six JSON blocks normalized to LF, with a revision derived from their SHA-256 digest. Part 3 adds two definitions and patches the existing faction and territory at their expected revisions. The runner rejects missing or repeated blocks, malformed JSON, duplicate root IDs and stale patches. The replay uses Harbor IDs, revisions and population from those fixtures. It compares the whole resulting world except the per-session token and compares streams separately. Facts retain array order. Trace lengths are checked before comparison.

## 01.17 · Milestone run

Tested implementation `4c99507` in a clean detached Git worktree on Windows x64, Node.js v24.24.0 and the offline SDK listed above. The package tree is shown under 01.02–01.05. The runner confirmed native availability was false. No game launch or installation changes were involved.

```text
node tests/run.mjs
PASS six fixtures, 9 roots, two patches and five rejection cases. Revision c08e6f11e2c2859e, seed 42
PASS unmodified VISE package
PASS 159 Luau assertions, 5 module initializations, loader, capabilities, menu, adapter, transactions, clock, streams, replay, outcomes
PASS 159 Luau assertions, 5 module initializations, loader, capabilities, menu, adapter, transactions, clock, streams, replay, outcomes
PASS identical snapshots, facts and streams across two fresh VMs. 111 runner assertions.
```

Exit code was 0. `git status --porcelain` was empty before and after. Each replay committed five batches, emitted six facts and ended at 500 ms with 0.25 ms carried. In the competing edit test the first batch committed two records. The second proposal presented the same original revision, returned `stale-world` and preserved the exact state object. Separate late record and reference failures discarded staged IDs and draws.

For a negative control in the temporary worktree, change the expected `next-tick` value in `tests/suite.luau` from 250 to 251 and run the same command. Observed exit code 1 and this diagnostic, then restored and checked the worktree.

```json
{"fixture":"c08e6f11e2c2859e","seed":42,"scenario":"adapter","expected":"251","observed":"250","check":"next-tick"}
```
