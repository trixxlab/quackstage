# Checks

The checks look for what an AI gets wrong without any error message: a file that does not exist, a
model with holes, a place where the player gets stuck, a button nobody can click. They run in hidden
copies of Godot, next to your work.

Open them with **Quackstage → Open Director Studio**, tab **Checks**. The AI has the same tools in the
`godot-checkup` skill.

| Button | Tool | Question |
| --- | --- | --- |
| **Code and files** | `check_project`, `areas: ["code"]` | Does everything the code names exist? |
| **3D models and animations** | `check_project`, `areas: ["models", "animations"]` | Can these models go in a game? |
| **Explore the level** | `check_world` | Can the player fall out, get stuck, or miss something? |
| **Menus on every screen** | `check_interface` | Can everybody read and use the menus? |
| **Ready to publish?** | `check_project`, `areas: ["release"]` | Go, or no go? |
| **Repair a model…** | `repair_model` | Can a hidden Blender mend it? |

`lab_tune`, which looks for the settings that reach a goal, is in [The Labo](labo.md#tuning).

Each problem comes with its file, its line or node, and what to do. Click it to go there. Errors break
the game, warnings deserve a look, remarks are only remarks.

**New or old?** Code, levels and menus are also checked as they were before the first change of the AI
in this session. What it has just broken comes first, with `new: true`. `since` picks another
checkpoint, and `"none"` skips the comparison. A model is new when its file has changed.

The guard of the Labo uses this too: when the game still runs after a change, it looks for new errors in
the code, such as a wrong path in a function that nobody has called yet.

## Code and files

- Files, scenes and resources that do not exist, or whose capitals differ. Windows forgives that, an
  exported game does not.
- Signals connected to a method that is gone, nodes that are not in the scene, scripts that do not
  compile.
- Input actions, groups and animations that do not exist, with the likely name.
- The same function copied in two scripts, as a remark.
- Files written to `res://`, which an exported game cannot do.

## Models and animations

| Check | Notes |
| --- | --- |
| Triangles, textures, surfaces | the budget follows the renderer of the project; `budget` changes it |
| Holes, crumbs, inside-out parts | a hole is a small opening in a piece; an open bottom is not one |
| Pivot, size, uneven scale | a pivot far from the model, a chair 40 m high |
| Texture coordinates, normals, false transparency | |
| The odd one out | far more or far less detailed than the other models of the project |
| Broken tracks, empty animations | an animation that moves a bone or a node that does not exist |
| Loops | a cycle that does not loop, or that jumps when it starts again |
| Sliding feet | measured on the lowest foot of a character that stands upright |

`walk_speeds` gives the speed at which the feet of each walk do not slide.

### Repair

A hidden Blender works on a copy. The original file never changes, and nothing is added to the project
until you press **Keep the repaired model** (`save_as`), which writes a new file.

It joins split points, removes crumbs, fills holes, turns faces outwards, adds missing normals, and
brings the pivot under the model. When there are too many triangles it makes a lighter shape, then
paints colour, roughness, metal and relief again on it. It stops before the shape moves by more than
1.5 % of its size: `budget_too_low` says so. `height` sets the size in metres and `collision: "convex"`
adds a simple collision shape. Look at the pictures before and after: they are the judge.

Blender is found from the editor setting **FileSystem › Import › Blender**, or in its usual folder.

Measured on three AI-made models with Blender 5.3 and an i5-12400F:

| Triangles before | After | Largest change of shape |
| ---: | ---: | ---: |
| 284,816 | 19,838 | 0.59 % |
| 280,038 | 7,957 | 1.27 % |
| 19,112 | 8,000 | 0.36 % |

Each took 6 to 38 seconds, depending on what else the PC was doing. Making a shape lighter can tear it: the
repair closes what it tears and counts what is left, 30 tiny holes in the first model, none in the others.

## Levels

The explorer uses the player's own collision shape, step by step, over the whole level: it walks, falls
and jumps, in 3D and in 2D. The speed and the jump are read from the script of the player.

| Finding | Meaning |
| --- | --- |
| `fall_out`, `jump_out` | the player can leave the level and fall for ever |
| `trap` | a place the player can enter but never leave |
| `unreachable` | an area the player can never touch |
| `walk_through` | a large object without collision |
| `floating`, `buried` | an object in the air or in the ground, unlike the others of its kind |
| `off_navmesh`, `no_navmesh` | a character that looks for its way, outside the navigation mesh or without any |
| `bad_start` | the player cannot leave its starting place |

The map shows the start in yellow, what is reached in green, what is not in red, falls in orange.

A generated level is explored in 8 worlds, or up to 100 with `worlds`. A problem then says in how many
of them it appears: `worlds: "3/6"`. When the level reads its seed from a property, give `seed_into`.

The explorer does not open doors, climb ladders, ride lifts or fight. Name the places behind them in
`starts`, or in `ignore`. When it says that a value was guessed, give `speed` or `jump_height`.

## Menus

The main scene and every full-screen interface are shown at four sizes, plus a phone and a tablet when the
project is made for them, in each language of the project, and once with longer texts.

It finds buttons outside of the screen, covered by something else or too small for a finger, texts that
are cut, overlap, are too small or stand out badly, missing letters, texts left out of the translation,
and menus that a gamepad cannot use. The sketch shows the worst screen, with the problems in red.

Some games build no menu when they run without a screen. The check then offers to try again with a real
window (`window: true`). It opens out of sight, but takes the keyboard for a few seconds. A size larger
than your screen may be refused: `skipped` lists them.

## Ready to publish?

All the checks of the project, two games of 10 s, then: keys and passwords left in the code, addresses of
your own computer, export presets, missing templates, files the game reads but the export leaves out, icon
and version, sensitive permissions, sounds and fonts without a licence, working files. A key is never
written in the report.

| Verdict | Meaning |
| --- | --- |
| `no_go` | at least one error |
| `go_with_reserves` | no error, but warnings to read |
| `go` | these checks found nothing |

`go` is not a promise: a person still has to play the game.

## Limits

- Windows and Linux only, like the Labo. Repairs need Blender.
- Nothing is drawn: colours of the 3D scene, shaders, lights and frame rates are not checked. The contrast
  of a text is computed from its colours, not from a picture. For the rest, the AI is told to
  [look at the running game](labo.md#limits).
- Models are read as Godot has imported them. A new file must be imported first.
- Paths built by the code while it runs cannot be checked.
- A very large level may not be explored entirely: `unfinished` says so.
- One check or experiment at a time.

Measured with Godot 4.8 and an i5-12400F: 1,702 models, all the code and the release checks of a real game
in 72 s.
