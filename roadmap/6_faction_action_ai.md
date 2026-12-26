# 6. Faction action AI

## Goal

Give each faction a decision system that responds to its own state, ongoing events, other factions and the wider world. Factions should develop recognizable preferences while making varied, understandable choices as circumstances change.

Start with utility-based decision making. Evaluate eligible decisions against current data, then choose from the best suitable options. Add bounded planning only where a goal genuinely needs a sequence of steps. GOAP is one possible planning technique and is not required for the first implementation.

This system proposes decisions. The [Part 5 event system](5_modular_event_system.md) validates and runs accepted requests. Detailed NPC behavior remains with the game and its supported integrations. [Part 4](4_persistent_faction_conflicts.md) owns the live/offscreen handoff for persistent conflicts.

## Research and architecture choice

| Approach | Strength | Kuku use |
| --- | --- | --- |
| Finite state machine | Explicit states and transitions are easy to inspect. | Use for event and decision lifecycles. A large set of transitions becomes difficult to maintain as options grow. |
| Behavior tree | Hierarchical conditions and tasks organize reusable behavior. | Consider for a specific local behavior if needed. It does not by itself rank faction goals. |
| Utility AI | Scores alternatives against current inputs and designer preferences. | Use as the first faction decision layer. Keep scores and reasons inspectable. |
| GOAP | Searches for a sequence of actions that satisfies a goal using modeled preconditions and effects. | Optional for bounded multi-step goals. Requires an accurate action model and a search budget. |
| Hybrid | Combines scoring, limited planning and explicit execution states. | Recommended direction. Add complexity only for a demonstrated gap. |

These tradeoffs are design recommendations. The sources below describe the underlying techniques, not a verified GTA VI faction AI implementation.

## Feature list

- [ ] Provide built in faction decision profiles and editable custom copies.
- [ ] Read a versioned world snapshot containing faction, territory and event state.
- [ ] Generate eligible decision candidates from a catalog of supported decision types.
- [ ] Score candidates using configurable considerations and response curves.
- [ ] Support faction personality, memory, uncertainty and bounded variation.
- [ ] Reconsider decisions on meaningful changes and scheduled intervals.
- [ ] Prevent rapid switching with commitment rules and cooldowns.
- [ ] Submit selected requests to Part 5 and handle acceptance, deferral or rejection.
- [ ] Support optional bounded planning for multi-step goals after basic scoring is verified.
- [ ] Persist decisions, relevant memory and random state across save/load.
- [ ] Show scores, exclusions, input freshness and decision explanations in diagnostics.
- [ ] Test the same decision logic with live and offscreen world snapshots.

## Decision inputs

Separate authoritative world facts from what a faction knows. The faction's decision snapshot may contain incomplete or stale information.

| Input group | Example data | Handling |
| --- | --- | --- |
| Self | Available members, current commitments, recovery state, profile preferences | Use confirmed records and distinguish pending from available members. |
| Territory | Ownership, activity status, population capacity, configured locations | Read current world state with revision and observation time. |
| Ongoing events | Event type, participants, status, age, reservation conflicts | Read Part 5 summaries. Avoid duplicating an already active commitment. |
| Other factions | Known relationships, reported activity, last observed status | Use faction knowledge with confidence and age. Do not assume omniscience. |
| World | Session time, enabled features, global budgets and scenario settings | Apply explicit defaults when data is unavailable. |
| History | Recent decisions, outcomes, cooldowns and interrupted commitments | Keep a bounded memory and decay time-sensitive observations. |

Store an observation with its source, observation time, expiry and confidence. Treat it as unknown once `worldTimeMs >= expiresAtWorldTimeMs`. Reject nonfinite, future-dated or out-of-range inputs. Expose only faction-visible facts to scoring. Part 5 checks authoritative capacity at admission. An unknown mandatory input defers that candidate. A soft input uses its declared fallback or is omitted and the remaining weights renormalized. If no positive weight remains, exclude the candidate with a reason.

## Decision catalog

Decision types identify high-level requests supported by Part 5. Examples include routine activity, patrol, recovery, a territory conflict request and participation in an existing event. Each type declares its inputs, eligibility conditions, applicable profiles and event definition reference.

The catalog describes game abstractions. Detailed NPC action procedures belong to separate verified integrations. Unsupported event types remain unavailable for live execution unless an explicitly configured abstract mode supports them.

For each decision type, define

