"""The lists published to an AI must be those that the addon really knows."""

from __future__ import annotations

import re
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "src" / "dcc_mcp_godot"
ADDON = PACKAGE / "godot_addon" / "addons" / "dcc_mcp_godot"
TOOLS = {
    tool["name"]: tool
    for tool in yaml.safe_load(
        (PACKAGE / "skills" / "godot-bricks" / "tools.yaml").read_text(encoding="utf-8")
    )["tools"]
}


def _table(script: str, name: str) -> str:
    text = (ADDON / script).read_text(encoding="utf-8")
    return text.split(f"const {name} := {{", 1)[1].split("\n}", 1)[0]


def _strings(script: str, name: str, *, keys: bool) -> set[str]:
    """The keys at the first level of a dictionary of a script, or the texts in its lists."""
    depth = 0
    found = set()
    for text, colon, bracket in re.findall(
        r'"((?:[^"\\]|\\.)*)"(\s*:)?|([\[\]{}])', _table(script, name)
    ):
        if bracket:
            depth += 1 if bracket in "[{" else -1
        elif bool(colon) == keys and depth == (0 if keys else 1):
            found.add(text)
    return found


def _keys(script: str, name: str) -> set[str]:
    return _strings(script, name, keys=True)


def _enum(tool: str, name: str) -> set[str]:
    return set(TOOLS[tool]["input_schema"]["properties"][name]["enum"])


def test_music_choices_exist() -> None:
    assert _enum("compose_music", "style") - {"surprise"} == _keys("music_styles.gd", "STYLES")
    assert _enum("compose_music", "scale") == _keys("music_styles.gd", "SCALES")
    assert _enum("compose_music", "lead") == _keys("music_styles.gd", "PROGRAMS")


def test_every_brick_is_published_with_its_files() -> None:
    bricks = _keys("brick_list.gd", "BRICKS")
    folders = {path.name for path in (ADDON / "bricks").iterdir() if path.is_dir()}
    assert _enum("add_brick", "brick") == _enum("remove_brick", "brick") == bricks == folders
    # Without this file, Godot would import the sources and export them with the game.
    assert (ADDON / "bricks" / ".gdignore").is_file()


def test_bricks_do_not_need_the_addon() -> None:
    for path in (ADDON / "bricks").rglob("*.*"):
        if not path.is_file() or path.name == ".gdignore":
            continue
        text = path.read_text(encoding="utf-8")
        assert "res://addons" not in text, path
        # A name of class could already be taken in the project.
        assert "class_name" not in text, path


def test_every_style_and_sound_has_a_title_in_the_panel() -> None:
    assert _keys("brick_list.gd", "STYLES") == _keys("music_styles.gd", "STYLES")
    assert _keys("brick_list.gd", "SOUNDS") == _strings("sound_library.gd", "SOUNDS", keys=False)
