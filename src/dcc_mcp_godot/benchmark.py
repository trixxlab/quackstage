"""Measure rendered frames in a separate graphical Godot process."""

import argparse
import json
import math
import statistics
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageChops, ImageStat

from .tasks import queue_path

PROBE = """
extends SceneTree
func _initialize():
    call_deferred("_measure")

func _measure():
    var args = OS.get_cmdline_user_args()
    if DisplayServer.get_name() == "headless":
        quit(2)
        return
    var packed = load(args[0])
    if not packed is PackedScene:
        quit(3)
        return
    var scene = packed.instantiate()
    root.add_child(scene)
    current_scene = scene
    for i in range(int(args[3]) + 1):
        await RenderingServer.frame_post_draw
    var last = Time.get_ticks_usec()
    var samples = []
    var ram = 0
    var video = 0
    var calls = 0
    for i in range(int(args[2])):
        await RenderingServer.frame_post_draw
        var now = Time.get_ticks_usec()
        samples.append(now - last)
        last = now
        ram = max(ram, Performance.get_monitor(Performance.MEMORY_STATIC))
        video = max(video, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
        calls = max(calls, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
    if root.get_texture().get_image().save_png(args[1] + "/frame.png") != OK:
        quit(4)
        return
    var f = FileAccess.open(args[1] + "/samples.json", FileAccess.WRITE)
    if f == null:
        quit(5)
        return
    f.store_string(JSON.stringify({"frame_us":samples, "godot_static_bytes":ram if ram else null,
        "godot_video_bytes":video if video else null, "max_draw_calls":calls,
        "adapter":RenderingServer.get_video_adapter_name(),
        "version":Engine.get_version_info().string,
        "renderer":RenderingServer.get_current_rendering_method()}))
    f.close()
    quit()
"""


def summarize(out, frames, baseline, min_fps, max_diff):
    data = json.loads((out / "samples.json").read_text())
    if not isinstance(data, dict):
        raise ValueError("Invalid sample record")
    times = data.pop("frame_us", None)
    if (
        not isinstance(times, list)
        or not times
        or len(times) != frames
        or any(type(t) not in (int, float) or not 0 < t <= 300_000_000 for t in times)
    ):
        raise ValueError("Invalid frame times")
    times.sort()
    data["frames"] = frames
    data["fps"] = 1e6 * frames / sum(times)
    for n in (50, 95, 99):
        data[f"p{n}_ms"] = times[math.ceil(frames * n / 100) - 1] / 1000
    with Image.open(out / "frame.png") as im:
        rgb = im.convert("RGB")
    if all(lo == hi for lo, hi in rgb.getextrema()):
        raise ValueError("Uniform frame, check scene and camera")
    data["resolution"] = rgb.size
    data["passed"] = data["fps"] >= min_fps
    if baseline:
        with Image.open(baseline) as ref:
            if ref.size != rgb.size:
                raise ValueError("Different baseline resolution")
            diff = ImageChops.difference(rgb, ref.convert("RGB"))
        diff.save(out / "diff.png")
        data["mean_rgb_diff"] = sum(ImageStat.Stat(diff).mean) / 765
        data["passed"] &= data["mean_rgb_diff"] <= max_diff
    return data


def measure_once(a, root, out, baseline):
    with tempfile.TemporaryDirectory() as tmp, (out / "godot.log").open("wb") as log:
        probe = Path(tmp) / "probe.gd"
        probe.write_text(PROBE, encoding="utf-8")
        renderer = ["--rendering-method", a.renderer] if a.renderer else []
        subprocess.run(
            [
                a.godot,
                "--path",
                str(root),
                *renderer,
                "--disable-vsync",
                "--audio-driver",
                "Dummy",
                "--script",
                str(probe),
                "--",
                a.scene,
                out.as_posix(),
                str(a.frames),
                str(a.warmup),
            ],
            stdout=log,
            stderr=subprocess.STDOUT,
            check=True,
            timeout=300,
        )
    if b"ERROR:" in (out / "godot.log").read_bytes():
        raise ValueError("Engine errors, see godot.log")
    report = summarize(out, a.frames, baseline, a.min_fps, a.max_diff)
    report.update(
        scene=a.scene,
        warmup=a.warmup,
        min_fps=a.min_fps,
        max_diff=a.max_diff if baseline else None,
        max_p95_ms=a.max_p95_ms,
    )
    if a.max_p95_ms is not None:
        report["passed"] &= report["p95_ms"] <= a.max_p95_ms
    return report


