"""One-shot GDScript inspection through the local editor's Debug Adapter Protocol."""

from __future__ import annotations

import argparse
import json
import socket
import threading
import time
from pathlib import Path

_inspection = threading.Lock()
STEP_COMMANDS = ("next", "stepIn", "stepOut")
MAX_MCP_STEPS = 5
MAX_STEP_OUT_LINES = 20


class DebugError(Exception):
    """The adapter could not complete an inspection."""


class Session:
    def __init__(self, sock):
        self.sock = sock
        self.buffer = bytearray()
        self.seq = 0
        self.stopped = None

    def _receive(self, deadline):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("Godot DAP deadline exceeded")
        self.sock.settimeout(remaining)
        chunk = self.sock.recv(65536)
        if not chunk:
            raise DebugError("Godot closed the debug connection")
        self.buffer.extend(chunk)

    def read(self, deadline):
        while b"\r\n\r\n" not in self.buffer:
            if len(self.buffer) > 4096:
                raise DebugError("DAP header too long")
            self._receive(deadline)
        header, _, tail = self.buffer.partition(b"\r\n\r\n")
        lengths = [
            line.partition(b":")[2].strip()
            for line in header.splitlines()
            if line.partition(b":")[0].lower() == b"content-length"
        ]
        if len(header) > 4096 or len(lengths) != 1 or not lengths[0].isdigit():
            raise DebugError("Invalid DAP header")
        size = int(lengths[0])
        if not 0 < size <= 8 * 1024 * 1024:
            raise DebugError("Invalid DAP message size")
        self.buffer = tail
        while len(self.buffer) < size:
            self._receive(deadline)
        packet = json.loads(self.buffer[:size])
        del self.buffer[:size]
        if not isinstance(packet, dict):
            raise DebugError("Invalid DAP message")
        if packet.get("type") == "event":
            event = packet.get("event")
            if event == "stopped":
                self.stopped = packet["body"]
            elif event == "continued":
                self.stopped = None
            elif event in ("terminated", "exited"):
                raise DebugError("Game ended during inspection")
        return packet

    def request(self, command, **arguments):
        self.seq += 1
        data = json.dumps(
            dict(seq=self.seq, type="request", command=command, arguments=arguments)
        ).encode()
        self.sock.settimeout(5)
        self.sock.sendall(b"Content-Length: %d\r\n\r\n" % len(data) + data)
        deadline = time.monotonic() + 5
        while True:
            msg = self.read(deadline)
            if msg.get("type") == "event":
                continue
            if (msg.get("type"), msg.get("request_seq"), msg.get("command")) != (
                "response",
                self.seq,
                command,
            ):
                raise DebugError("Unexpected DAP response")
            if not msg.get("success"):
                raise DebugError(f"{command}: {msg.get('message', 'rejected')}")
            return msg.get("body", {})

    def wait(self, seconds):
        deadline = time.monotonic() + seconds
        while self.stopped is None:
            self.read(deadline)
        return self.stopped["threadId"]

    def stack(self, thread):
        frames = self.request("stackTrace", threadId=thread)["stackFrames"]
        if not frames:
            raise DebugError("No stack frames at stop")
        return frames

    def snapshot(self, frames):
        scopes = self.request("scopes", frameId=frames[0]["id"])["scopes"]
        local = {}
        for scope in scopes:
            if scope.get("presentationHint") == "locals" or scope["name"].lower().startswith(
                "local"
            ):
                # Godot may publish the frame before its local variables arrive.
                for delay in (0, 0.05, 0.15, 0.3, 0.5):
                    if delay:
                        time.sleep(delay)
                    try:
                        values = self.request(
                            "variables", variablesReference=scope["variablesReference"]
                        )
                        break
                    except DebugError as exc:
                        if str(exc) != "variables: unknown" or delay == 0.5:
                            raise
                local = {v["name"]: v["value"] for v in values["variables"]}
                break
        return {"stack": frames, "locals": local}

    def inspect(self, path, line, timeout, step, *, budget=None):
        deadline = time.monotonic() + budget if budget else None
        self.request("initialize", adapterID="godot", linesStartAt1=True, pathFormat="path")
        self.request("attach")
        source = dict(name=path.name, path=str(path), checksums=[])
        thread = None
        try:
            result = self.request("setBreakpoints", source=source, breakpoints=[{"line": line}])
            if not any(b.get("verified") and b["line"] == line for b in result["breakpoints"]):
                raise DebugError("Breakpoint not verified at requested line")
            self.request("configurationDone")
            hit = self.wait(timeout)
            frames = self.stack(hit)
            top = frames[0]
            if (
                self.stopped["reason"] != "breakpoint"
                or top["line"] != line
                or Path(top["source"]["path"]).resolve() != path
            ):
                raise DebugError("Unrelated stop, left paused for manual inspection")
            thread = hit
            snap = self.snapshot(frames)
            trace = []
            for command in ["next"] if step is True else step or []:
                if command not in STEP_COMMANDS:
                    raise DebugError("Unsupported step")
                # Godot 4.8 accepts stepIn and next but can leave stepOut unanswered.
                # Walk to a strictly shallower stack, within one bounded request.
                depth = len(frames)
                returning = command == "stepOut"
                if returning and depth < 2:
                    raise DebugError("Cannot step out of the outermost frame")
                for _ in range(MAX_STEP_OUT_LINES if returning else 1):
                    if deadline is not None and time.monotonic() >= deadline:
                        raise DebugError("Debug trace budget exhausted")
                    self.stopped = None
                    self.request("next" if returning else command, threadId=hit)
                    thread = None
                    next_hit = self.wait(timeout)
                    if self.stopped["reason"] != "step" or next_hit != hit:
                        raise DebugError("Unexpected stop after step, check the editor")
                    thread = next_hit
                    frames = self.stack(thread)
                    if not returning or len(frames) < depth:
                        break
                else:
                    raise DebugError(f"stepOut exceeded {MAX_STEP_OUT_LINES} lines")
                trace.append(self.snapshot(frames))
            if trace:
                snap["after_step"] = trace[-1]
                if isinstance(step, list):
                    snap["steps"] = trace
            return snap
        finally:
            try:
                cleared = self.request("setBreakpoints", source=source, breakpoints=[])
                if cleared["breakpoints"]:
                    raise DebugError("Check breakpoints in Godot: cleanup incomplete")
            finally:
                if thread is not None and self.stopped is not None:
                    self.request("continue", threadId=thread)


