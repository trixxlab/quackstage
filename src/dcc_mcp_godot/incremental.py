"""Conservative changed-file selection for the existing GUT and gdUnit4 runner."""

import argparse
import json
import subprocess
from pathlib import Path

from .director import _git
from .project_tests import MAX_TEST_PATHS, run_project_tests, validate_request
from .tasks import queue_path


def select(root, base, mapping):
    if not isinstance(mapping, dict):
        raise ValueError("Expected a mapping of Git paths to test lists")
    if Path(_git(root, "rev-parse", "--show-toplevel").decode().strip()).resolve() != root:
        raise ValueError("Project must be a Git root")
    sha = (
        _git(root, "rev-parse", "--verify", "--end-of-options", base + "^{commit}").decode().strip()
    )
    changes = _git(root, "diff", "--name-only", "--no-renames", "-z", sha, "--") + _git(
        root, "ls-files", "--others", "--exclude-standard", "-z"
    )
    files = sorted(set(changes.decode().split("\0")) - {""})
    tests = set()
    for name in files:
        paths = mapping.get(name)
        if (
            not paths
            or not isinstance(paths, list)
            or not (root / name).is_file()
            or name == "project.godot"
        ):
            return files, []
        clean = validate_request({"test_paths": paths})["test_paths"]
        for path in clean:
            if not (root / path).is_file() or (root / path).resolve() != root / path:
                return files, []
            tests.add("res://" + path)
    return files, sorted(tests) if len(tests) <= MAX_TEST_PATHS else []


def main(argv=None):
    p = argparse.ArgumentParser(prog="dcc-mcp-godot incremental")
    p.add_argument("--project", type=Path, required=True)
    p.add_argument("--map", type=Path, required=True)
    p.add_argument("--base", default="HEAD")
    p.add_argument("--framework", choices=["auto", "gut", "gdunit4"], default="auto")
    p.add_argument("--plan", action="store_true")
    p.add_argument("--godot")
    a = p.parse_args(argv)
    try:
        root = a.project.resolve()
        queue_path(root)
        files, paths = select(root, a.base, json.loads(a.map.read_text(encoding="utf-8-sig")))
        result = {"changed": files, "selection": paths or "full"}
        if not a.plan:
            result["run"] = run_project_tests(
                {"framework": a.framework, "test_paths": paths},
                {"project_path": str(root), "executable": a.godot},
            )
        print(json.dumps(result))
        return 0 if a.plan or result["run"]["success"] else 1
    except (ValueError, OSError, subprocess.SubprocessError) as e:
        print(json.dumps({"error": str(e)}))
        return 2
