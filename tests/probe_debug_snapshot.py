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
            "    if score != 8:\n        get_tree().quit()\n"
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
