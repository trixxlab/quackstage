# Director · local test tools for Godot

This branch starts at upstream v0.16.1. It keeps the original package name and version for compatibility. Identify a build by its Git commit and wheel digest. Use a separate virtual environment for each fork. Do not mix the two packages in one environment.

## Enable on a disposable project

Install the plugin normally and use a local, authenticated editor bridge. Add this key to project.godot in the test copy, restart the editor, then run the scene.

```ini
[dcc_mcp]
director/enabled=true
```

With this flag off, the standard playback and monitoring paths stay active: replay_recording keeps the frame spacing too, but answers when the replay ends instead of running in the background. No game-specific scenes, profiles, paths or additional network services are needed.

1. Call get_runtime_status. The director dictionary gives the replay state, scheduled event offsets, number of dispatched events and fill level of the sample window.
2. Call start_recording, then play, or issue simulate_* calls through the bridge. Call stop_recording. The recording holds every key, input action, mouse button and mouse motion the game window received, including your own. Pass `source: tools` to keep only the simulated input, for example when a person may move the pointer during an automated run. Gamepad events are counted under `ignored` but not recorded. The answer lists at most 100 events; the game keeps up to 2,000. Keep the viewport, language, scene and initial UI state identical on replay. The recorded frames reflect the local run, including client latency.
3. Restore the initial state, then call replay_recording. Poll get_runtime_status until director.state equals completed. Check offsets against the event frames relative to the first recorded frame. Independently assert the UI result. Without events, it replays the whole recording kept by the game. Frame-indexed recordings allow 1 to 2,000 events spanning at most 900 frames. Keys, input actions, relative mouse motion and balanced presses of buttons 1 through 9 are supported, including two buttons held at once. A scene change cancels playback. Whatever is still held at the end or on cancellation is released. Playback continues while the game is paused. Replays without frame data are played as an input sequence.
4. Call run_stress_test with frames set to 120. The additional window field includes the latest available process intervals, capped at 120, raw milliseconds, mean, fps, nearest-rank p95 and p99 and the count over 1000/30 ms. This is a retrospective wall-clock observation. It includes stalls and editor overhead. Benchmark dedicated exports separately.

Use a separate non-shipping copy and test data for automation. The adapter can control the running scene. Keep tokens local and do not package the plugin, manifests, receipts, settings or private profiles with games.

## Reproduce the smoke test

Run Godot 4.8 with `--headless --path <test-project-with-installed-addon> --script <checkout>/tests/director_smoke.gd`. The process returns a non-zero status on failure. Tests cover integer-valued JSON floats, invalid inputs, scene cancellation, monitoring and event offsets. In a new project also check actual click effects, not only the scheduler.

## Director sessions and scene inventory (P13–P20)

Keep the existing `dcc_mcp/director/enabled=true` setting in the disposable project. Restart the running scene after changing it. The runtime keeps the legacy 120-interval window. Extended recording and scene inspection each require an explicit request. No new socket, autoload, launcher, manifest or package name is involved.

### Collect a segment

Send the JSON objects below separately as parameters to `run_stress_test` through the authenticated bridge. Its existing schema accepts additional properties. Each successful extension result is under `director` and is also available through `get_test_report`. Calling `run_stress_test` with `frames` alone still runs the original monitor request.

```json
{"director":{"op":"begin","label":"approach","fps":60,"warmup":30,"samples":600}}
```

Wait until `get_runtime_status.director.session.warmup_left` reaches zero and perform the first part of the test. Mark the next action before issuing the input.

```json
{"director":{"op":"mark","label":"trigger effect"}}
```

Use `get_runtime_status` or the explicit status request to check collection progress. After the configured number of measured intervals the session state becomes `complete`. Use `stop` only to finish a running collection early. A second begin request while active returns an error. Starting again after completion discards the previous in-memory data.

```json
{"director":{"op":"status"}}
```

```json
{"director":{"op":"stop"}}
```

```json
{"director":{"op":"report","offset":0,"limit":120}}
```

Repeat with the returned `next` offset until it is -1. The summary describes the full collection as of the request. For stable pagination, finish recording first. The default capture is 600 measured intervals, no warmup and a 60 Hz target. Accepted ranges are 1–1,200 intervals, 0–300 discarded warmup intervals, a 1–360 Hz target, 1–120 rows per response and 64 markers including the initial label and automatic scene changes. Labels are printable strings up to 64 characters. They may become part of local logs. Avoid sensitive data in labels, resource paths or node names.

### Interpret the session

