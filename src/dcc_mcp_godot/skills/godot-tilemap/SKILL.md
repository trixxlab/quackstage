---
name: godot-tilemap
description: >-
  Domain skill — Set one TileMapLayer cell. Fill a rectangle of TileMapLayer cells. Read one TileMapLayer cell. Clear TileMapLayer cells. Return TileMapLayer and TileSet information. Return used TileMapLayer coordinates.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot tilemap tilemap_set_cell tilemap_fill_rect tilemap_get_cell tilemap_clear tilemap_get_info tilemap_get_used_cells"
    tags: "godot,tilemap,game-development"
    tools: tools.yaml
---

# Godot Tilemap

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

Before you say that a change the player can see works, look at it in the running game: `play_scene`, `get_game_screenshot`, then open the picture. If you could not look, say so. Finish with `work_receipt` and give its lines to the user. `godot-editor` has the whole rule.
