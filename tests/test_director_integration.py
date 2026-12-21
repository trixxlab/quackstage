"""Exercise Director using an explicitly provided Godot binary and a private user://."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
ADDONS = ROOT / "src" / "dcc_mcp_godot" / "godot_addon" / "addons"


@pytest.mark.parametrize("script", ["director_smoke", "director_session_smoke"])
def test_director_headless(tmp_path: Path, script: str):
    binary = os.environ.get("GODOT")
    if not binary:
        pytest.skip("Set GODOT to a Godot 4 executable to run the Director integration tests")
    profile = tmp_path / "profile"
    profile.mkdir()
    project = tmp_path / "disposable"
    shutil.copytree(ADDONS, project / "addons")
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="DirectorSmoke"\n', encoding="utf-8"
    )
    env = os.environ.copy()
    for key in (
        "HOME",
        "USERPROFILE",
        "APPDATA",
        "LOCALAPPDATA",
        "XDG_DATA_HOME",
        "XDG_CONFIG_HOME",
        "XDG_CACHE_HOME",
        "TMP",
        "TEMP",
        "TMPDIR",
    ):
        env[key] = str(profile)
    result = subprocess.run(
        [
            binary,
            "--headless",
            "--path",
            str(project),
            "--log-file",
            str(profile / "godot.log"),
            "--script",
            str(ROOT / "tests" / f"{script}.gd"),
        ],
        env=env,
        cwd=project,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=45,
    )
    output = result.stdout + result.stderr
    # Godot may report script errors while still returning a zero exit status.
    assert result.returncode == 0 and "ERROR:" not in output and "failures=0" in output, output
    exports = list(profile.rglob("director-*.json"))
    if script == "director_smoke":
        assert exports == []
        return
    assert len(exports) == 2
    sessions = {
        row["status"]["count"]: row
        for row in [json.loads(path.read_text(encoding="utf-8")) for path in exports]
    }
    live = sessions[120]
    assert all(row[2] > 0 for row in live["rows"])
    assert live["markers"][1]["label"] == "second half"
    data = sessions[6]
    assert data["schema"] == "director.session.v1"
    assert data["status"]["count"] == len(data["rows"]) == 6
    frame_ms = data["columns"].index("frame_ms")
    assert [sample[frame_ms] for sample in data["rows"]] == [10, 10, 60, 20, 10, 10]
    assert data["summary"]["stutters"] == 1
    assert data["worst_stutters"][0]["frame"] == 4
    assert data["markers"][data["worst_stutters"][0]["marker"]]["label"] == "landing"


def test_director_dispatch_preserves_nested_payload(monkeypatch):
    from dcc_mcp_godot import capability_dispatch as mod

    received = []

    def host(method, params):
        received.append((method, params))
        return {"status": "director", "director": {"state": "recording"}}

    monkeypatch.setattr(mod, "call_host", host)
    command = {"director": {"op": "begin", "samples": 90, "warmup": 20}}
    mod.dispatch("run_stress_test", command)
    assert received == [("capability.run_stress_test", command)]
