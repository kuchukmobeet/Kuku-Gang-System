# Phase 9 · Proving who created a ped

**Decision on 28 December 2026** — use a VISE tracked request for the initial binding. [Story mode tests](phase09.md#tracked-creation-in-story-mode) confirmed creation and immediate cleanup for one NPC and two identical models. Keep autonomous creation, preview and mutation disabled until lifetime identity and cleanup across VM loss are proven. The original director can select a bystander before calling our code. Its local request number cannot be used with the new result API.

## Host evidence

| Host | Finding |
| --- | --- |
| 0.9.10, commit 331c34c | The installed core contained the untracked name. Neither its exported name strings nor the [tagged source tree](https://github.com/letilav0/VISE/tree/v0.9.10/core/src) showed the tracked API. |
| 1.0.0, commit 2b9fe25 | The [registration table](https://github.com/letilav0/VISE/blob/v1.0.0/core/src/tracked_spawn.cpp#L672-L694) includes tracked peds. The original request for this feature was [issue 435](https://github.com/letilav0/VISE/issues/435). |
| 1.1.0 and 1.2.0 | Both include late-result handling internally. Public Luau cancellation needs separate confirmation. See [issue 503](https://github.com/letilav0/VISE/issues/503) and the registration check below. |
| 1.2.0, commit bfa75e3, Windows runner bundle | Installed for target 1.0.2.1. The [release](https://github.com/letilav0/VISE/releases/tag/v1.2.0) archive matched the published SHA-256 and its internal checksums. The installed core and Luau plugin matched the bundle. All three tracked names appeared in the core. In story mode the core registered tracked creation and the resolve probe matched all ten names. |

The original SDK already contained declarations for tracked creation. That explained the apparent mismatch with the earlier runner. The 1.2.0 [core registration path](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/core_dll.cpp#L3110-L3158) can decline registration on an unsupported build. Test the running host even if the bundle version and files match.

## Binding protocol

1. Reserve a physical ticket in the current session. Pin its resident, binding generation, expected model hash and territory owner. Require a known player, loaded model, valid placement and verified identity provider. Run from a script tick.
2. Submit `VISE::_CREATE_PED_TRACKED` with `u64,v3,f32->u32`. Keep the unsigned 64-bit model hash as a hex string and heading in radians. Reject duplicate live IDs. All tracked entity kinds share a [64-slot table](https://github.com/letilav0/VISE/blob/v1.2.0/core/include/vise/tracked_spawn.hpp#L1-L65). Kuku still needs its own smaller budget.
3. Poll `VISE::_CREATE_RESULT` with `u32->i32,h` for that exact ID. The core [reads the completed task](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/core_dll.cpp#L2702-L2739), [stores its two handle words](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L287-L349) and [returns them by request ID](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L1075-L1105). This establishes creation provenance even when two identical models arrive in reverse order.
4. Preserve the full binary 16-byte handle on the reservation before releasing a terminal result with `VISE::_CREATE_RELEASE` using `u32->b`. Release relinquishes the request slot. The physical reservation lives independently. Never save request IDs or handles in world checkpoints.
5. Recheck identity before binding and every later write. Require the correct session, current member and generation, unique handle, valid player, existence, ped type, non-player status, expected model and positive script ownership. A [spawn interceptor can replace the model](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L817-L836). A [valid handle](https://github.com/letilav0/VISE/blob/v1.2.0/plugins/luau/src/plugin.cpp#L4731-L4752) only passes a shape and nonzero test. A positive script-owner check alone cannot identify a particular Kuku request.

### Failure handling

| Observation | Kuku response |
| --- | --- |
| No call attempted | Free the pending placement through the dispatcher's definite failure path. |
| Zero or exception during submission | Block retries and quarantine. Although the [cookbook](https://github.com/letilav0/VISE/blob/v1.2.0/docs/luau-cookbook.md#tracked-spawns-getting-the-created-entity-handle) describes zero as refusal, the [implementation](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L576-L615) can also return zero after dispatch if retaining the task fails. |
| State 1 | Continue polling. After local timeout or cancellation, retain responsibility but revoke write access. |
| State 2 | Capture the exact handle. Quarantine late, mismatched or unprovable arrivals. Never select an alternative pedestrian. |
| State 3 | Release the failed request. Free its physical reservation after acknowledgement. |
| State 0, duplicate ID or uncertain release | Stop issuing new requests. Do not poll a possibly reassigned ID. Preserve the reservation for reconciliation. |
| World or generation change | Invalidate authorization. An old result cannot bind into the new world. |

### Remaining gaps

**Lifetime identity.** Polling a ready slot repeatedly returns the original handle. It cannot independently prove that a later entity still represents that creation. The experiment injects a separate lifetime value. A candidate live design is a per-creation marker on the exact confirmed entity, established once and read back before later work. VISE lists [entity decorator functions](https://github.com/letilav0/VISE/blob/v1.2.0/docs/re-shards/graphics-script-tasks-1.0.2.1.md#L525-L537). First verify script-local registration, marker isolation and disappearance on replacement. No marker is written here. An independently verified host lifetime token would also work. Neither a Lua table keyed by handle nor matching model and location suffices.

**Late completion and reload.** The [public registration table](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L1138-L1185) omits the internal cancel handler. The inspected [production setup](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/core_dll.cpp#L3136-L3158) does not assign the optional owner, epoch and cleanup callbacks. The [Luau convenience wrapper](https://github.com/letilav0/VISE/blob/v1.2.0/scripts/lib/vise_helpers.luau#L2022-L2095) releases on timeout. [Releasing pending work](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/tracked_spawn.cpp#L1107-L1136) can lose the only way to identify a later arrival. Keep polling while the originating VM is alive. For production, require tested host-owned cleanup across VM loss or an independent persistent supervisor that drains outstanding requests in the same verified world. Never treat a script reload as proof of physical teardown.

## Reproducible tests and next live gate

Run `node tests/run.mjs`. The harness loads [the experimental adapter](../experiments/tracked_peds.luau) only into disposable instrumented VMs. [Phase 9 tests](../tests/phase09.luau) supply simulated native results and a synthetic lifetime provider. They cover reverse completion, duplicate IDs and handles, model replacement, player identity, cancellation, stale sessions, reuse, zero submission and failed release. The installed game and the production package receive no experimental adapter.

### Controlled ownership check

The [live ledger](phase09.md#tracked-creation-in-story-mode) records the host and model checks. [The one-shot diagnostic](../experiments/live_ownership.luau) is disarmed in source. Use a disposable story-mode session with a known player on foot, a verified model and live ground and navigation results. Set `armed` to true only in a temporary copy. Leave `pair` false for one subject. For a separate paired run, set both flags true in a fresh copy. Remove each copy immediately after its terminal log line. Reloading starts a fresh test.

The diagnostic reads each result again within the first ready tick, checks both player and subject, and permits one delete per confirmed ped after positive script ownership and matching model. In pair mode it requires two targets at least four units apart, submits both in one tick and polls the second ID first. Position is an additional rejection check only. It rejects duplicate IDs, duplicate handles and a horizontal error above 1.5 units or vertical error above two units. It checks all newly ready results before issuing any delete in that tick. A delayed result cannot cause a second delete for the first subject.

Check each request release, the shared model release call and five consecutive negative existence checks with the original player still present. End the test session if a result or cleanup remains uncertain. Never search for substitute peds or automatically retry an uncertain dispatch.

Before enabling autonomous use, establish a lifetime check independent of the cached result. Verify cancellation, callback loss, world change, retirement and reload with a known cleanup path. Keep 09.17–18 open until the live ledger returns to baseline across these cases and continuity is verified.