def measure_series(a, root, out):
    """Compare fresh processes against one fixed frame, with separate timing gates."""
    runs = []
    baseline = a.baseline
    for i in range(1, a.repeat + 1):
        folder = out / f"run-{i:02d}"
        folder.mkdir()
        report = measure_once(a, root, folder, baseline)
        if baseline is None:
            baseline = folder / "frame.png"
        (folder / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        for key in ("adapter", "renderer", "version", "resolution"):
            if runs and report[key] != runs[0][key]:
                raise ValueError(f"{key} changed in {folder.name}, cannot compare runs")
        runs.append(report)
    rates = [r["fps"] for r in runs]
    median = statistics.median(rates)
    spread = 100 * (max(rates) - min(rates)) / median
    return {
        "scene": a.scene,
        "repeat": len(runs),
        "reference": "external" if a.baseline else "run-01/frame.png",
        "median_fps": median,
        "spread_pct": spread,
        "max_spread_pct": a.max_spread_pct,
        "worst_p95_ms": max(r["p95_ms"] for r in runs),
        "worst_mean_rgb_diff": max(r.get("mean_rgb_diff", 0) for r in runs),
        "runs": runs,
        "passed": all(r["passed"] for r in runs)
        and (a.max_spread_pct is None or spread <= a.max_spread_pct),
    }


def main(argv=None):
    p = argparse.ArgumentParser(prog="dcc-mcp-godot benchmark")
    p.add_argument("--project", type=Path, required=True)
    p.add_argument("--scene", required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--godot", default="godot")
    p.add_argument("--frames", type=int, default=300)
    p.add_argument("--warmup", type=int, default=60)
    p.add_argument("--baseline", type=Path)
    p.add_argument("--repeat", type=int, default=1, help="Independent launches (1-10)")
    p.add_argument("--max-p95-ms", type=float, help="Maximum p95 frame time in each run")
    p.add_argument(
        "--max-spread-pct", type=float, help="Maximum FPS range / median as a percentage"
    )
    p.add_argument("--min-fps", type=float, default=0)
    p.add_argument("--max-diff", type=float, default=0.01)
    p.add_argument("--renderer", choices=["gl_compatibility", "forward_plus", "mobile"])
    a = p.parse_args(argv)
    root = a.project.resolve()
    out = a.out.resolve()
    if not (
        1 <= a.frames <= 100000
        and 0 <= a.warmup <= 100000
        and 0 <= a.max_diff <= 1
        and 0 <= a.min_fps < math.inf
        and 1 <= a.repeat <= 10
        and (a.max_p95_ms is None or 0 < a.max_p95_ms < math.inf)
        and (a.max_spread_pct is None or (a.repeat > 1 and 0 <= a.max_spread_pct < math.inf))
    ):
        p.error("Invalid measurement limits")
    try:
        queue_path(root)
        scene = (root / a.scene[6:]).resolve()
        if not a.scene.startswith("res://") or root not in scene.parents or not scene.is_file():
            raise ValueError("Expected an existing res:// scene")
        if a.baseline and not a.baseline.is_file():
            raise ValueError("Missing baseline image")
        out.mkdir(parents=True, exist_ok=False)
        if a.repeat == 1:
            report = measure_once(a, root, out, a.baseline)
        else:
            report = measure_series(a, root, out)
        (out / "report.json").write_text(json.dumps(report, indent=2))
        print(json.dumps(report))
        return 0 if report["passed"] else 1
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as e:
        print(json.dumps({"error": str(e)}))
        return 2
