# 09.02 · A main-menu signal independent of script ticks

**Verified scope.** One visible main pause menu and return to play on 2026-12-31, Windows x64, Tequila Native 1.1.0-rc1, VISE 1.2.0, target 1.0.2.1. Kuku revision `7e368a6`. Story free roam, seated outside a hair salon. The [earlier walking and ground checks](phase09-members.md#0902--walking-verified-pause-still-open) cover position, exact and fallback ground and actual pedestrian movement. No gameplay writes or object enumeration were needed.

## Evidence

The [external diagnostic](../experiments/pause/watch.cpp) sampled the main list independently about every 108 ms. An initial 115-second trial with ineffective Escape taps remained hidden. A second run and overlapping independent reader recorded the same close transition. Both readers inspected the same process. The user opened the menu manually and confirmed its visible state and subsequent gameplay.

| Local time | Observation |
| --- | --- |
| 23:38:12.900 | Main menu hidden, sample 1140 |
| 23:38:13.875 | Main menu visible, sample 1149 |
| 23:38:25.911 | Independent reader also started visible |
| 23:38:34.619 | Still visible, first reader sample 1340 |
| 23:38:34.927 / .943 | Both returned unknown while the menu closed |
| 23:38:35.255 / .271 | Both returned hidden |
| 23:38:40 | Fresh script probe had reached tick 120 with the timer advancing and both native pause flags false |

The visible span was at least 20.744 seconds. Only one complete cycle was captured. The first script probe had already reached its 6,000-tick limit. A new [callback probe](../experiments/pause_gap.luau) was staged during the visible menu and began logging after resume. The [earlier callback timing test](phase09-tequila.md) independently recorded a callback gap across pause. All temporary Luau files were removed. GTA stayed open.

## Detection and limits

[VISE's compatibility implementation](https://github.com/letilav0/VISE/blob/v1.2.0/compat/vicehook/src/vh_0340.inc#L2476-L2526) treats a 250 ms tick gap as paused and unavailable, dropping knowledge of map and pause-menu state. A hitch can create the same gap. The [native UI visibility check](https://github.com/letilav0/VISE/blob/v1.2.0/core/src/game_ui.cpp#L4602-L4649) provides an independent observation. Kuku's [shared reader](../experiments/pause/visibility.hpp) requires a unique component and two matching samples. Missing, inconsistent or transitional data returns unknown.

The [experimental VISE adapter](../experiments/pause/plugin.cpp) samples only HUD visibility on render callbacks and publishes a snapshot on explicit request. It increments a counter on state changes or a sampling gap of 250 ms. The [Luau reader](../experiments/pause/reader.luau) rejects stale, duplicate and missing responses. [Field.sample](../packages/kuku/scripts/lib/field.luau) requires consecutive hidden observations with the same counter, session continuity, world readiness, both flags clear and advancing game time. Unknown evidence denies time and placement. Main-list visibility alone cannot establish gameplay, child menus, map status, save identity or teardown.

**Integration limit.** The external diagnostic verified the visibility source. The adapter compiled and its components passed offline tests. The running session did not load the new plugin. Verify the render callback, reply channel and uninterrupted counter across a real menu cycle before connecting this to production. Reset observations whenever a script, reader or world restarts.

## Reproduction

1. In an x64 MSVC developer shell run `./experiments/pause/build.ps1 -OutputDirectory <new-directory>`. The optional `-IncludeDirectory` accepts the same pinned VISE 1.2.0 header as the lifetime experiment. Synthetic tests run before building the diagnostic.
2. Verify the Native executable and fresh VISE log. This host used executable SHA-256 `624042FAB0C0C970BD3270A323AB8B18EB002700B3A0AD380B517FD2A4CFC489`, loader size 185020416, mapped image 184995840 and timestamp `0x6AF783D4`. The diagnostic checks the native path suffix, both sizes, architecture and timestamp.
3. Run `watch.exe <native-game-pid> 90` outside the game. It only reads the build identity and the main-list visibility data. Open the main pause menu, leave it visible, resume and compare the timestamped transitions with actual gameplay and a fresh callback probe. Treat any unknown interval as unavailable.
4. Run `node tests/run.mjs`. Two VISE Offline 0.1.0 VMs passed 2,852 assertions each and 653 runner checks overall. The separate native tests covered flag combinations, torn reads, missing or duplicate entries, expiry and transitions between ticks.