def validate_snapshot(params):
    path = params.get("path")
    line = params.get("line")
    if set(params) - {"path", "line", "step_over", "steps", "replace_breakpoints"}:
        raise DebugError("Unknown debug options")
    if params.get("replace_breakpoints") is not True:
        raise DebugError("Explicit breakpoint replacement consent required")
    if type(line) is not int or line < 1 or type(params.get("step_over", False)) is not bool:
        raise DebugError("Invalid line or step_over")
    if "steps" in params:
        steps = params["steps"]
        if "step_over" in params:
            raise DebugError("Choose either steps or step_over")
        if (
            not isinstance(steps, list)
            or not 1 <= len(steps) <= MAX_MCP_STEPS
            or any(step not in STEP_COMMANDS for step in steps)
        ):
            raise DebugError(f"Expected 1-{MAX_MCP_STEPS} steps: next, stepIn, stepOut")
    if (
        not isinstance(path, str)
        or not path.startswith("res://")
        or not path.endswith(".gd")
        or any(c in path[6:] for c in ("\\", ":", "\x00"))
        or any(not part or part.startswith(".") for part in path[6:].split("/"))
    ):
        raise DebugError("Expected res:// script path")


def inspect_project(params, context):
    validate_snapshot(params)
    port = int(context["port"])
    if not 1024 <= port <= 65535 or port != context["port"]:
        raise DebugError("Invalid editor port")
    root = Path(context["project_path"]).resolve(strict=True)
    file = root / params["path"][6:]
    if (
        file.resolve(strict=True) != file
        or not file.is_file()
        or not (root / "project.godot").is_file()
    ):
        raise DebugError("Script must be a regular file in the connected project")
    if not _inspection.acquire(blocking=False):
        raise DebugError("A debug snapshot is already running")
    try:
        with socket.create_connection(("127.0.0.1", port), timeout=5) as sock:
            steps = params.get("steps", params.get("step_over", False))
            return Session(sock).inspect(file, params["line"], 10, steps, budget=30)
    finally:
        _inspection.release()


def main(argv=None):
    parser = argparse.ArgumentParser(prog="dcc-mcp-godot debug-snapshot")
    parser.add_argument("script", type=Path)
    parser.add_argument("line", type=int)
    parser.add_argument("--port", type=int, default=6006)
    parser.add_argument("--timeout", type=int, default=20)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--step-over", action="store_true")
    mode.add_argument("--steps", nargs="+", choices=STEP_COMMANDS)
    parser.add_argument(
        "--replace-breakpoints",
        action="store_true",
        required=True,
        help="Replace and then clear all breakpoints in this script",
    )
    args = parser.parse_args(argv)
    if args.steps and len(args.steps) > 20:
        parser.error("At most 20 steps")
    path = args.script.resolve()
    if not path.is_file() or path.suffix != ".gd" or args.line < 1:
        parser.error("Expected an existing .gd file and a positive line")
    if not 1 <= args.port <= 65535 or not 1 <= args.timeout <= 300:
        parser.error("Invalid port or timeout (1-300 seconds)")
    try:
        with socket.create_connection(("127.0.0.1", args.port), timeout=5) as sock:
            result = Session(sock).inspect(
                path, args.line, args.timeout, args.steps or args.step_over
            )
    except (OSError, DebugError, ValueError, KeyError, TypeError) as exc:
        print(json.dumps({"error": str(exc)}))
        return 1
    print(json.dumps(result))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
