# Director · local test tools for Godot

This branch starts at upstream v0.16.1. It keeps the original package name and version for compatibility. Identify a build by its Git commit and wheel digest. Use a separate virtual environment for each fork. Do not mix the two packages in one environment.

## Enable on a disposable project

Install the plugin normally and use a local, authenticated editor bridge. Add this key to project.godot in the test copy, restart the editor, then run the scene.

```ini
[dcc_mcp]
director/enabled=true
```

With this flag off, the standard playback and monitoring paths stay active. No game-specific scenes, profiles, paths or additional network services are needed.

1. Call get_runtime_status. The director dictionary gives the replay state, scheduled event offsets, number of dispatched events and fill level of the sample window.
2. Call start_recording, then issue simulate_mouse_move and simulate_mouse_click pairs through the bridge. Call stop_recording. Keep the viewport, language, scene and initial UI state identical on replay. The recorded frames reflect the local run, including client latency.
3. Restore the initial state, then call replay_recording. Poll get_runtime_status until director.state equals completed. Check offsets against the event frames relative to the first recorded frame. Independently assert the UI result. Frame-indexed recordings allow 1 to 100 events spanning at most 900 frames. Absolute pointer events and balanced presses of buttons 1 through 3 are supported. A scene change cancels playback and releases a held button. Replays without frame data use the upstream path.
4. Call run_stress_test with frames set to 120. The additional window field includes the latest available process intervals, capped at 120, raw milliseconds, mean, fps, nearest-rank p95 and p99 and the count over 1000/30 ms. This is a retrospective wall-clock observation. It includes stalls and editor overhead. Benchmark dedicated exports separately.

Use a separate non-shipping copy and test data for automation. The adapter can control the running scene. Keep tokens local and do not package the plugin, manifests, receipts, settings or private profiles with games.

## Reproduce the smoke test

Run Godot 4.8 with `--headless --path <test-project-with-installed-addon> --script <checkout>/tests/director_smoke.gd`. The process returns a non-zero status on failure. Tests cover integer-valued JSON floats, invalid inputs, scene cancellation, monitoring and event offsets. In a new project also check actual click effects, not only the scheduler.
