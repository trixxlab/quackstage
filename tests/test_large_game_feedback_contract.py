"""What a large real game (110 visitors, 15 rides) taught about the tools."""

from __future__ import annotations

import pytest
from dcc_mcp_core.bridge import BridgeRpcError

from dcc_mcp_godot import capability_dispatch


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