`director.session.v1` contains `columns` and matching `rows`. A row gives the engine process frame, elapsed wall time and process interval in milliseconds, process and physics monitor milliseconds, draw calls, rendered primitives, active objects in 2D and 3D, node count and static memory in bytes. Process intervals use a monotonic clock and ignore game time scale. Repeated or decreasing timestamps are skipped and counted. Engine monitors can be delayed, unsupported or zero, particularly on a headless driver. Draw calls and primitives are engine counters. They cannot establish GPU frame time or windowed frame rate.

- P13 expands the retrospective window and session summaries with median, p90, p95, p99, worst interval, median absolute deviation and elapsed duration. Percentiles use nearest rank. Throughput divides completed frames by total wall time.
- P14 reports the fraction above budget, total excess milliseconds and the longest consecutive run of misses. A spike reaches both twice the target period and 2.5 times the observed median. This separates isolated stalls from steady overload.
- P15 associates up to 16 worst spikes with frame numbers and marker indices. The first interval after a marker belongs to its segment. Offsets are zero-based. Segment end offsets are exclusive. Scene changes and dropped markers are explicit.
- P16 adds bounded series and a separate, optional local export. Bridge polling and inventory calls themselves can produce measurable stalls. Collect an unobserved baseline and use a separate run for inspection.

Local JSON output additionally requires a project setting under `[dcc_mcp]` named `director/allow_export=true`. No file is written until an explicit export of a finished, non-empty session.

```json
{"director":{"op":"export"}}
```

Godot chooses `user://director-<process>-<timestamp>.json`. Callers cannot supply a filename. Repeating the operation for the same session returns its existing location. The JSON file contains all rows in a single page. Use a disposable user-data directory and remove reports after the analysis if they contain private labels.

### Inspect a scene

```json
{"director":{"op":"inventory","root":".","nodes":512,"examples":8,"budget_ms":8}}
```

The optional root is a relative child path under the current scene. Traversal is breadth first, with ordinary children only. Absolute paths, parent traversal, unique-name shortcuts and property paths are rejected. The default values are shown above. Limits are 2,048 nodes, 24 examples per category and 20 ms of soft time budget, checked between nodes. Set `examples` to 0 for aggregates only. Check `truncated`, `node_limit_hit`, `budget_exceeded`, `partial_lists` and `visited` before comparing two scans. Subdivide large scenes into named roots. A single busy node can exceed the remaining time.

- P17 inventories collision bodies and areas, enabled and disabled shapes, layer membership, frozen and sleeping rigid bodies, and observed rigid and character speeds. Units remain separate for 2D and 3D. A missing collision shape or layer can be intentional. Only the first 32 shape owners per object are counted.
- P18 separates CPU and GPU emitters, configured capacity, emitting capacity, one-shot effects and lifetimes. Emitting capacity uses each GPU emitter’s amount ratio. Particle lifetimes, visibility and culling can change the number actually drawn.
- P19 counts mesh nodes, MultiMesh instance ranges, material references, shared material objects and shader resources. The first 16 surfaces of each mesh are examined. Tags are scan-local. Material slots include particle process materials. Inherited CanvasItem state and chained passes are outside this inventory. No shader code, material uniform contents or arbitrary properties are exported.
- P20 adds deterministic statistics tests, a small live scene with 2D and 3D nodes, runtime checks of option handling and pagination, and a Python integration test using a disposable project and private user data.

### Reproduce the extension checks

Set `GODOT` to a Godot 4 console executable. From the repository root with the development dependencies installed, run the focused integration tests.

```sh
python -m pytest -q -rs tests/test_director_integration.py
```

Alternatively use the installed test copy and run `tests/director_smoke.gd` followed by `tests/director_session_smoke.gd` with the headless command above. The latter enables local export for its own process and writes two files under that copy’s user directory. A six-row synthetic series checks exact values. A second session records 120 real runtime intervals with five warmup intervals in a disposable fixture. Its timings describe only that fixture.

Windows verification on 2026-12-21 used Godot 4.8 stable console with the headless driver. The existing suite passed 21 assertions and the session suite passed 68. The focused Python run included the integration, package, Godot resources, typed playtest actions and three bridge suites. It passed 107 tests with three platform skips for unavailable symbolic-link creation, POSIX permission bits and FIFOs. Ruff formatting and lint passed for the new Python test. This covers the in-process runtime dispatcher and adapter forwarding with a test double. A full authenticated editor connection and GPU profiling were outside this run.

See [Director Lab](director_lab.md) for offline regression checks by marker and PNG comparison.