- A stable ID, version and human-readable name.
- A candidate generator with a strict limit on candidate count.
- Hard eligibility conditions and clear rejection reasons.
- Scoring considerations and a documented aggregation method.
- A commitment duration, reconsideration policy and cooldown.
- The event request mapping and expected result notifications.
- A fallback when the request cannot be accepted.

Use bounded indexes of eligible territories and spots. Generate only concrete combinations with valid references. The first version leaves individual members to Part 5. Key each candidate by decision type, faction, territory and optional spot or parent event. Deduplicate and order keys lexically. Carry a rotating cursor between evaluations so a cap does not permanently hide later targets. Reserve a separate no-change fallback outside the candidate cap.

## Evaluation pipeline

1. Take a consistent snapshot of the inputs and their revisions.
2. Generate a bounded candidate list, including a valid wait or no-change option.
3. Apply hard eligibility checks. Exclude invalid references, unavailable capabilities and incompatible commitments.
4. Evaluate considerations for each remaining candidate on documented scales.
5. Combine the scores, apply profile preferences and account for an existing commitment.
6. Select using the configured policy and bounded variation.
7. Revalidate the relevant revisions and submit a request to Part 5.
8. Record the result and schedule the next evaluation. Do not treat a rejected request as an executed event.

The evaluator should be a pure function of the snapshot, profile and random state where practical. World mutations occur through the event system after validation.

### Scoring

Use normalized considerations in the range 0 to 1. A response curve maps a measured input to a preference. Support a small set of understandable curve types such as linear, threshold and smooth interpolation.

An initial weighted mean can be written as

`score = sum(weight_i * consideration_i) / sum(weight_i)`

Require nonnegative weights and a positive total. Use hard eligibility checks for mandatory requirements so a high score cannot compensate for a failed requirement. If a factor is optional, define whether it is omitted and weights renormalized or given a fallback value.

For an illustrative routine activity, schedule fit 0.8 with weight 2 and spot availability 0.5 with weight 1 yield `(2 × 0.8 + 0.5) / 3 = 0.7`. This standalone arithmetic example assumes all mandatory constraints have passed. A paired activity with only one free seat is excluded before scoring.

Record each input, curve result and contribution in the debug trace. Avoid mixing raw counts, distances and normalized values without an explicit conversion. Compare scores only within the same decision priority category when categories are used.

## Variation and emergent behavior

Variation comes from stable profiles, current observations and other factions' commitments. Each selected action should be explainable from those inputs and any saved draw.

Use configurable variation at distinct levels

- **Faction profile** sets stable preferences and acceptable ranges. Save the chosen profile or generated values.
- **Decision selection** can sample among eligible candidates close to the best score. Exclude candidates below a minimum score or outside the configured margin.
- **Timing** can vary reevaluation intervals within a bounded range to avoid synchronized updates.
- **Uncertainty** can lower confidence in incomplete observations. It is independent of random selection.

### Deterministic selection

