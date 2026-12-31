# Kuku Gang System implementation roadmap

**Scope**  The autonomous faction system from [design Parts 1–6](../../roadmap/1_factions_and_presets.md), including editors, persistence, testing and live verification. The original specifications remain the source for field definitions and intended behavior. This directory tracks delivery. New player progression systems are outside this scope.

## Milestones

There are 196 implementation and verification checks. Start at the first unchecked phase. The boxes below summarize phases and do not add to the task count.

- [x] [01 · Project foundation and test harness](01_foundation.md) — 17 checks
- [x] [02 · Factions, model catalogs and saved looks](02_factions.md) — 16 checks
- [x] [03 · Territory geometry, capacity and activity data](03_territories.md) — 18 checks
- [x] [04 · Member types, attributes and population reconciliation](04_members.md) — 16 checks
- [x] [05 · World slots, checkpoints and recovery](05_checkpoints.md) — 16 checks
- [x] [06 · Persistent conflicts and streaming transitions](06_conflicts.md) — 18 checks
- [x] [07 · Modular events and resource reservations](07_events.md) — 19 checks
- [x] [08 · Faction action AI and autonomous world loop](08_decisions.md) — 19 checks
- [ ] [09 · VISE capability verification and live territories](09_live.md) — 16 of 19 checks verified
- [ ] [10 · Editors, previews and diagnostics](10_editors.md) — 19 checks
- [ ] [11 · Integration, regression and release evidence](11_verification.md) — 19 checks

## Working agreement

1. Pick an unchecked task whose dependencies are met. Use its ID in the work item, commit or test report. Read the linked design and [host evidence](../VISE_RESEARCH.md) before changing a contract.
2. Implement the stated behavior and verify its observable result. Record the revision, environment, reproduction steps and actual result in the phase log or a linked test. Group IDs only when one run demonstrates all of them.
3. Tick a task after its evidence is recorded. Leave blocked checks open with the exact prerequisite and next experiment. For optional features record the disposition and rationale. Reopen failed checks after regressions.
4. Tick a phase here when its required checks and milestone proof pass. Do not count a design document, a queued native call or a fake-host test as a live pass.
5. On a scope or contract change update the underlying design, affected tasks, fixtures and tests together. Preserve existing check IDs.
6. After each completed phase, commit the implementation and verification record, push to the public repository using GitHub CLI authentication and verify the remote `main` commit matches the tested local branch.

## Delivery sequence

| Increment | Work | Observable result |
| --- | --- | --- |
| Data | 01–04 | Six Harbor members, two anchors and one paired activity spot survive reconciliation. |
| Durable world | 05–06 | Clock, ownership and handoff survive interrupted checkpoints. |
| Autonomous world | 07–08 | A faction selects and completes a scheduled event without a player trigger. |
| Live integration | 09 | Verified bindings, movement, appearance and activity work in a streamed location. |
| Authoring and validation | 10–11 | A custom world can be edited, run, restored and independently reproduced. |

Start the Phase 09 ownership investigation early. Build editor screens as their records become available. The offline world loop can progress while live capabilities are blocked. Phase 05 cold-restart coverage must be repeated after event and decision state exists.

## Shared ownership rules

| Change | Responsible system | Required check |
| --- | --- | --- |
| Authored definition | Editor and versioned registry | Reject stale revisions and unresolved references. |
| Physical member | Live adapter | Prove creation identity before any write or cleanup. |
| World time and outcome | World coordinator and conflict processor | One progression owner and one terminal result. |
| Seat, member or event claim | Event coordinator | Commit all required claims with the receipt or none. |
| Faction choice | Decision evaluator | Submit a proposal and wait for admission. |
| Durable snapshot | Single checkpoint writer | Recover the highest valid sequence in the selected world. |

## Decisions to record before enabling affected features

These open items are separate from implementation progress. The existing Harbor numbers are reproducible test inputs. Production values remain open.

| Open item | Evidence or decision needed | Affected phase |
| --- | --- | --- |
| Live creation | Demonstrate a definitive binding before helper writes. Record failure paths and teardown behavior. | 09 |
| Content | Approve shipped fictional presets, verified outfits, locations, activities and fallback choices. | 02–04, 09–10 |
| World association | Verify save identity and load detection before enabling automatic association. The source design provides explicit world slots. | 05 |
| Conflict balance | Specify the gameplay outcome rules and transfer policy before enabling automatic territorial changes. The duration test only verifies accounting. | 06 |
| Host budgets | Measure target hardware and agree supported population, concurrent events, latency and save limits. | 11 |
| Optional scope | Record which extensions ship, including polygons, props, sharing and multi-step planning. Keep unsupported controls visibly disabled. | 02–03, 08–10 |

## Milestone record

Use each phase's evidence log for completion details. For a blocked test include the check ID, exact failure, impact and next verification step. For release evidence specify which host build and configuration passed and list outstanding capabilities.
