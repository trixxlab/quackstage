"""Exercise the published MCP skill against a disposable Godot editor and game."""

import argparse
import os
import socket
import subprocess
import tempfile
import time
from pathlib import Path

from live_godot_smoke import (
    GodotMcpServer,
    _call_tool,
    _resolve_tool_name,
    _tool_context,
    bridge,
    install_main,
)


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def run(godot):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        (root / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="Debug probe"\n'
            'run/main_scene="res://main.tscn"\n'
        )
        (root / "main.tscn").write_text(
            "[gd_scene load_steps=2 format=3]\n"
            '[ext_resource type="Script" path="res://main.gd" id="1"]\n'
            '[node name="Main" type="Node"]\nscript = ExtResource("1")\n'
        )
        (root / "main.gd").write_text(
            "extends Node\nfunc _process(_delta):\n    var score = 7\n    score += 1\n"
            "    score = twice(score)\n    if score != 16:\n        get_tree().quit()\n"
            "\nfunc twice(value):\n    var product = value * 2\n    return product\n"
        )
        dap, debug, ws = port(), port(), port()
        os.environ.update(
            DCC_MCP_GODOT_BRIDGE_PORT=str(ws), DCC_MCP_GODOT_BRIDGE_URL=f"ws://127.0.0.1:{ws}"
        )
        if install_main(["install", tmp, "--dcc-path", godot, "--yes", "--json"]) != 50:
            raise RuntimeError("Installation failed")
        server = GodotMcpServer(port=0)
        server.register_builtin_actions()
        server.start(install_atexit_hook=False)
        url = server.mcp_url
        game = editor = None
        try:
            address = f"tcp://127.0.0.1:{debug}"
            editor = subprocess.Popen(
                [
                    godot,
                    "--editor",
                    "--headless",
                    "--path",
                    tmp,
                    "--dap-port",
                    str(dap),
                    "--debug-server",
                    address,
                ],
                env=dict(
                    os.environ, QUACKSTAGE_DAP_PORT=str(dap), DCC_MCP_GODOT_STUDIO_MODE="free"
                ),
            )
            until = time.monotonic() + 45
            while not bridge.get_bridge().is_connected():
                if editor.poll() is not None or time.monotonic() > until:
                    raise RuntimeError("Editor did not connect")
                time.sleep(0.1)
            _call_tool(url, "load_skill", {"skill_names": ["godot-editor"]})
            name = _resolve_tool_name(url, "debug_snapshot")
            game = subprocess.Popen(
                [godot, "--headless", "--path", tmp, "--remote-debug", address, "--max-fps", "30"]
            )
            time.sleep(2)
            result = _call_tool(
                url,
                name,
                dict(path="res://main.gd", line=4, step_over=True, replace_breakpoints=True),
            )
            context = _tool_context(result)
            assert context["locals"]["score"] == "7"
            assert context["after_step"]["locals"]["score"] == "8"
            print("DEBUG_SNAPSHOT_OK")
            trace = _tool_context(
                _call_tool(
                    url,
                    name,
                    dict(
                        path="res://main.gd",
                        line=4,
                        steps=["next", "stepIn", "stepOut"],
                        replace_breakpoints=True,
                    ),
                )
            )
            assert trace["locals"]["score"] == "7", trace
            first, inner, outer = trace["steps"]
            assert first["locals"]["score"] == "8", trace
            assert inner["locals"]["value"] == "8", trace
            assert outer["locals"]["score"] == "16", trace
            assert trace["after_step"] == outer
            print("DEBUG_TRACE_OK")
            receipt = _resolve_tool_name(url, "work_receipt")
            initial = _tool_context(_call_tool(url, receipt))
            assert not initial["visual_gate"]["passed"]
            assert initial["history_saved"], initial
            game.kill()
            game.wait()
            game = None
            command = editor.args
            editor.kill()
            editor.wait()
            until = time.monotonic() + 10
            while bridge.get_bridge().is_connected():
                if time.monotonic() > until:
                    raise RuntimeError("Editor did not detach")
                time.sleep(0.1)
            editor = subprocess.Popen(
                command, env=dict(os.environ, DCC_MCP_GODOT_STUDIO_MODE="guarded")
            )
            until = time.monotonic() + 45
            while not bridge.get_bridge().is_connected():
                if editor.poll() is not None or time.monotonic() > until:
                    raise RuntimeError("Guarded editor did not connect")
                time.sleep(0.1)
            restored = _tool_context(_call_tool(url, receipt))
            assert restored["previous_receipt"]["blocked"]
            assert not restored["visual_gate"]["passed"]
            print("RECEIPT_RESTART_OK")
            try:
                _tool_context(
                    _call_tool(
                        url, name, dict(path="res://main.gd", line=4, replace_breakpoints=True)
                    )
                )
            except RuntimeError as exc:
                if "Guarded session" not in str(exc):
                    raise
            else:
                raise RuntimeError("Guarded session accepted a risky operation")
            _call_tool(url, "load_skill", {"skill_names": ["godot-script"]})
            create = _resolve_tool_name(url, "create_script")
            _tool_context(
                _call_tool(url, create, dict(path="res://hello.gd", source="extends Node\n"))
            )
            assert (root / "hello.gd").is_file()
            assert (root / ".godot/dcc_mcp_godot/checkpoints/index.json").exists()
            print("GUARDED_WRITE_OK")
        finally:
            for proc in (game, editor):
                if proc is not None:
                    proc.kill()
                    proc.wait()
            server.stop()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    run(parser.parse_args().godot)
