"""Exercise the file boundary without a Godot process or project."""

import importlib.util
import json
from pathlib import Path

import pytest

SPEC = importlib.util.spec_from_file_location(
    "lab", Path(__file__).parents[1] / "tools/director_lab/compare.py"
)
lab = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lab)


def sample(values=(10, 20, 20, 10)):
    return {
        "schema": "director.session.v1",
        "offset": 0,
        "next": -1,
        "_sha": "test",
        "display": "headless",
        "engine": "4",
        "renderer": "dummy",
        "columns": ["frame", "frame_ms"],
        "markers": [{"label": "<game>", "offset": 0}, {"label": "second", "offset": 2}],
        "status": {"count": len(values), "state": "complete"},
        "rows": list(map(list, enumerate(values))),
    }


def test_stats_and_markup():
    report = lab.compare([sample()])
    assert report["ok"]
    first = report["segments"][0]
    assert first["p95_ms"] == 20
    assert first["fps"] == pytest.approx(66.667, abs=0.001)
    assert first["longest_run"] == 1
    assert first["peak"]["frame"] == 1
    assert "&lt;game&gt;" in lab.page(report)
    assert "<game>" not in lab.page(report)


def test_reassembly():
    a, b = sample(), sample()
    a.update(next=2, rows=a["rows"][:2])
    b.update(offset=2, rows=b["rows"][2:])
    assert lab.join([a, b])["times"] == [10, 20, 20, 10]
    for pages in ([b, a], [b], [a], [a, a], [a, b, b]):
        with pytest.raises(ValueError):
            lab.join(pages)


@pytest.mark.parametrize("value", [-1, 0, float("inf"), None, False, "1", float("nan")])
def test_bad_row(value):
    with pytest.raises(ValueError):
        lab.join([sample((10, 20, 20, value))])


@pytest.mark.parametrize("key", ["renderer", "device", "engine", "display", "scenario", "source"])
def test_match(key):
    old = sample()
    old[key] = "different"
    with pytest.raises(ValueError):
        lab.compare([sample()], [old])


def test_local_regression():
    data = lab.compare([sample((10, 25, 11, 10))], [sample()], regression=20)
    assert not data["ok"]
    assert data["violations"] == [{"index": 0, "reason": "regression"}]


def test_cli(tmp_path):
    p = tmp_path / "trace.json"
    p.write_text(json.dumps(sample()))
    assert lab.main([str(p), "--json", str(p)]) == 2
    assert lab.main([str(p), "--ceiling", "12"]) == 1
    assert lab.main([str(p), "--ceiling", "21"]) == 0
    assert lab.main([str(p), "--budget", "nan"]) == 2


def test_png(tmp_path):
    image = pytest.importorskip("PIL.Image")
    a, b = tmp_path / "a.png", tmp_path / "b.png"
    img = image.new("RGBA", (4, 3))
    img.save(a)
    img.putpixel((1, 1), (255, 255, 255, 255))
    img.save(b)
    result = lab.visual(a, b)
    assert result["changed_pixels"] == 1
    assert result["bounds"] == (1, 1, 2, 2)
    assert result["mae"] > 0
    img.resize((2, 2)).save(b)
    with pytest.raises(ValueError):
        lab.visual(a, b)
