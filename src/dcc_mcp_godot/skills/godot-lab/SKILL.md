---
name: godot-lab
description: >-
  Domain skill — Play the game out of sight, much faster than real time, and check that it holds. Nothing is drawn: it does not know how the game looks. Find which change broke the game, down to the lines. Play the same game on two versions and list what differs, in order. Play several settings or edits without changing the project, and rank them. Search for the settings that bring the game to a goal, such as a win rate. Wait for a running experiment, or read the last one. Stop the running experiment. List the saved states of the project files, newest first.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot lab lab_play lab_find_cause lab_compare lab_try_variants lab_tune lab_result lab_cancel list_checkpoints crash bug regression bisect blame which change broke replay bot playtest balance tuning difficulty compare versions side effects"
    tags: "godot,lab,game-development"
    tools: tools.yaml
---

# Godot Lab

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

The Labo plays the game in hidden copies of Godot, several at a time and many times faster than real time. It never writes to the project, and the player's saves are out of its reach. Unsaved scenes are played as they are in the editor. The same seed and inputs give the same game, unless the game calls `randomize()`, reads the real clock or uses threads or the network.

- After a change, call `lab_play`. It fails on script errors, crashes, freezes and broken `expect` rules, and returns the fewest inputs that show the problem. A green result means that the game ran, not that it looks right.
- When something broke, call `lab_find_cause` with the same arguments before reading code. It plays the older checkpoints, isolates the guilty lines, and checks that the present project works without them: `confirmed`. Fix the cause it names; restoring a checkpoint is the user's decision.
- To see what a change really does, call `lab_compare`. `different_from_the_start` is the change itself and `consequences` what follows from it, in order. Tell the user about consequences they did not ask for.
- To tune the game, call `lab_try_variants` with a `measure` and a `score`, then apply the winner with the normal tools. When you know the goal but not the values, call `lab_tune`: it searches between two bounds, tells which settings change nothing, and plays the answer again on other seeds. A bot is not a player: present the figures as what they are.

`not_failing` means that this scenario does not show the bug: describe it as an `expect` rule. `always_failing` means that it is older than every checkpoint. One experiment runs at a time; a long one answers `running`, then `lab_result` waits for it. The user can switch on the guard, which plays after each burst of changes: `lab_result` without `job` also reads its verdict. Rendering is off, so pixels, shaders and frame rates are not checked. Windows and Linux only. See `docs/labo.md`.

Before you say that a change the player can see works, look at it in the running game: `play_scene`, `get_game_screenshot`, then open the picture. If you could not look, say so. Finish with `work_receipt` and give its lines to the user. `godot-editor` has the whole rule.
