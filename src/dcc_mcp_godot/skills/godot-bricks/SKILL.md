---
name: godot-bricks
description: >-
  Domain skill — List the ready-made game pieces, music styles and sounds, and what the project has. Add a ready-made piece: living music, game feel, characters, party effects, shareable clips, daily challenge, voices. Remove a piece and keep the files that a person changed. Compose a looping music in five layers that follows the danger. Make sound effects: game, interface and funny ones.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot bricks list_bricks add_brick remove_brick compose_music make_sounds game feel juice polish fun viral humor music soundtrack compose loop adaptive sfx sound effects audio screen shake hit stop squash stretch platformer character controller coyote time jump dash party mutators googly eyes ducks twitch vote clip replay gif video share daily challenge seed achievements trophies dialogue babble voices speech bubble"
    tags: "godot,bricks,game-development"
    tools: tools.yaml
---

# Godot Bricks

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

A brick is a piece of game that works at once, in 2D and in 3D, in any kind of game. It is copied into `res://bricks/<name>/`, belongs to the project and works without this addon. `list_bricks` gives the lines to write (`how`) and the `settings`.

- When a game feels flat, add `feel`, then call `Feel.play("hit", enemy)` where things happen. Buttons, jumps and landings are felt without code. `look` is punchy, cartoon, soft or retro.
- For music, call `compose_music`, add `music`, then `Music.play("res://music/<name>/<name>.tres")`. Set `danger_group` to a group of enemies and the music follows them. One music for each place, with another `seed` or `style`. You cannot hear it: `measures` says whether something is wrong, and the user says whether it is good. They can listen in the Bricks tab of Director Studio.
- For a character, add `movement` and put `mover_2d.tscn` or `mover_3d.tscn` in the scene. Jumps are a height and a time, not a gravity to guess: read them from the level that has to be crossed.
- For laughs, `party` changes the rules of any game and puts everything back. `clips` keeps the last seconds with F8. `challenge` gives everybody the same draw today and a result to paste. `voices` makes characters babble.

Call `add_brick` again with `settings` to change them; the scene `res://bricks/<name>/<name>.tscn` shows them in the inspector. A brick that was changed by hand is kept as it is, and reported. Screen shake and flashes make some players ill: offer them `Feel.strength` and `Feel.flashes` in the options. See `docs/bricks.md`.

Before you say that a change the player can see works, look at it in the running game: `play_scene`, `get_game_screenshot`, then open the picture. If you could not look, say so. Finish with `work_receipt` and give its lines to the user. `godot-editor` has the whole rule.
