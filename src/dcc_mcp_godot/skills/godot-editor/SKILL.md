---
name: godot-editor
description: >-
  Domain skill — Return errors and warnings from the editor and the running game, with file, line and call stack. Capture the selected editor viewport to a PNG. Capture one offscreen 2D Control or textured Sprite2D by node path, reframing to fit and restoring pan/zoom. Render a scene offscreen to a PNG, reporting rendering method and unique-color count. Save a PNG of the running game. Open it before you call a change done. Say what was played and looked at since the project last changed. Ask for it before you call your work done, and show it to the user. Run one @tool method with an observational budget and optional caller-driven chunks. Forget the captured editor and game messages. Return node signals and their connections. Reload the DCC-MCP editor plugin. Rescan project files and reload changed scripts. Return recent editor and game messages, prints included. Return the current editor scene-tree selection. Set the editor selection by node paths.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot editor get_editor_errors get_editor_screenshot capture_target_screenshot render_scene_preview get_game_screenshot work_receipt execute_editor_script clear_output get_signals reload_plugin reload_project get_output_log get_editor_selection set_editor_selection"
    tags: "godot,editor,game-development"
    tools: tools.yaml
---

# Godot Editor

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

Screenshots copy pixels on the Godot thread and finalize PNG encoding in the adapter. Responses include measured `elapsed_ms`, `budget_ms`, and `budget_exceeded`; the budget is fail-closed for traversal work but cannot preempt user GDScript. Use `chunked=true` and caller-provided cursors for long editor scripts. `render_scene_preview` renders a `.tscn`/`.scn` offscreen and returns `rendering_method` and `unique_colors` with every frame: it needs a windowed host (`--headless` degrades to `rendering/dummy` and is refused, not silently blanked), and it errors instead of rendering when a requested `rendering_method` is not the one actually active. Platform coverage is per launch path and is measured or explicitly not measured, so see `docs/scene-preview.md` before promising headless or unattended rendering. `capture_target_screenshot` captures one offscreen 2D `Control` or textured `Sprite2D` by `node_path` relative to the edited scene: it centers the target and fits ~80% of the capture (aspect ratio preserved), renders the target alone into a real offscreen viewport for verifiable pixels, waits for real editor frames, and restores the original pan and zoom after both success and failure. It needs a windowed host (headless rendering is refused). Targets must already be in the open scene; runtime targets use the game screenshot path instead.

`get_editor_errors` returns errors and warnings from the editor (`source: editor`), the running game (`game`) and refused tool calls (`adapter`). Each has a `level`, a `message` and a `count`; script errors add `file`, `line` and `stack`. Check it after running a scene, and pass `next_since` back as `since` to see only what is new. Godot's own log needs Godot 4.5+; `capture` says whether it is active. `get_output_log` adds prints.

The user follows your work in Director Studio, a panel of the editor, and may have to approve risky actions there. `waiting_for_user` means nothing was done yet: tell them Godot is waiting, then send the same call again. After `refused_by_user` or `stopped_by_user`, do not retry or reach the same result another way: ask them. See `docs/director-studio.md`.

## Look before you say that it works

Code that compiles, a call that succeeds and a green `lab_play` or check do not show what
the player sees. When a change shows on screen, finish the piece of work with a look at the
running game:

1. `play_scene` (`godot-scene-management`), with `mode: main` for the whole game.
2. Go to what changed, with the input tools if the player has to.
3. `get_game_screenshot`, then open the PNG it wrote at `path` and compare it with what the
   user asked. For a movement, use `capture_frames` (`godot-runtime`) and open the frames.
4. Read `get_editor_errors`. Fix what is wrong, and look again.
5. `stop_scene`, if you started the game.
6. `work_receipt`, once nothing will change any more. It says what was played and looked at
   for the files as they are now: a run or a picture from before the last change does not
   count. Give its lines to the user with your report, the bad ones too.

Once for each piece of work is enough, not after every call. A picture of the editor or a
scene preview is not the running game, and a picture you did not open proves nothing. If you
cannot run the game or see pictures, say that nobody has looked at it yet, and tell the user
what to check on screen. In your report, keep what you saw in the running game apart from
what you only read in the code.
