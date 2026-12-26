import subprocess
import sys
import time

import pytest

from dcc_mcp_godot import director
from dcc_mcp_godot.tasks import queue_path, transact


@pytest.fixture
def project(tmp_path):
    def git(*args):
        subprocess.run(["git", *args], cwd=tmp_path, check=True)

    git("init", "-q")
    (tmp_path / "project.godot").write_text("config_version=5")
    git("add", "project.godot")
    git(
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=test@example.invalid",
        "-c",
        "commit.gpgsign=false",
        "commit",
        "-qm",
        "init",
    )
    return tmp_path


def config(code):
    return {
        "agents": [[sys.executable, "-c", code, "{prompt}"]] * 2,
        "checks": [
            [sys.executable, "-c", "from pathlib import Path;assert Path('work').is_file()"]
        ],
    }


def test_parallel_and_isolation(project):
    for name in ["ui", "audio"]:
        transact(queue_path(project), "add", title="hello & test", resource=name)
    jobs = director.supervise(
        project,
        config("from pathlib import Path;import sys;Path('work').write_text(sys.argv[1])"),
        2,
    )
    assert [j["status"] for j in jobs] == ["review", "review"]
    assert not (project / "work").exists()
    patches = list((queue_path(project).parent / "runs").glob("*/changes.patch"))
    assert len(patches) == 2 and all("hello & test" in p.read_text() for p in patches)


def test_failed_checks_block(project):
    db = queue_path(project)
    transact(db, "add", title="broken")
    results = director.supervise(project, config("pass"), 4)
    assert [item["status"] for item in results] == ["ready", "ready", "blocked"]


def test_timeout_and_stop(project):
    db = queue_path(project)
    transact(db, "add", title="slow")
    cfg = config("import time;time.sleep(60)")
    cfg["seconds"] = 1
    start = time.monotonic()
    assert director.supervise(project, cfg, 1)[0]["status"] == "ready"
    assert time.monotonic() - start < 15
    (db.parent / "STOP").touch()
    assert director.supervise(project, cfg, 1) == []
