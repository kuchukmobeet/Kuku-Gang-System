# Phase 05 · World checkpoints

[Checklist](roadmap/05_checkpoints.md) · [Slot controller](../packages/kuku/scripts/lib/slots.luau) · [Storage tests](../tests/phase05.luau)

## Using a slot

Choose an existing ID or explicitly create a new world. Names can repeat. The ID distinguishes saves. No automatic GTA save association is assumed. Use **Save now**, then **Suspend or switch** before loading a game save. While suspended, world progression and edits stop. Resume only when the correct save is active. A dirty world must save successfully before switching.

Both banks share the package file `<scripts_dir>/.data/kuku.json`. With the host stopped, back up the whole file before recovery. If storage appears empty, verify the package ID, location and backup first. A malformed file can look like a new install. No automatic creation or clearing is performed. With a missing or unreadable file both banks may be lost. Restore a known good backup while the host is stopped.

## Recovery decisions

| Observation | Response |
| --- | --- |
| Write throws, returns false or fails readback | Keep dirty state and the previous accepted bank. Retry up to three attempts automatically, then offer manual save. |
| Interrupted write leaves a bad logical bank | Recover the other valid bank with a fallback warning. |
| Two valid unequal sequences | Load the highest valid sequence regardless of bank letter. |
| Equal sequences with divergent data or a newer schema | Suspend and refuse the load. Preserve both values. |
| Schema 1 | Add the five reserved sections to a copy and validate references. Write only the opposite bank after success. |
| Successful memory-only write | Report in-session acceptance. This cannot establish disk persistence. |
| Slot reload | New session, preserved logical claims and no retained native bindings. Physical replacements stay blocked pending independent teardown confirmation. |

The writer coalesces meaningful edits over eight ticks and clock-only changes over 120 ticks. Size admission reserves both banks of every slot and includes unrelated package keys. The estimator rounds up fractional and escaped values. Deep authored subtrees stay inside the same checkpoint as numbered parts. Physical handles, callbacks and requests are excluded.

## Offline host evidence

Run `node tests/run.mjs` with the [offline SDK setup](../README.md#offline-tests). The [cold test](../tests/cold.mjs) creates disposable directories, runs the package, closes the process and launches the same executable against the saved file. On clean checkout `13694be`, the measured writes were

| Bank | Sequence | Nodes | Estimated bytes | Setter time in ms |
| --- | ---: | ---: | ---: | ---: |
| A | 1 | 161 | 2,338 | 0.0791 |
| B | 2 | 557 | 9,982 | 0.1449 |
| A | 3 | 559 | 10,043 | 0.2005 |

Both values occupied 19,999 bytes on disk. A fresh process recovered revision 5 at 1,000 ms with 0.25 ms carry, six member IDs and two patrol claims. No writes occurred on recovery. Timing uses the offline VISE performance clock around the setter alone. This is a sample, with no live-game latency guarantee.

The [host probe](../tests/limits.luau) accepted depth 8, 1,024 nodes, a 16,384-byte string and a 65,536-byte file. One more unit failed in each case, consistent with the [tagged-source notes](VISE_RESEARCH.md#storage-guarantees-by-version). The file overflow returned false. The value-limit errors threw. The 128-byte key and 256-key limits are enforced by preflight and have not been independently measured in the game bundle.
