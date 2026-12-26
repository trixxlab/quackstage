"""Find a first-parent regression with a trusted, fixed Godot SceneTree probe."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path


def git(root, *args):
    return subprocess.check_output(
        ["git", "-C", str(root), *args], text=True, stderr=subprocess.PIPE, timeout=120
    ).strip()


def history(root, good, bad):
    def commit(rev):
        return git(root, "rev-parse", "--verify", "--end-of-options", rev + "^{commit}")

    start, end = commit(good), commit(bad)
    chain = git(root, "rev-list", "--first-parent", "--max-count=4097", end).splitlines()
    if start == end or start not in chain:
        raise ValueError("Need distinct revisions on one first-parent chain within 4096 commits")
    return list(reversed(chain[: chain.index(start) + 1]))


def find_boundary(chain, check, workers):
    # Verify both endpoints and repeat the boundary to catch unstable tests.
    trace = []

    def pair(a, b):
        with ThreadPoolExecutor(max_workers=workers) as pool:
            result = list(pool.map(check, (chain[a], chain[b])))
        trace.extend(zip((chain[a], chain[b]), result))
        return result

    low, high = 0, len(chain) - 1
    if pair(low, high) != ["pass", "fail"]:
        return {"status": "invalid_endpoints", "runs": trace}
    while high - low > 1:
        mid = (low + high) // 2
        verdict = check(chain[mid])
        trace.append((chain[mid], verdict))
        if verdict == "pass":
            low = mid
        elif verdict == "fail":
            high = mid
        else:
            return {"status": "inconclusive", "runs": trace}
    if pair(low, high) != ["pass", "fail"]:
        return {"status": "unstable", "runs": trace}
    return {"status": "boundary", "last_good": chain[low], "first_bad": chain[high], "runs": trace}


def measure(root, rev, godot, probe, timeout):
    with tempfile.TemporaryDirectory(prefix="quackstage-regression-") as tmp:
        checkout = Path(tmp) / "source"
        # Local detached copies keep the original index, branch and working files untouched.
        git(root, "clone", "--quiet", "--no-checkout", "--no-local", str(root), str(checkout))
        git(checkout, "checkout", "--quiet", "--detach", rev)
        if not (checkout / "project.godot").is_file():
            return "missing_project"
        env = os.environ.copy()
        for key in (
            "HOME",
            "USERPROFILE",
            "APPDATA",
            "LOCALAPPDATA",
            "XDG_DATA_HOME",
            "XDG_CACHE_HOME",
            "XDG_CONFIG_HOME",
        ):
            directory = Path(tmp) / key
            directory.mkdir()
            env[key] = str(directory)
        command = [godot, "--headless", "--path", str(checkout)]
        script = Path(tmp) / "probe.gd"
        script.write_bytes(probe)
        for args in (["--import"], ["--script", str(script)]):
            try:
                with tempfile.TemporaryFile() as output:
                    run = subprocess.run(
                        command + args,
                        cwd=checkout,
                        env=env,
                        stdin=subprocess.DEVNULL,
                        stdout=output,
                        stderr=subprocess.STDOUT,
                        timeout=timeout,
                        check=False,
                    )
                    output.seek(0)
                    markers = []
                    for line in output:
                        if b"SCRIPT ERROR:" in line or line.startswith(b"ERROR:"):
                            return "engine_error"
                        if line.strip() in (b"QS_PASS", b"QS_FAIL"):
                            markers.append(line.strip())
            except subprocess.TimeoutExpired:
                return "timeout"
            if run.returncode != 0:
                return "process_error"
        if markers == [b"QS_PASS"]:
            return "pass"
        if markers == [b"QS_FAIL"]:
            return "fail"
        return "missing_or_ambiguous_marker"


def main(argv=None):
    parser = argparse.ArgumentParser(prog="dcc-mcp-godot regression")
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--good", required=True)
    parser.add_argument("--bad", default="HEAD")
    parser.add_argument("--probe", type=Path, required=True)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--workers", type=int, choices=(1, 2), default=1)
    parser.add_argument("--timeout", type=int, default=90)
    args = parser.parse_args(argv)
    try:
        root = args.project.resolve(strict=True)
        if (
            not 1 <= args.timeout <= 600
            or Path(git(root, "rev-parse", "--show-toplevel")).resolve() != root
        ):
            raise ValueError("Use the Git repository root and a timeout of 1-600 seconds")
        binary = shutil.which(args.godot)
        if not binary:
            raise ValueError("Godot executable not found")
        godot = str(Path(binary).resolve())
        chain = history(root, args.good, args.bad)
        probe = args.probe.read_bytes()

        def check(rev):
            return measure(root, rev, godot, probe, args.timeout)

        result = find_boundary(chain, check, args.workers)
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        print(json.dumps({"status": "error", "message": str(exc)}))
        return 2
    print(json.dumps(result))
    return 0 if result["status"] == "boundary" else 2
