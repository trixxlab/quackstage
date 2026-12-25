---
name: godot-animation-tree
description: >-
  Domain skill — Create and configure an AnimationTree node. Return AnimationTree parameters and tree type. Set an AnimationTree parameter. Add a state-machine animation node. Remove a state-machine node. Add a state-machine transition. Remove a state-machine transition. Add or replace an AnimationNode in a blend tree.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot animation-tree create_animation_tree get_animation_tree_structure set_tree_parameter add_state_machine_state remove_state_machine_state add_state_machine_transition remove_state_machine_transition set_blend_tree_node"
    tags: "godot,animation-tree,game-development"
    tools: tools.yaml
---

# Godot Animation Tree

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

Before you say that a change the player can see works, look at it in the running game: `play_scene`, `get_game_screenshot`, then open the picture. If you could not look, say so. Finish with `work_receipt` and give its lines to the user. `godot-editor` has the whole rule.
