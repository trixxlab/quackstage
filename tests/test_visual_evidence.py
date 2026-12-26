"""Both old editors and rejected visual evidence must fail a strict request."""

import os
import shutil
import subprocess
from pathlib import Path

import pytest

from dcc_mcp_godot import capability_dispatch as dispatch


@pytest.mark.parametrize(
    "evidence", [{}, {"visual_gate": {"passed": False}}, {"visual_gate": {"passed": "true"}}]
)
def test_strict_receipt(monkeypatch, evidence):
    monkeypatch.setattr(dispatch, "call_host", lambda *_: evidence)
    assert dispatch.dispatch("work_receipt", {})["success"]
    result = dispatch.dispatch("work_receipt", {"require_visual": True})
    assert result["error"] == "visual_gate_blocked"
    assert result["context"]["receipt"] == evidence


def test_strict_pass(monkeypatch):
    monkeypatch.setattr(dispatch, "call_host", lambda *_: {"visual_gate": {"passed": True}})
    assert dispatch.dispatch("work_receipt", {"require_visual": True})["success"]


def test_evidence_png_roundtrip(tmp_path):
    godot = os.getenv("DCC_MCP_GODOT_BINARY") or shutil.which("godot")
    if not godot:
        pytest.skip("Godot unavailable")
    tests = Path(__file__).parent
    addon = Path("addons/dcc_mcp_godot/visual_evidence.gd")
    (tmp_path / addon.parent).mkdir(parents=True)
    shutil.copy(tests.parent / "src/dcc_mcp_godot/godot_addon" / addon, tmp_path / addon)
    shutil.copy(tests / "visual_evidence_smoke.gd", tmp_path)
    (tmp_path / "project.godot").write_text("config_version=5\n")
    result = subprocess.run(
        [godot, "--headless", "--path", str(tmp_path), "--script", "visual_evidence_smoke.gd"],
        capture_output=True,
        text=True,
        timeout=20,
        check=True,
    )
    assert "VISUAL_EVIDENCE_OK" in result.stdout, result.stderr
