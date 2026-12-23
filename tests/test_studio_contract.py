"""Director Studio must know every tool that can reach the editor."""

from __future__ import annotations

import asyncio
import json
import re
from pathlib import Path

import pytest
import yaml
from dcc_mcp_core.bridge import BridgeRpcError

from dcc_mcp_godot import bridge, capability_dispatch

PACKAGE = Path(__file__).resolve().parents[1] / "src" / "dcc_mcp_godot"
ADDON = PACKAGE / "godot_addon" / "addons" / "dcc_mcp_godot"
SAFETY = (ADDON / "studio_safety.gd").read_text(encoding="utf-8")
TEXT = (ADDON / "studio_text.gd").read_text(encoding="utf-8")

# These run in the adapter. Godot only sees the project query they start with.
ADAPTER_ONLY = {
    "start_export_job",
    "get_export_job",
    "cancel_export_job",
    "run_project_tests",
    "validate_csharp_script",
    # Split into reserve, commit, finalize and rollback requests.
    "execute_typed_action",
}
# Published as destructive, but a checkpoint brings the previous files back.
RESTORABLE = {
    "apply_animation_preset",
    "transition_animation_state",
    "csg_bake",
    "edit_csharp_script",
    "write_project_file",
    "reimport_project_file",
    "gridmap_fill",
    "edit_resource",
    "edit_script",
    "edit_shader",
    "visual_shader_create",
}
# Published as destructive, but it only calls a function of the running game.
GAME_ONLY = {"execute_game_script"}


def _names(constant: str) -> set[str]:
    body = SAFETY.split(f"const {constant} := ", 1)[1]
    body = body[: body.index("\n]" if body.startswith("[") else "\n}")]
    pattern = r'"([a-z0-9_.]+)"' if body.startswith("[") else r'"([a-z0-9_.]+)":'
    return set(re.findall(pattern, body))


READS, GAMES, WRITES, RISKS = (_names(name) for name in ("READS", "GAMES", "WRITES", "RISKS"))


def _published() -> dict[str, dict]:
    tools = {}
    for path in sorted((PACKAGE / "skills").glob("*/tools.yaml")):
        for tool in yaml.safe_load(path.read_text(encoding="utf-8"))["tools"]:
            # Skills with their own scripts send dotted methods, checked below.
            if tool["source_file"] == "scripts/dispatch.py" and "phantom" not in str(path):
                tools[tool["name"]] = tool
    return {name: tool for name, tool in tools.items() if name not in ADAPTER_ONLY}


def test_every_published_tool_has_one_level():
    known = READS | GAMES | WRITES | RISKS
    assert not set(_published()) - known
    levels = (READS, GAMES, WRITES, RISKS)
    assert sum(len(level) for level in levels) - len(known) == len(READS & GAMES)
    assert not READS & (GAMES | WRITES | RISKS) and not WRITES & (GAMES | RISKS)


def test_every_command_of_the_addon_has_a_level():
    commands = (ADDON / "commands.gd").read_text(encoding="utf-8")
    dotted = set(re.findall(r'^\t\t"([a-z_]+\.[a-z_]+)":$', commands, re.MULTILINE))
    assert len(dotted) >= 11
    assert not dotted - (READS | GAMES | WRITES | RISKS)


def test_levels_agree_with_the_published_annotations():
    tools = _published()
    read_only = {name for name, tool in tools.items() if tool["read_only"]}
    assert not read_only - READS
    destructive = {name for name, tool in tools.items() if tool["destructive"]}
    assert destructive - RISKS == (RESTORABLE | GAME_ONLY)
    assert RESTORABLE <= WRITES and GAME_ONLY <= GAMES


def test_every_action_the_user_may_have_to_judge_has_words():
    actions = TEXT.split("const ACTIONS := {", 1)[1].split("\n}", 1)[0]
    worded = set(re.findall(r'^\t"([a-z0-9_.]+)": \["[^"]+", "[^"]+"\],$', actions, re.MULTILINE))
    hidden = {"reserve_typed_action", "finalize_typed_action", "rollback_typed_action"}
    assert not (GAMES | WRITES | RISKS) - hidden - worded
    for reason in set(re.findall(r'": "([a-z]+)",', SAFETY)) | {"write", "unknown"}:
        assert f'"reason_{reason}": [' in TEXT


@pytest.mark.parametrize("code", [-32010, -32011, -32012, -32013])
def test_the_user_decision_reaches_the_ai(monkeypatch, code):
    studio = (ADDON / "studio.gd").read_text(encoding="utf-8")
    assert f":= {code}\n" in studio

    def refuse(*_args, **_kwargs):
        raise BridgeRpcError(code, "decision of the user", None)

    monkeypatch.setattr(capability_dispatch, "call_host", refuse)
    result = capability_dispatch.dispatch("delete_node", {"node_path": "Enemy"})
    assert result["success"] is False
    assert result["message"] == "decision of the user"
    assert result["error"] == capability_dispatch.STUDIO_ANSWERS[code][0]


@pytest.mark.parametrize("wants_limits", [True, False])
def test_the_editor_learns_how_long_a_call_waits(wants_limits):
    class Peer:
        def __init__(self) -> None:
            self.sent: list[dict] = []

        async def send(self, text: str) -> None:
            self.sent.append(json.loads(text))

    host = bridge.GodotDccBridge(timeout=25)
    peer = Peer()
    hello = {"type": "hello", "client": "godot", "version": "4.8", "wants_limits": wants_limits}
    asyncio.run(host._handle_hello(hello, peer))
    limits = [message for message in peer.sent if message["type"] == "bridge_limits"]
    expected = [{"type": "bridge_limits", "request_timeout_s": 25.0}] if wants_limits else []
    assert limits == expected
