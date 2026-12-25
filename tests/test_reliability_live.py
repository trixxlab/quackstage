"""Prove in a real Godot process that tool results match what actually happened.

Each suite prints one ``CHECK|ok|name|detail`` line per claim. The editor suites
run the real EditorPlugin, with requests injected where a bridge message would
arrive, so no adapter, port or user profile is involved.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
ADDONS = ROOT / "src" / "dcc_mcp_godot" / "godot_addon" / "addons"
FIXTURES = ROOT / "tests" / "reliability"

BASE = """[gd_scene format=3 uid="uid://b1base"]

[node name="Base" type="Node2D"]

[node name="Clock" type="Timer" parent="."]
"""
INHERITED = """[gd_scene load_steps=2 format=3]

[ext_resource type="PackedScene" path="res://base.tscn" id="1"]

[node name="Boss" instance=ExtResource("1")]

[node name="Own" type="Timer" parent="."]
"""
CONTAINER = """[gd_scene load_steps=2 format=3]

[ext_resource type="PackedScene" path="res://base.tscn" id="1"]

[node name="World" type="Node2D"]

[node name="First" parent="." instance=ExtResource("1")]

[node name="Second" parent="." instance=ExtResource("1")]

[node name="Clock" parent="Second" index="0"]
wait_time = 3.0

[editable path="Second"]
"""
MAIN_SCENE = """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://main.gd" id="1"]

[node name="Main" type="Node2D"]
script = ExtResource("1")
"""
# The play suite asserts these line numbers.
MAIN_SCRIPT = """extends Node2D


# Called through execute_game_script.
func complain():
	print("game print")
	push_error("soft failure")


func crash_soon():
	get_tree().create_timer(0.3).timeout.connect(crash)


func crash():
	var lives := 3
	read_lives([], lives)


func read_lives(table, index):
	return table[index]


func space_held():
	return Input.is_key_pressed(KEY_SPACE)
"""
HERO = "class_name Hero\nextends Node2D\n\nfunc hit() -> Hero:\n\treturn self\n"
TOOL = "@tool\nextends RefCounted\n\nfunc run(_value = null):\n\treturn OS.get_name()\n"
PNG = bytes.fromhex(
    "89504e470d0a1a0a0000000d4948445200000001000000010806000000"
    "1f15c4890000000d49444154789c6360606060000000050001a5f64540"
    "0000000049454e44ae426082"
)


def _godot() -> str:
    binary = os.environ.get("GODOT")
    if not binary:
        pytest.skip("Set GODOT to a Godot 4 executable to run the reliability tests")
    return binary


def _project(tmp_path: Path) -> Path:
    project = tmp_path / "project"
    shutil.copytree(ADDONS, project / "addons")
    fixture = project / "addons" / "reliability"
    fixture.mkdir()
    for source in [FIXTURES / "plugin.cfg", FIXTURES / "plugin.gd", *FIXTURES.glob("*_checks.gd")]:
        shutil.copy2(source, fixture / source.name)
    files = {
        "base.tscn": BASE,
        "inherited.tscn": INHERITED,
        "container.tscn": CONTAINER,
        "main.tscn": MAIN_SCENE,
        "main.gd": MAIN_SCRIPT,
        "hero.gd": HERO,
        "tool.gd": TOOL,
        "edit.tscn": '[gd_scene format=3]\n\n[node name="Root" type="Node"]\n',
        "project.godot": (
            'config_version=5\n[application]\nconfig/name="Reliability"\n'
            'run/main_scene="res://main.tscn"\n'
            '[autoload]\nDccMcpRuntimePeer="*res://addons/dcc_mcp_godot/runtime_peer.gd"\n'
            '[editor]\nrun/main_run_args="--headless"\n'
            '[editor_plugins]\nenabled=PackedStringArray("res://addons/reliability/plugin.cfg")\n'
        ),
    }
    for name, text in files.items():
        (project / name).write_bytes(text.encode("utf-8"))
    (project / "dot.png").write_bytes(PNG)
    return project


def _run(tmp_path: Path, project: Path, *arguments: str, suite: str = "") -> str:
    profile = tmp_path / "profile"
    profile.mkdir()
    env = os.environ.copy()
    for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME"):
        env[key] = str(profile)
    for key in ("XDG_CONFIG_HOME", "XDG_CACHE_HOME", "TMP", "TEMP", "TMPDIR"):
        env[key] = str(profile)
    env["DCC_RELIABILITY_SUITE"] = suite
    result = subprocess.run(
        [_godot(), "--headless", "--path", str(project), *arguments],
        env=env,
        cwd=project,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=180,
        check=False,
    )
    return result.stdout + result.stderr


def _assert_checks(output: str, minimum: int) -> None:
    rows = [line.split("|", 3) for line in output.splitlines() if line.startswith("CHECK|")]
    failed = [f"{row[2]}: {row[3]}" for row in rows if row[1] != "ok"]
    assert not failed, "\n".join(failed)
    # Godot can exit with zero after a script error, so require the final line.
    # On Linux, the hidden games write their own checks in the same output.
    done = re.findall(r"(?m)^DONE\|(\d+)\|0\r?$", output)
    assert done, output[-4000:]
    if "SKIP|no Blender" in output:
        minimum -= 6
    assert minimum <= int(done[-1]) <= len(rows), output[-4000:]


def test_game_tools_match_the_running_game(tmp_path: Path) -> None:
    _godot()
    project = _project(tmp_path)
    script = str(FIXTURES / "runtime_checks.gd")
    _assert_checks(_run(tmp_path, project, "--script", script), 53)


@pytest.mark.parametrize(
    ("suite", "minimum"),
    [
        ("editor", 54),
        ("play", 17),
        ("studio", 52),
        ("lab", 48),
        ("check", 35),
        ("world", 14),
        ("screens", 13),
        ("tune", 10),
        ("bricks", 110),
        ("receipt", 32),
    ],
)
def test_editor_tools_match_the_project(tmp_path: Path, suite: str, minimum: int) -> None:
    _godot()
    project = _project(tmp_path)
    _assert_checks(_run(tmp_path, project, "--editor", suite=suite), minimum)
