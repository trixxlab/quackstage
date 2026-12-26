"""Run a targeted test and a fallback suite with the pinned GUT or gdUnit4 fixture."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from gdunit4_fixture_smoke import GDUNIT_URL, _install_gdunit
from gdunit4_fixture_smoke import TEST_SCRIPT as GDUNIT_TEST
from gut_fixture_smoke import GUT_URL, _install_gut
from gut_fixture_smoke import TEST_SCRIPT as GUT_TEST


def run(project, *command):
    return subprocess.run(
        command, cwd=project, check=True, capture_output=True, timeout=180, text=True
    )


def probe(framework, godot, workspace):
    project = workspace / "project"
    tests = project / "test"
    tests.mkdir(parents=True)
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="Impact"\n'
    )
    (project / ".gitignore").write_text("addons/\n.godot/\n*.gd.uid\n*.tar.gz\n")
    if framework == "gut":
        _install_gut(project, GUT_URL)
        suite = GUT_TEST
    else:
        _install_gdunit(project, GDUNIT_URL)
        suite = GDUNIT_TEST
    passing, failing = suite.split("func test_deliberate_failure")
    (tests / "test_green.gd").write_text(passing.rstrip() + "\n")
    (tests / "test_red.gd").write_text(
        suite.splitlines()[0] + "\n\nfunc test_deliberate_failure" + failing
    )
    changed = project / "counter.gd"
    changed.write_text("extends Node\n")
    run(project, godot, "--headless", "--path", str(project), "--import")
    run(project, "git", "init", "-q")
    run(project, "git", "add", ".")
    run(
        project,
        "git",
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=fixture@example.invalid",
        "-c",
        "commit.gpgsign=false",
        "commit",
        "-qm",
        "test fixture",
    )
    changed.write_text("extends Node\nvar counter = 0\n")
    mapping = workspace / "tests.json"
    target = ["res://test/test_green.gd"]
    mapping.write_text(json.dumps({changed.name: target}))
    for fallback in (False, True):
        if fallback:
            (project / "unmapped.gd").write_text("extends Node\n")
        result = subprocess.run(
            [
                sys.executable,
                "-m",
                "dcc_mcp_godot.cli",
                "incremental",
                "--project",
                str(project),
                "--map",
                str(mapping),
                "--framework",
                framework,
                "--godot",
                godot,
            ],
            env=dict(os.environ, PYTHONPATH=str(Path(__file__).resolve().parents[1] / "src")),
            capture_output=True,
            text=True,
            timeout=180,
        )
        if result.returncode not in (0, 1) or not result.stdout.strip():
            raise RuntimeError(f"{framework}: {result.stdout[-1000:]} {result.stderr[-500:]}")
        data = json.loads(result.stdout)
        observed = data.get("run", {})
        failures = [item["name"] for item in observed.get("failures", [])]
        expected = ["test_deliberate_failure"] if fallback else []
        if (
            result.returncode != int(fallback)
            or data.get("selection") != ("full" if fallback else target)
            or observed.get("total") != (2 if fallback else 1)
            or observed.get("passed") != 1
            or failures != expected
        ):
            raise RuntimeError(f"{framework}: {result.stdout[-3000:]} {result.stderr[-500:]}")
        print(framework, data["selection"], observed["message"], flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--framework", choices=["gut", "gdunit4"], required=True)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        probe(args.framework, str(args.godot.resolve(strict=True)), Path(tmp))
