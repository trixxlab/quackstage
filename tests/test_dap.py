"""Regression tests for the one-shot Godot DAP client."""

import json
import time
from unittest.mock import Mock, call

import pytest

from dcc_mcp_godot import cli, dap


def frame(packet):
    data = json.dumps(packet, ensure_ascii=False).encode()
    return b"Content-Length: %d\r\n\r\n" % len(data) + data


def test_fragmented_stop_before_reply():
    sock = Mock()
    stop = frame(dict(type="event", event="stopped", body={"threadId": 2}))
    reply = frame(
        dict(type="response", command="next", request_seq=1, success=True, body={"note": "arrêt"})
    )
    sock.recv.side_effect = [stop[:7], stop[7:] + reply[:-3], reply[-3:]]
    session = dap.Session(sock)
    assert session.request("next") == {"note": "arrêt"}
    assert session.wait(1) == 2


@pytest.mark.parametrize(
    "data",
    [b"", b"Bad: header", b"Content-Length: 99999999", b"Content-Length: 1\r\nContent-Length: 1"],
)
def test_invalid_frames(data):
    sock = Mock()
    sock.recv.return_value = data + b"\r\n\r\n" if data else b""
    with pytest.raises(dap.DebugError):
        dap.Session(sock).read(time.monotonic() + 1)


def test_refuse_unconfirmed_replacement(tmp_path, monkeypatch):
    connect = Mock()
    monkeypatch.setattr(dap.socket, "create_connection", connect)
    with pytest.raises(SystemExit):
        cli.main(["debug-snapshot", str(tmp_path / "demo.gd"), "4"])
    connect.assert_not_called()


@pytest.mark.parametrize("line", [4, 5])
def test_cleanup_resumes_only_our_stop(tmp_path, line):
    path = tmp_path / "demo.gd"
    session = dap.Session(Mock())
    session.stopped = dict(reason="breakpoint", threadId=1)
    session.request = Mock(
        side_effect=[
            {},
            {},
            {"breakpoints": [{"verified": True, "line": 4}]},
            {},
            {"stackFrames": [{"line": line, "source": {"path": str(path)}, "id": 0}]},
            *([dap.DebugError("scope failure")] if line == 4 else []),
            {"breakpoints": []},
            {},
        ]
    )
    with pytest.raises(dap.DebugError, match="scope failure" if line == 4 else "Unrelated"):
        session.inspect(path, 4, 5, False)
    calls = session.request.call_args_list
    assert (
        call(
            "setBreakpoints",
            source=dict(name=path.name, path=str(path), checksums=[]),
            breakpoints=[],
        )
        in calls
    )
    assert (call("continue", threadId=1) in calls) == (line == 4)


def test_late_locals(monkeypatch):
    monkeypatch.setattr(dap.time, "sleep", lambda _: None)
    session = dap.Session(Mock())
    session.request = Mock(
        side_effect=[
            {"scopes": [{"name": "Locals", "variablesReference": 1}]},
            dap.DebugError("variables: unknown"),
            {"variables": [{"name": "score", "value": "7"}]},
        ]
    )
    assert session.snapshot([{"id": 0}])["locals"] == {"score": "7"}


@pytest.mark.parametrize(
    "bad",
    [
        {"path": "res://../outside.gd"},
        {"line": True},
        {"port": 1234},
        {"replace_breakpoints": False},
        {"step_over": 1},
        {"step_over": True, "steps": ["next"]},
        {"steps": None},
        {"steps": []},
        {"steps": "next"},
        {"steps": ["next"] * 6},
        {"steps": ["continue"]},
        {"steps": ["next", {}]},
        {"path": "res://.godot/x.gd"},
    ],
)
def test_mcp_denies_invalid_requests_before_host(monkeypatch, bad):
    from dcc_mcp_godot import capability_dispatch as dispatch

    host = Mock()
    monkeypatch.setattr(dispatch, "call_host", host)
    params = dict(path="res://main.gd", line=4, replace_breakpoints=True)
    result = dispatch.dispatch("debug_snapshot", {**params, **bad})
    assert result["error"] == "debug_snapshot_failed"
    host.assert_not_called()


def test_debug_host_refusal_prevents_connection(monkeypatch):
    from dcc_mcp_core.bridge import BridgeRpcError

    from dcc_mcp_godot import capability_dispatch as dispatch

    host = Mock(side_effect=BridgeRpcError(-32011, "refused"))
    connect = Mock()
    monkeypatch.setattr(dispatch, "call_host", host)
    monkeypatch.setattr(dap.socket, "create_connection", connect)
    result = dispatch.dispatch(
        "debug_snapshot", dict(path="res://main.gd", line=4, replace_breakpoints=True)
    )
    assert result["error"] == "refused_by_user"
    connect.assert_not_called()


@pytest.mark.parametrize(
    ("depth", "reason", "error", "expected_steps", "resume"),
    [
        (1, "step", "outermost", 0, True),
        (2, "step", "exceeded", 2, True),
        (2, "breakpoint", "Unexpected stop", 1, False),
    ],
)
def test_step_out_boundaries(monkeypatch, tmp_path, depth, reason, error, expected_steps, resume):
    monkeypatch.setattr(dap, "MAX_STEP_OUT_LINES", 2)
    session = dap.Session(Mock())
    path = tmp_path / "main.gd"
    frame = {"line": 4, "source": {"path": str(path)}}
    session.stack = Mock(return_value=[frame] * depth)
    session.snapshot = Mock(return_value={})
    session.request = Mock(
        side_effect=lambda command, **args: (
            {"breakpoints": [{"verified": True, "line": 4}]}
            if args.get("breakpoints")
            else {"breakpoints": []}
        )
    )
    reasons = iter(["breakpoint", reason, reason])

    def wait(seconds):
        session.stopped = {"reason": next(reasons), "threadId": 1}
        return 1

    session.wait = wait
    with pytest.raises(dap.DebugError, match=error):
        session.inspect(path, 4, 1, ["stepOut"])
    calls = session.request.call_args_list
    assert calls.count(call("next", threadId=1)) == expected_steps
    assert not any(c.args[0] == "stepOut" for c in calls)
    assert (call("continue", threadId=1) in calls) is resume
    assert any(c.kwargs.get("breakpoints") == [] for c in calls)
