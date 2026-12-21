# Director Lab

Compare recorded sessions without starting Godot, a gateway or a cloud service. The standalone
script uses Python 3.9+ from the repository. PNG checks are optional and require Pillow.
See [Director](director.md) for recording and permissions. This script stays in the source tree,
outside the runtime addon.

```sh
python tools/director_lab/compare.py after.json --baseline before.json \
  --budget 16.667 --max-regression 10 --ceiling 25 --json report.json --html report.html
python tools/director_lab/compare.py page0.json page1.json \
  --baseline old0.json --baseline old1.json --png old.png new.png --max-mae 4
python -m pytest -q tests/test_director_lab.py
```

Record a fixed number of frames per marker, at the same resolution, camera position, seed,
renderer and warmup in each build. Use a fresh recording per run. Export the entire session,
or pass each report page in offset order after stopping. Live and truncated sessions, missing
or overlapping offsets, clock resets, dropped markers, invalid intervals and mismatched devices
or scenarios return code 2. Source hashes accompany the report. Matching metadata alone cannot
guarantee equivalent scenes or eliminate system noise. Track version and machine alongside results.

## Interpreting a report

- Each segment uses the half-open interval from its marker to the next. The final segment ends
  at the total sample count. FPS uses total frames divided by total duration. Percentiles use
  nearest rank. Each peak includes the original counters for that frame.
- The budget measures over-budget frames and the longest consecutive run. An optional ceiling
  applies to each p95. Relative checks use the same marker order and sample count per segment.
  Multiple camera angles can therefore reveal a regression that an overall average would hide.
- PNG comparison works at native size, comparing the largest channel changes on black and white
  backgrounds. It reports changed pixel count, bounding box and mean absolute error in 8-bit
  units. Exact comparison needs deterministic capture. A changed image can be intentional.
- Code 0 means measured and within the configured thresholds. Code 1 means measured and at least
  one gate failed. Code 2 means the measurement is invalid or unavailable. For headless sessions
  frame times only measure that process. Verify visual quality in a rendered game.
- No network calls. The HTML has no script or remote dependencies. Keep it with the JSON report.