1. Apply hard gates and cooldowns first. A valid active commitment continues through its minimum period unless an allowed interruption or invalidation applies. Afterwards, challengers must strictly exceed its current score plus `switchMargin`. If no challenger qualifies, continue.
2. In the initial single priority category, discard scores below `minimumScore`. Set the shortlist floor to `max(minimumScore, bestScore - scoreMargin)`. Retain scores at or above the floor. Quantize to integer millionths with round-half-up for threshold comparisons. Sort by stable candidate key before sampling.
3. Without variation, choose the highest score, breaking ties by key. Otherwise use each remaining positive score as its weight. Given a draw `u` in [0, 1), choose the first cumulative weight strictly greater than `u × totalWeight`. An empty list or zero total produces wait. Draw once for a multi-option choice. Wait, singletons and retries consume no selection draw.
4. Persist the algorithm version and current state of independent random streams for selection, timing, appearance and conflict progression. Luau's [standard library](https://luau.org/library/#math-library) describes `math.randomseed` as reseeding a global generator. Use a Kuku-owned versioned generator with serializable state. Replaying a seed by consuming an unbounded history of draws would violate the tick budget.
5. Stage the choice and next stream state with the pending request in the same world update. If the input revision changes before submission, discard the draft and its draw. Once queued, resolve the existing request by ID before generating a replacement. The [Part 5 receipt](5_modular_event_system.md#request-contract) is authoritative.

**Selection test.** With scores 0.70, 0.62 and 0.59 in key order, margin 0.10 and minimum 0.35, the floor is 0.60. The first two qualify. A draw of 0.60 selects the second because `0.60 × 1.32 = 0.792`. With a valid incumbent at 0.58 and switch margin 0.12, a challenger at exactly 0.70 cannot displace it.

## Commitment and changing decisions

Maintain a current commitment with its event instance ID, start time and minimum commitment period. Reevaluate when relevant facts change or a scheduled interval expires.

- Prefer continuing a valid commitment when scores are close.
- Use a configurable switching margin or inertia bonus and a cooldown after a completed decision.
- Allow interruption for explicit invalidation, cancellation or a permitted higher priority request.
- Cancel or suspend through Part 5. Wait for its acknowledgement before assigning the same exclusive resources elsewhere.
- A deferred request remains pending with Part 5. On rejection, record the reason and back off. Do not retry the identical request every tick.
- Keep completed effects intact. A changed preference cannot undo an already committed world change.

If multiple factions request the same exclusive resource or event slot, let the shared event coordinator arbitrate using the deterministic policy from Part 5. Each faction receives an explicit outcome and can reevaluate after a bounded delay.

## Optional multi-step planning

Introduce planning only when selecting one event at a time cannot express a required dependency. Begin with a short, bounded sequence over abstract supported operations.

- Represent a goal as a desired world condition and an operation as declared preconditions and expected effects.
- Search over a snapshot with limits on depth, nodes and time. Use only operations supported by the event catalog.
- Treat predicted effects as hypothetical. Submit the next request through Part 5 and wait for confirmed results.
- Replan when the observed state diverges, a request fails or a relevant revision changes.
- If the search budget is exhausted, return a reason and use a safe fallback or defer.

An example is restoring routine activity after a location becomes available, which may require a completed recovery event before the routine event can start. A full GOAP implementation remains optional until tests show a need.

## Persistence and live/offscreen behavior

The evaluator reads the same logical world records in both modes. Live mode may add confirmed observations, while offscreen mode uses the recorded abstract state. Neither mode should fabricate unavailable observations.

- Persist faction profile revision, relevant memory, current commitment, cooldowns, next evaluation time and random state.
- Use Part 4 world time and pause policy. Bound catch-up work after loading.
- A decision is committed only when the event coordinator accepts it. Preserve pending requests and deduplicate retries by request ID.
- On mode handoff, retain the decision and event ID. Do not select a new decision solely because the player crossed a streaming boundary.
- If a saved profile is missing, suspend evaluation or use an explicitly selected fallback and report it.
- Keep raw native handles and transient callback state out of saved records.

## Proposed configuration

This example is illustrative Kuku data. Values require tuning and are not VISE settings.

~~~json
{
  "schemaVersion": 1,
  "id": "balanced_faction",
  "revision": 1,
  "name": "Balanced Faction",
  "evaluationIntervalSeconds": [15, 25],
  "maxCandidates": 12,
  "selection": {
    "mode": "weighted_shortlist",
    "scoreMargin": 0.1,
    "minimumScore": 0.35
  },
  "commitment": {
    "minimumSeconds": 30,
    "switchMargin": 0.12,
    "retryBackoffSeconds": 10,
    "cooldownSeconds": 20
  },
  "variation": {
    "enabled": true,
    "seedPolicy": "persist_per_faction"
  },
  "decisionTypes": [
    {
      "id": "routine_activity",
      "considerations": [
        { "input": "scheduleFit", "curve": "linear", "weight": 2, "fallback": 0.5 },
        { "input": "spotAvailability", "curve": "linear", "weight": 1, "unknown": "defer" }
      ],
      "eventDefinitionId": "routine_activity",
      "eventDefinitionRevision": 1,
      "requestTtlSeconds": 10
    }
  ]
}
~~~

Require scores, margins and fallbacks in [0, 1], finite ordered intervals, positive integer candidate limits, positive timeouts and nonnegative finite weights with a positive finite total. Validate unique IDs and pinned event references. Show inherited settings and the impact of editing a shared profile. Apply profile revisions at a defined boundary.

### Harbor integration test

Assign `balanced_faction` revision 1 to `custom_harbor` in `world_harbor`. Pin the profile in world state. At world revision 17 and 120,000 ms, supply a schedule fit of 0.8 and two free seats out of two at `conversation_corner`. Require two eligible members, no incompatible commitment and an allowed execution mode. Define `spotAvailability` as confirmed free seats divided by positive capacity. The score is `(1.6 + 1) / 3`, or 0.866667 after rounding.

| Checkpoint | Expected result |
| --- | --- |
| Selection | The sole candidate clears 0.35. Submit [Part 5's request](5_modular_event_system.md#proposed-data-format) with the next sequence 42 and expiry 130,000 ms. No selection draw occurs. |
| Admission | An accepted receipt binds the commitment to `event_0042`. If another request took a seat first, Part 5 defers or rejects without a commitment. |
| Reload mid-activity | Recover the same event, pair and remaining duration. A missed notification triggers a state read, never a second request. |
| Completion at 150,000 ms | With uninterrupted progress, release member and seat claims and begin the configured 20-second cooldown. The same candidate becomes eligible at 170,000 ms, subject to fresh checks. |

Bound evaluation by both factions serviced and candidates inspected per tick. Coalesce repeated change notifications by faction. Order due factions by next evaluation time then ID and retain unserved work. A time limit can pause work, but only complete evaluations may publish a decision. Measure queue age, candidate count and worst observed tick cost before choosing shipping caps.

## VISE integration

- Keep scoring and candidate generation in plain Luau modules with a testable world-state adapter.
- Run bounded evaluation work through `vise.on_tick`. Stagger factions and spread work over ticks.
- Use `vise.events` for transient notifications of committed changes. Re-read authoritative state before making a decision.
- `mission_flow` can help with explicit lifecycle transitions. It does not supply utility scoring or a faction planner.
- Use `vise.storage` for versioned records within verified host limits. Keep one authoritative state owner and check write results.
- The live streaming experiment did not establish simultaneous distant simulation. Use Part 4 records for offscreen evaluation.

No complete vanilla faction decision tree or supported interface for replacing it was established in the inspected SDK. Kuku's faction decisions remain separate from the game's NPC behavior.

## Editor and diagnostics

- [ ] Let players duplicate built in profiles and edit preferences, intervals and variation.
- [ ] Provide curve previews and validation with understandable units.
- [ ] Show candidate scores, hard exclusions, input age and the selected reason.
- [ ] Allow a deterministic test seed and replay against a recorded snapshot.
- [ ] Display current commitment, pending request, cooldown and next evaluation time.
- [ ] Warn about unreachable decision types, missing event definitions and excessive budgets.
- [ ] Show decision churn, rejected requests and evaluation cost over time.

## Acceptance criteria

- [ ] Changing a relevant input changes the evaluated scores or eligibility as expected.
- [ ] Identical snapshots, profile revisions and random state produce identical selections.
- [ ] Unknown or stale inputs follow their declared policy.
- [ ] Similar scores do not cause repeated switching every tick.
- [ ] Invalid requests cannot bypass Part 5 validation or duplicate exclusive reservations.
- [ ] Save/load and live/offscreen transitions preserve commitments and do not reroll completed decisions.
- [ ] A bounded evaluation budget prevents a large world from monopolizing the game tick.
- [ ] A debug trace explains why a candidate was excluded, selected or deferred.

## Delivery order

1. Define snapshot, profile, candidate and request contracts with offline tests.
2. Implement eligibility checks and weighted utility scoring.
3. Add seeded selection, commitment and cooldown policies.
4. Integrate Part 5 requests and Part 4 persistence using test adapters.
5. Add diagnostics, profile editing and performance tests.
6. Evaluate bounded planning only if specific multi-step requirements remain.

## Sources

- [David Graham, An Introduction to Utility Theory](https://www.gameaipro.com/GameAIPro/GameAIPro_Chapter09_An_Introduction_to_Utility_Theory.pdf) covers scoring, response curves, selection and inertia.
- [Kevin Dill, Dual-Utility Reasoning](https://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter03_Dual-Utility_Reasoning.pdf) discusses combining ranked categories with weighted selection.
- [Jeff Orkin, Three States and a Plan](https://www.gdcvault.com/play/1013282/Three-States-and-a) describes a game AI use of planning alongside state machines.
- [Epic StateTree overview](https://dev.epicgames.com/documentation/en-us/unreal-engine/overview-of-state-tree-in-unreal-engine) describes states, tasks and transitions as a reference architecture. It does not establish GTA VI support.
- [VISE gameplay libraries](https://github.com/letilav0/VISE/blob/v0.9.10/docs/gameplay-libs.md) documents available helper libraries.
- [Local VISE research](../docs/VISE_RESEARCH.md) records installed SDK findings and live experiment limitations.
