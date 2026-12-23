---
name: godot-runtime
description: >-
  Domain skill — Return game-peer connection and play status. Execute one strict project-manifest action for bounded playtest control. Return one bounded page of the running game hierarchy. Return one bounded property page from a game node. Set a property on a running-game node. Compatibility-only broad public-method call; this is not an allowlist and is not a playtest or RL action path. Capture distinct runtime frames. Cancel active frame capture. Sample node properties over frames. Record the input the game receives from now on. Stop recording and return the events. Replay recorded input with its frame spacing. Find runtime nodes using a script path. Read a runtime autoload node. Read several runtime node properties. Find visible Control nodes and where to click them, one bounded page. Click a button if a player could. Wait for a runtime node, up to a timeout. Find runtime 2D or 3D nodes near a position. Set a NavigationAgent target position. Move a runtime Node2D or Node3D toward a target.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot runtime get_runtime_status execute_typed_action get_game_scene_tree get_game_node_properties set_game_node_property capture_frames cancel_capture_frames monitor_properties start_recording stop_recording replay_recording find_nodes_by_script get_autoload batch_get_properties find_ui_elements click_button_by_text wait_for_node find_nearby_nodes navigate_to move_to"
    tags: "godot,runtime,game-development"
    tools: tools.yaml
---

# Godot Runtime

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene. Exception: `execute_typed_action` with `set_property` targets a running game node and requires an absolute runtime path such as `/root/Node`; scene-relative paths are rejected.

For playtest or future RL control, use `execute_typed_action` only. The host verifies the exact effect; rejected and cancelled actions do not consume authority. A digest-bound host intent is authorized before runtime mutation, so a delayed commit after terminal timeout is rejected. `execute_game_script` is compatibility-only broad public-method execution; it is not allowlisted and is never the typed action path. Polling reads accept `budget_ms` (1-50, default 40). A response with `budget_exceeded: true` is an incomplete page and must be resumed with its opaque `next_cursor`; never treat it as a complete snapshot.

Node paths can be relative to the running scene (`Player`), include its name (`Main/Player`) or be absolute (`/root/Main/Player`). When a script error stops the game, waiting calls fail at once with the error and its line; the game can still be read, and `get_editor_errors` has the call stack. `find_ui_elements` returns `position` in canvas units and `click_position` in window pixels: pass `click_position` to the mouse tools. `click_button_by_text` searches the whole scene for the caption a player reads: the button's own text or its Label children, translated or not. It moves and clicks the real pointer, so a button covered by another control is reported, not activated. Recordings include the player's own keyboard and mouse input; gamepad events are only counted under `ignored`.
