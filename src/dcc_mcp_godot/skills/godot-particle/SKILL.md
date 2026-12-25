---
name: godot-particle
description: >-
  Domain skill — Add GPUParticles2D or GPUParticles3D. Configure a ParticleProcessMaterial. Set particle color gradient points. Apply a deterministic particle preset. Return particle system properties.
license: MIT
compatibility: "Godot 4.4+; dcc-mcp-core 0.19+"
allowed-tools: "python"
metadata:
  dcc-mcp:
    dcc: godot
    layer: domain
    version: "0.1.0"
    search-hint: "Godot particle create_particles set_particle_material set_particle_color_gradient apply_particle_preset get_particle_info"
    tags: "godot,particle,game-development"
    tools: tools.yaml
---

# Godot Particle

Use these editor-integrated tools after opening the target Godot project. Resource and filesystem paths must remain under `res://`; `node_path` values are scene-tree paths relative to the edited scene.

Before you say that a change the player can see works, look at it in the running game: `play_scene`, `get_game_screenshot`, then open the picture. If you could not look, say so. Finish with `work_receipt` and give its lines to the user. `godot-editor` has the whole rule.
