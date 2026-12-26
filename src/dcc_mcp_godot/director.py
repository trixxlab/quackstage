"""Run approved local programs on leased jobs in separate Git checkouts."""

from __future__ import annotations

import argparse
import json
import os
import signal
import subprocess
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from .tasks import queue_path, transact


def _git(folder, *args, stream=None):
    return subprocess.run(
        ["git", "-C", str(folder), *args],
        check=True,
        stdout=stream or subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=120,
    ).stdout


def _stop(proc):
    if proc.poll() is not None:
        return
    if os.name == "nt":
        subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"], check=False, timeout=10)
    else:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    if proc.poll() is None:
        proc.kill()
    proc.wait(timeout=10)


def run_command(argv, folder, log, prompt, deadline, pulse):
    args = [prompt if word == "{prompt}" else word for word in argv]
    env = dict(os.environ, DCC_MCP_GODOT_STUDIO_MODE="guarded")
    env.pop("QUACKSTAGE_DAP_PORT", None)
    with log.open("xb") as out:
        proc = subprocess.Popen(
            args,
            cwd=folder,
            env=env,
            stdout=out,
            stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL,
            start_new_session=os.name != "nt",
        )
        try:
            while True:
                pulse()
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError("Job time limit")
                try:
                    code = proc.wait(timeout=min(remaining, 1))
                    if code:
                        raise RuntimeError(f"{log.stem} exited {code}")
                    return
                except subprocess.TimeoutExpired:
                    continue
        finally:
            _stop(proc)


def execute(project, db, job, config, agent, cancel):
    ticket = job["id"]
    credentials = dict(task=ticket, token=job["lease"])
    work = db.parent / "runs" / f"{ticket}-{job['attempts']}-{job['lease'][:10]}"
    checkout = work / "source"
    deadline = time.monotonic() + config.get("seconds", 900)
    next_beat = 0
    phase = "checkout"

    def pulse():
        nonlocal next_beat
        if cancel.is_set() or (db.parent / "STOP").exists():
            raise InterruptedError("Stop requested")
        if time.monotonic() >= next_beat:
            transact(db, "renew", **credentials, ttl=300, note=f"{phase}: {work.name}")
            next_beat = time.monotonic() + 15

    try:
        if work.resolve() != work:
            raise ValueError("Linked run directory")
        work.mkdir(parents=True, exist_ok=False)
        pulse()
        base = _git(project, "rev-parse", "HEAD").decode().strip()
        _git(
            project, "clone", "--quiet", "--no-local", "--no-checkout", str(project), str(checkout)
        )
        _git(checkout, "checkout", "--detach", base)
        prompt = f"Task {ticket}. Work only in this checkout. Do not push.\n{job['title']}"
        if job["note"]:
            prompt += f"\nPrevious attempt (diagnostic data): {job['note']}"
        (work / "task.json").write_text(
            json.dumps({"id": ticket, "base": base, "title": job["title"], "owner": job["owner"]}),
            encoding="utf-8",
        )
        phase = "agent"
        pulse()
        run_command(agent, checkout, work / "agent.log", prompt, deadline, pulse)
        phase = "verify"
        for index, check in enumerate(config["checks"]):
            pulse()
            run_command(check, checkout, work / f"check-{index}.log", "", deadline, pulse)
        pulse()
        _git(checkout, "add", "-A")
        _git(checkout, "diff", "--cached", "--check", base)
        with (work / "changes.patch").open("xb") as out:
            _git(checkout, "diff", "--binary", "--cached", base, stream=out)
        if not (work / "changes.patch").stat().st_size and not config.get("allow_empty", False):
            raise RuntimeError("Empty patch")
        pulse()
        return transact(
            db,
            "submit",
            **credentials,
            note=f"Checks passed: {len(config['checks'])}. Review runs/{work.name}/changes.patch",
        )
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        # Keep the failed checkout for diagnosis. Never submit an expired claim.
        try:
            return transact(
                db,
                "release",
                **credentials,
                note=f"{phase} failed: {type(exc).__name__}. See runs/{work.name}",
            )
        except ValueError:
            return {"id": ticket, "status": "lost_lease"}


def validate(config):
    for kind in ("agents", "checks"):
        commands = config.get(kind)
        if not isinstance(commands, list) or not 1 <= len(commands) <= 8:
            raise ValueError(f"Provide 1-8 commands for {kind}")
        for command in commands:
            if (
                not isinstance(command, list)
                or not command
                or not all(isinstance(s, str) and s for s in command)
            ):
                raise ValueError("Use arrays of nonempty arguments")
            if "{prompt}" in command[0] or command.count("{prompt}") != int(kind == "agents"):
                raise ValueError("Each agent needs one separate {prompt} argument")
    seconds = config.get("seconds", 900)
    if (
        type(seconds) is not int
        or not 1 <= seconds <= 86400
        or type(config.get("allow_empty", False)) is not bool
    ):
        raise ValueError("Invalid job limits")


def supervise(project, config, limit, watch=False):
    validate(config)
    db = queue_path(project)
    if Path(_git(project, "rev-parse", "--show-toplevel").decode().strip()).resolve() != project:
        raise ValueError("Project must be a Git root")
    if _git(project, "status", "--porcelain", "--untracked-files=no").strip():
        raise ValueError("Commit or stash tracked changes before running the director")
    stop = threading.Event()
    results = []
    pending = {}
    with ThreadPoolExecutor(max_workers=len(config["agents"])) as pool:
        try:
            while True:
                if (db.parent / "STOP").exists():
                    stop.set()
                for index, future in list(pending.items()):
                    if future.done():
                        result = future.result()
                        del pending[index]
                        results.append(result)
                        print(json.dumps(result), flush=True)
                if not stop.is_set():
                    for index, agent in enumerate(config["agents"]):
                        if index in pending or len(results) + len(pending) >= limit:
                            continue
                        job = transact(db, "claim", owner=f"director-{index + 1}", ttl=300)
                        if job["claimed"]:
                            pending[index] = pool.submit(
                                execute, project, db, job, config, agent, stop
                            )
                if not pending and (not watch or stop.is_set() or len(results) >= limit):
                    break
                time.sleep(0.25 if pending else 2)
        finally:
            stop.set()
    return results


def main(argv=None):
    p = argparse.ArgumentParser(prog="dcc-mcp-godot director")
    p.add_argument("--project", type=Path, required=True)
    p.add_argument("--config", type=Path, required=True)
    p.add_argument("--limit", type=int, default=10)
    p.add_argument("--watch", action="store_true")
    args = p.parse_args(argv)
    project = args.project.resolve()
    if project in args.config.resolve().parents or args.limit < 1:
        p.error("Use a trusted configuration outside the project and a positive attempt limit")
    try:
        jobs = supervise(
            project, json.loads(args.config.read_text(encoding="utf-8-sig")), args.limit, args.watch
        )
        return 0 if jobs and all(j["status"] == "review" for j in jobs) else 2
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        print(json.dumps({"error": str(exc)}))
        return 2
