# Phase 8 · Faction decisions

Run `node tests/run.mjs` with the Windows offline SDK. The [scenario tests](../tests/phase08.luau) exercise the Part 6 JSON policy against the Part 5 pinned definition. The [cold test](../tests/cold.mjs) inspects the on-disk banks and restarts the host in a separate process.

A configured faction can propose a spot activity or a site activity at its own territories. Other factions' private records are excluded. Supply relationships, schedules and outside event intelligence via timestamped observations. Expired soft observations use the profile fallback. Availability is recalculated from seats. A standalone conflict excludes its fighters from selection. The coordinator checks claims again. Autonomous attack targeting, combat balance and inferred intelligence are outside the tested routine policy.

One scheduler pass evaluates one due faction in the menu host. Sorted site and action keys rotate after the configured scoring budget. The latest trace retains exclusions, weighted inputs, fallback use, observation age, draw and result. A pending submission holds its original request. The event transaction updates feedback and starts cooldown at completion. The next scheduler pass can retire settled autonomous receipts in sequence. Unresolved manual requests, pending physical effects and linked conflicts can prevent retirement. Slot capacity checks still apply.

## Optional search decision

A future vehicle encounter might require obtaining a suitable vehicle before departure. The current world has no verified vehicle availability, reservation or acquisition effect. Search over that dependency would produce an unverifiable plan. Keep search disabled until those contracts exist. The current bounded evaluator returns wait after exhausting its candidate window, carries its cursor forward and consumes no selection draw. The rotation and utility tests cover that fallback. No GOAP planner is shipped.

## Limits

The host limits a checkpoint to 1,024 nodes. The tested active Harbor world reaches 809. Larger catalogs, traces or concurrent instances may hit command or checkpoint limits. The editor should keep an unsaved draft when admission fails. World time and observations are explicit inputs. No test here proves live schedules, NPC behavior or game save association.
