"""Regression tests for benchmark repeatability and its performance gates."""

import json
from pathlib import Path

import pytest
from PIL import Image

from dcc_mcp_godot import benchmark


def launch(tmp_path, monkeypatch, times, *, colors=None, adapters=None, options=()):
    (tmp_path / "project.godot").touch()
    (tmp_path / "main.tscn").touch()
    calls = []

    def render(argv, **kwargs):
        folder = Path(argv[-3])
        i = len(calls)
        calls.append(folder.name)
        assert not (folder / "samples.json").exists()
        image = Image.new("RGB", (2, 1))
        image.putpixel((0, 0), colors[i] if colors else (255, 0, 0))
        image.save(folder / "frame.png")
        data = {
            "adapter": adapters[i] if adapters else "gpu",
            "version": "fixture",
            "renderer": "gl_compatibility",
            "frame_us": times[i],
        }
        (folder / "samples.json").write_text(json.dumps(data))

    monkeypatch.setattr(benchmark.subprocess, "run", render)
    out = tmp_path / "out"
    code = benchmark.main(
        [
            "--project",
            str(tmp_path),
            "--scene",
            "res://main.tscn",
            "--out",
            str(out),
            "--repeat",
            str(len(times)),
            "--frames",
            "2",
            *options,
        ]
    )
    return code, out, calls


def test_fresh_launches_and_fixed_reference(tmp_path, monkeypatch):
    code, out, calls = launch(
        tmp_path,
        monkeypatch,
        [[10000, 10000]] * 3,
        colors=[(255, 0, 0), (0, 255, 0), (255, 0, 0)],
        options=["--max-diff", "0"],
    )
    data = json.loads((out / "report.json").read_text())
    assert code == 1 and calls == ["run-01", "run-02", "run-03"]
    assert data["reference"] == "run-01/frame.png"
    assert data["worst_mean_rgb_diff"] == pytest.approx(1 / 3)
    assert [r["passed"] for r in data["runs"]] == [True, False, True]
    assert (out / "run-03" / "diff.png").exists()
    assert data["runs"][2]["mean_rgb_diff"] == 0


def test_external_reference_checked_on_first_run(tmp_path, monkeypatch):
    baseline = tmp_path / "external.png"
    Image.new("RGB", (2, 1), "green").save(baseline)
    code, out, _ = launch(
        tmp_path, monkeypatch, [[10000, 10000]] * 2, options=["--baseline", str(baseline)]
    )
    report = json.loads((out / "report.json").read_text())
    assert code == 1 and report["reference"] == "external"
    assert all(not run["passed"] for run in report["runs"])


@pytest.mark.parametrize(("threshold", "expected"), [("60", 1), ("70", 0)])
def test_spread_and_worst_p95(tmp_path, monkeypatch, threshold, expected):
    code, out, _ = launch(
        tmp_path,
        monkeypatch,
        [[10000, 10000], [20000, 20000]],
        options=["--max-spread-pct", threshold],
    )
    data = json.loads((out / "report.json").read_text())
    assert code == expected
    assert data["median_fps"] == 75
    assert data["worst_p95_ms"] == 20
    assert data["spread_pct"] == pytest.approx(100 * 50 / 75)


def test_single_run_p95_keeps_old_layout(tmp_path, monkeypatch):
    code, out, calls = launch(
        tmp_path, monkeypatch, [[10000, 20000]], options=["--max-p95-ms", "19"]
    )
    data = json.loads((out / "report.json").read_text())
    assert code == 1 and calls == ["out"] and data["p95_ms"] == 20
    assert (out / "frame.png").is_file() and "runs" not in data


def test_inconsistent_adapter_is_not_a_comparison(tmp_path, monkeypatch):
    code, out, _ = launch(tmp_path, monkeypatch, [[20000, 10000]] * 2, adapters=["cpu", "gpu"])
    assert code == 2 and not (out / "report.json").exists()
    assert (out / "run-02" / "report.json").is_file()


@pytest.mark.parametrize("invalid", [False, True, 0, -1, "1", None, float("nan"), float("inf")])
def test_bad_samples_never_pass(tmp_path, monkeypatch, invalid):
    code, out, _ = launch(tmp_path, monkeypatch, [[10000, invalid]])
    assert code == 2 and not (out / "report.json").exists()


@pytest.mark.parametrize(
    "options",
    [["--repeat", "0"], ["--repeat", "11"], ["--max-p95-ms", "nan"], ["--max-spread-pct", "1"]],
)
def test_invalid_limits(tmp_path, monkeypatch, options):
    with pytest.raises(SystemExit) as exc:
        launch(tmp_path, monkeypatch, [[1, 2]], options=options)
    assert exc.value.code == 2
    assert not (tmp_path / "out").exists()
