# Kuku Gang System

A GTA VI faction system mod in development using VISE. The [implementation tracker](docs/roadmap/00_tracker.md) covers the autonomous system, editors and testing.

**Offline development build.** The Harbor example runs autonomous paired activities, persists decisions and supports an offline editor. Live NPC creation is disabled. See the [compatibility matrix and recovery guide](docs/phase11.md) before trying the [editor walkthrough](docs/phase10.md).

## Offline tests

Use Node.js 24 and VISE Offline Luau 0.1.0 on Windows x64. Place the extracted SDK beside the repository at `../vise sdk/VISE-Offline-Luau-0.1.0-windows-x64` or set `VISE_SDK` to the folder containing `bin/vise-offline-demo.exe`. From the repository root run

```powershell
node tests/run.mjs
```

The runner checks the six design fixtures, loads [the package](packages/kuku) in a temporary directory and compares two fresh VISE sessions. It returns a nonzero exit code on failure. No game installation, npm install or live native calls are required.

### Verification records

- [Phase 01 · Foundation and offline harness](docs/phase01.md)
- [Phase 02 · Faction presets and saved looks](docs/phase02.md)
- [Phase 03 · Territory placement, schedules and activities](docs/phase03.md)
- [Phase 04 · Member types, attributes and population reconciliation](docs/phase04.md)
- [Phase 05 · World slots, recovery and cold-restart evidence](docs/phase05.md)
- [Phase 06 · Conflict transitions](docs/roadmap/06_conflicts.md)
- [Phase 07 · Modular events and reservations](docs/roadmap/07_events.md)
- [Phase 08 · Faction decisions](docs/phase08.md)
- [Phase 09 · Live capability ledger](docs/phase09.md)
- [Phase 10 · Offline editor workflow](docs/phase10.md)
- [Phase 11 · Integration tests, measurements and limitations](docs/phase11.md)

## Roadmap

1. [Factions and presets](roadmap/1_factions_and_presets.md)
2. [Faction territories](roadmap/2_faction_territories.md)
3. [NPC and AI type presets](roadmap/3_npc_and_ai_type_presets.md)
4. [Persistent faction conflicts](roadmap/4_persistent_faction_conflicts.md)
5. [Modular event system](roadmap/5_modular_event_system.md)
6. [Faction action AI](roadmap/6_faction_action_ai.md)

## Research

See [VISE research](docs/VISE_RESEARCH.md) for SDK findings, live experiment limitations and integration requirements. The [experiments](experiments) directory contains diagnostic source files. Review the ownership warnings before running any probe in a game session.

The roadmap describes proposed functionality. A playable mod and verified live NPC integration are not included yet.
