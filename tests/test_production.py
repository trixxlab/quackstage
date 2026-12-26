import io
import json
import subprocess
from unittest.mock import Mock

import pytest
from PIL import Image

from dcc_mcp_godot import asset, benchmark, dap, incremental


def test_local_comfy_and_review(tmp_path, monkeypatch, capsys):
    (tmp_path / "project.godot").touch()
    workflow = tmp_path / "test.json"
    workflow.write_text("{}")
    buf = io.BytesIO()
    Image.new("RGB", (2, 2)).save(buf, "PNG")
    item = dict(filename="img.png", subfolder="", type="output")
    client = Mock()
    client.open.side_effect = [
        io.BytesIO(b'{"prompt_id":"xyz"}'),
        io.BytesIO(json.dumps({"xyz": {"outputs": {"8": {"images": [item]}}}}).encode()),
        io.BytesIO(buf.getvalue()),
    ]
    monkeypatch.setattr(asset.urllib.request, "build_opener", lambda *a: client)
    args = ["--project", str(tmp_path)]
    assert (
        asset.main([*args, "comfy", "--input", str(workflow), "--node", "8", "--license", "CC0"])
        == 0
    )
    cid = json.loads(capsys.readouterr().out)["id"]
    cmd = [*args, "adopt", cid, "--dest"]
    assert asset.main([*cmd, "../escape.png"]) == 2
    assert asset.main([*cmd, "a.png"]) == 0
    assert asset.main([*cmd, "a.png"]) == 2
    assert (tmp_path / "a.png").read_bytes() == buf.getvalue()
    Image.new("RGB", (3, 3)).save(next(tmp_path.rglob("candidate.png")))
    assert asset.main([*cmd, "b.png"]) == 2
    assert not (tmp_path / "b.png").exists()


def test_measure(tmp_path):
    im = Image.new("RGB", (2, 2))
    im.putpixel((0, 0), (255, 255, 255))
    im.save(tmp_path / "frame.png")
    (tmp_path / "samples.json").write_text('{"frame_us":[10000,30000]}')
    report = benchmark.summarize(tmp_path, 2, tmp_path / "frame.png", 50, 0)
    assert report["passed"] and report["p95_ms"] == 30
    assert not benchmark.summarize(tmp_path, 2, None, 51, 0)["passed"]
    Image.new("RGB", (2, 2)).save(tmp_path / "ref.png")
    assert not benchmark.summarize(tmp_path, 2, tmp_path / "ref.png", 0, 0.1)["passed"]
    with pytest.raises(ValueError):
        benchmark.summarize(tmp_path, 3, None, 0, 0)


def test_incremental(tmp_path):
    def git(*args):
        subprocess.run(["git", *args], cwd=tmp_path, check=True)

    git("init")
    for path in ("a.gd", "test.gd"):
        (tmp_path / path).touch()
    git("add", ".")
    git("-c", "user.name=test", "-c", "user.email=test@example.com", "commit", "-m", "init")
    (tmp_path / "a.gd").write_text("changed")
    mapping = {"a.gd": ["res://test.gd"]}
    assert incremental.select(tmp_path, "HEAD", mapping)[1] == mapping["a.gd"]
    (tmp_path / "new.gd").touch()
    assert incremental.select(tmp_path, "HEAD", mapping)[1] == []


def test_trace(tmp_path):
    session = dap.Session(Mock())
    path = tmp_path / "a.gd"
    frame = {"line": 2, "source": {"path": str(path)}}
    session.stack = Mock(side_effect=[[frame], [frame, frame], [frame]])
    session.snapshot = Mock(side_effect=[{}, {"n": 1}, {"n": 2}])
    session.request = Mock(
        side_effect=[
            {},
            {},
            {"breakpoints": [{"verified": True, "line": 2}]},
            {},
            {},
            {},
            {"breakpoints": []},
            {},
        ]
    )
    reasons = iter(["breakpoint", "step", "step"])

    def stop(timeout):
        session.stopped = {"reason": next(reasons)}
        return 1

    session.wait = stop
    result = session.inspect(path, 2, 1, ["stepIn", "stepOut"])
    assert [c.args[0] for c in session.request.call_args_list][4:6] == ["stepIn", "next"]
    assert result["steps"] == [{"n": 1}, {"n": 2}]
    assert result["after_step"] == {"n": 2}
