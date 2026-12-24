"""What a large real game (110 visitors, 15 rides) taught about the tools."""

from __future__ import annotations

import json
import sys
from pathlib import Path

import pytest
from dcc_mcp_core.bridge import BridgeRpcError

from dcc_mcp_godot import capability_dispatch

ROOT = Path(__file__).parents[1]
SKILLS = ROOT / "src" / "dcc_mcp_godot" / "skills"


def _refuse(code: int, message: str = "No"):
    def call(*_args, **_kwargs):
        raise BridgeRpcError(code, message, None)

    return call


@pytest.mark.parametrize("code", [-32000, -32001, -32002])
def test_a_refusal_of_godot_is_one_sentence_without_traceback(monkeypatch, code):
    monkeypatch.setattr(capability_dispatch, "call_host", _refuse(code, "Path is missing"))
    result = capability_dispatch.dispatch("play_scene", {"mode": "custom"})
    assert result["success"] is False
    assert result["message"] == "Path is missing"
    assert result["error"] == capability_dispatch.HOST_ANSWERS[code][0]
    assert "traceback" not in str(result).lower()


def test_wait_for_node_also_waits_for_the_game(monkeypatch):
    calls: list[dict] = []

    def call(_method, params):
        calls.append(params)
        if len(calls) < 3:
            raise BridgeRpcError(-32001, "No running Godot game debugger session", None)
        return {"found": True}

    monkeypatch.setattr(capability_dispatch, "call_host", call)
    result = capability_dispatch.dispatch(
        "wait_for_node", {"node_path": "/root/Game", "timeout_ms": 5000}
    )
    assert result["success"] is True
    assert len(calls) == 3
    # The time already spent is taken from what the game may still use.
    assert calls[-1]["timeout_ms"] < 5000


def test_wait_for_node_gives_up_on_time(monkeypatch):
    monkeypatch.setattr(capability_dispatch, "call_host", _refuse(-32001))
    result = capability_dispatch.dispatch(
        "wait_for_node", {"node_path": "/root/Game", "timeout_ms": 0}
    )
    assert result["error"] == "no_running_game"


def _published(skill: str, tool: str) -> dict:
    text = (SKILLS / skill / "tools.yaml").read_text(encoding="utf-8")
    block = text.split(f"  - name: {tool}\n", 1)[1].split("\n  - name: ", 1)[0]
    line = next(x for x in block.splitlines() if x.startswith("    input_schema: "))
    return json.loads(line.split("input_schema: ", 1)[1])["properties"]


def test_a_tool_only_announces_what_it_reads():
    assert set(_published("godot-scene-management", "delete_scene")) == {"path"}
    assert _published("godot-scene-management", "stop_scene") == {}
    assert set(_published("godot-scene-management", "play_scene")) == {"path", "scene_path", "mode"}


def test_a_tool_announces_everything_it_reads():
    assert "preset" in _published("godot-node", "set_anchor_preset")
    assert "speed" in _published("godot-runtime", "move_to")
    assert "script_path" in _published("godot-runtime", "find_nodes_by_script")


def test_no_readable_key_stays_unannounced():
    """A new `params.get("x")` on the host must reach the skill, or be listed here on purpose."""
    sys.path.insert(0, str(ROOT / "tools"))
    import generate_capability_skills as generator
    from host_parameters import parameters_read

    on_purpose = {"__method__", "director", "reference", "budget_ms", "cursor", "max_nodes", "path"}
    forgotten = {}
    for category, tools in generator.CATEGORIES.items():
        for name, _ in tools:
            if name in generator.TOOL_PROPERTIES or category not in generator.CATEGORY_PROPERTIES:
                continue
            read = parameters_read(name)
            schema = generator._tool_yaml(category, name, "")
            if read is None or '"additionalProperties":false' in schema:
                continue
            line = next(x for x in schema.splitlines() if x.startswith("    input_schema: "))
            known = set(json.loads(line.split("input_schema: ", 1)[1])["properties"])
            if read - known - on_purpose:
                forgotten[name] = sorted(read - known - on_purpose)
    assert forgotten == {}
