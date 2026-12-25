"""A release of this fork comes from a tag, stays on this repository and tells the truth."""

import re
from pathlib import Path

import pytest
import yaml

from dcc_mcp_godot.__version__ import __version__
from tools import set_version

ROOT = Path(__file__).resolve().parents[1]
WORKFLOWS = ROOT / ".github" / "workflows"


def test_a_release_only_comes_from_a_tag():
    text = (WORKFLOWS / "release.yml").read_text(encoding="utf-8")
    # YAML reads the key `on` as true.
    triggers = yaml.safe_load(text)[True]
    assert triggers == {"push": {"tags": ["v*"]}, "workflow_dispatch": None}
    # Started by hand on a branch, it stops here: a branch name is not a version.
    assert 'tools/set_version.py --check "${GITHUB_REF_NAME#v}"' in text
    with pytest.raises(SystemExit):
        set_version.main(["--check", "main"])


def test_no_workflow_needs_the_accounts_of_the_original_project():
    for path in WORKFLOWS.glob("*.yml"):
        text = path.read_text(encoding="utf-8")
        assert "secrets." not in text, path.name
        assert "pypi-publish" not in text, path.name
        assert not re.search(r"uses: dcc-mcp/|repository: dcc-mcp/", text), path.name


def test_every_place_carries_the_same_version_and_the_changelog_tells_it():
    assert set_version.disagreements(ROOT, __version__) == []
    assert len(set_version.notes(ROOT, __version__)) > 100


def test_the_version_is_changed_everywhere_or_refused(tmp_path):
    for name in (*set_version.PLACES, *set_version.DOCUMENTS):
        copy = tmp_path / name
        copy.parent.mkdir(parents=True, exist_ok=True)
        copy.write_text((ROOT / name).read_text(encoding="utf-8"), encoding="utf-8")
    assert len(set_version.set_version(tmp_path, "9.8.7")) == 6
    assert set_version.disagreements(tmp_path, "9.8.7") == []
    assert set_version.disagreements(tmp_path, "9.8.8") != []
    (tmp_path / "README.md").write_text("No address here", encoding="utf-8")
    with pytest.raises(ValueError, match="README.md"):
        set_version.set_version(tmp_path, "9.9.9")
