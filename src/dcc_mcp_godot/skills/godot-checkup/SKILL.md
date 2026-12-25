---
name: godot-checkup
description: >-
  Domain skill — Check code, files, 3D models, animations and release readiness, and tell new problems from old ones. Explore a level with the player's own body: holes, traps and places out of reach. Check the menus on several screens and languages: cut, covered or unreadable. Repair and lighten a copy of a 3D model in a hidden Blender.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot checkup check_project check_world check_interface repair_model asset doctor world doctor ui doctor animation doctor release doctor audit lint broken references missing files mesh holes triangles decimate textures pivot foot sliding unreachable traps contrast safe area gamepad focus translation publish go no-go export readiness"
    tags: "godot,checkup,game-development"
    tools: tools.yaml
---

# Godot Checkup

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

The checks run in hidden copies of Godot, next to the user's work. Only `repair_model` with `save_as` writes to the project, and only a new file. Each finding has a `problem`, a `fix`, a `severity`, and `new: true` when it was not there before your first change of the session.

- After writing code or scenes, call `check_project` with `areas: ["code"]`. It finds what an assistant gets wrong without any error: files, signals, methods, nodes, input actions, groups and animations that do not exist. Fix every new error before you say that you are done.
- After adding models, check `models` and `animations`. For a heavy or broken model, call `repair_model`, look at both `pictures`, show them to the user, then call it again with `job` and `save_as`. `still_wrong` is what it could not mend.
- After building or generating a level, call `check_world`. It walks, falls and jumps with the player's own body and answers with places and a `map`. Doors, ladders, lifts and enemies are unknown to it: name the places behind them in `starts`, or in `ignore`. When `player.guessed` is not empty, pass the real `speed` or `jump_height`.
- After touching a menu, call `check_interface`. Use `events` to reach a screen that opens later. When `empty` is true, read `note` before you conclude.
- Before a release, call `check_project` with `areas: ["release"]`. `no_go` means that an error remains. `go` means that these checks found nothing: a person still has to play the game.

`info` findings are remarks: mention them, do not change the project for them. A long check answers `running`, then `lab_result` of `godot-lab` waits for it. Colours, shaders and frame rates are not checked. Windows and Linux only; `repair_model` needs Blender. See `docs/checkup.md`.

Before you say that a change the player can see works, look at it in the running game: `play_scene`, `get_game_screenshot`, then open the picture. If you could not look, say so. Finish with `work_receipt` and give its lines to the user. `godot-editor` has the whole rule.
