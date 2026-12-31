# 09.18 · Recovering an active fight after a world change

**Offline result, 2027-01-01** · Windows x64, VISE Offline 0.1.0, revision `52d25d3`. Kuku recovered the same fight and member from a committed checkpoint under synthetic game observations. No story save was loaded or changed. The live check remains open.

## What a game adapter must prove

A change in the save counter is enough to stop using an old handle. It cannot prove the handle or a queued spawn has gone away. [Matching reads can share a generation](phase09-object-gates.md#0918--save-generation-is-a-warning-signal). VISE 1.2.0 also [increments an internal world epoch](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L744-L748) and [marks cancelled cleanup stale across epochs](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L148-L161). Neither operation certifies that an outstanding request can never deliver a result.

[Slots](../packages/kuku/scripts/lib/slots.luau) accepts an opt-in provider through `watchTransition(tracker, provider)`. The [guard](../packages/kuku/scripts/lib/transition.luau) trusts this provider. Only the tests supply one. No equivalent live source has been verified. Do not manufacture evidence from a player change, a timeout, a script reload, a matching model or an empty result poll.

| Input | Required observations |
| --- | --- |
| `sample()` | Stable opaque process and physical world identities, story association, nonnegative generation and frame, fresh data, ready and outside loading. Identities must stay unique for the lifetime of a watcher. |
| `retirement()` | The same process, exact old and successor world identities, old entities gone and pending creation tasks retired. Both guarantees are required even if the save generation stayed the same. |

The provider must sample independently of Kuku's logical slot. A new tracker and watcher must be enrolled for each subsequent physical world. The contract covers a surviving observer in one process. A cold start has no previous authority.

## Recovery sequence

1. On loss of continuity, suspend the slot and invalidate the old physical association. Seal pending, held, active, cancelling, retiring and deletion-confirmation tickets. Keep their reservations. A callback interrupted by a load cannot count as a confirmed write.
2. Require a distinct world in the same process and story, with two advancing ready frames and matching retirement evidence. Repeated frames do not advance recovery. A different story, rollback or second interruption while settling blocks publication.
3. Require a clean committed Kuku checkpoint. Compare the bank, sequence and full contents. Refuse unreadable, degraded, migrated or changed data. An unsaved fight stays suspended to prevent losing progress.
4. Reconcile a private copy in conflict ID order, one operation per tick. Clear old physical presence using the usual conflict transitions. Recheck storage after staged work. Ignore elapsed loading time and queued commands from the previous session.
5. Recheck the world and the complete reservation ledger. Only a one-use authorization for each target can discard old bookkeeping and unblock the recovered world. There are no old-world polls, releases or deletions during publication. A partial ledger keeps all reservations.
6. Wait for a fresh territory activation before restoring physical members. A changed handoff is dirty for the normal save path. Recovery itself writes no checkpoint.

## Reproduce offline

Run `node tests/run.mjs` from the repository root. Two fresh VMs passed 3,151 Luau assertions each. The runner passed 738 checks including the restart, watcher replacement and soak tests.

| Exercise | Observed result |
| --- | --- |
| [Lifecycle and failure cases](../tests/transition.luau) | Rejected incomplete and misdirected retirement evidence, a shared ledger, a world change during a write and a replay on the next load. A manual resume restored logical access only. |
| [Request identity](../tests/phase09.luau) | Reused the member ID, numeric request and simulated handle. Only the new session's ticket could write. |
| [Active conflict](../tests/field.luau) | Captured after four seconds. Repeated 90-second ticks during loading added no time. Recovered the same member, model, cap and floor position (125, −440, 14). Restored 63 health once. No duplicate reservation. Losing storage during preparation kept the original world suspended and its ticket held. |
| [Cold restart](../tests/cold.mjs) | A disposable 29,167-byte two-bank store retained the running event, patrol claims, offscreen war and 121,000 ms clock. The file was byte-identical across restart. Physical writes remained blocked on ordinary reopen. |

## Remaining live evidence

- Establish a trusted observer for the old world, its outstanding tasks and the ready successor. Validate rapid same-save reloads and a different story association in an isolated session.
- Independently record both client scripts disappearing while a creation is still pending on the first loss tick. The earlier live trials had already bound the NPC.
- With those prerequisites met, run a controlled story load during a checkpointed fight. Compare member, look, health, floor, elapsed time and exactly-once retirement against the checkpoint. Keep autonomous spawning and previews disabled until the live gates pass.
