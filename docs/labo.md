# The Labo

The Labo plays your game out of sight, several games at a time and much faster than real time. It
answers five questions:

| Button | Tool | Question |
| --- | --- | --- |
| **Look for crashes** | `lab_play` | Does the game hold? |
| **What broke it?** | `lab_find_cause` | Which change broke it, down to the lines? |
| **Domino effect** | `lab_compare` | What does a change really change, and in what order? |
| | `lab_try_variants` | Which of these settings or edits works best? |
| | `lab_tune` | Which values bring the game to my goal? |

It also runs the [checks](checkup.md) of code, models, levels, menus and releases.

It never writes to the project, and each hidden game gets an empty `user://` folder, so your saves are
neither read nor touched. It needs Windows or Linux.

Open it with **Quackstage → Open Director Studio**, tab **Labo**. The buttons play the main scene with a
bot. The AI can do more: its tools are in the `godot-lab` skill.

## A scenario

| Argument | Meaning |
| --- | --- |
| `scene`, `seconds` | what to play and for how long, in game time (20 s, or 10 s for a comparison) |
| `games` or `seeds` | how many games, or which seeds. The same seed gives the same game |
| `events` | inputs at a `time` or `frame`. Without them, a bot presses the project's input actions |
| `set` | node properties changed when the scene starts |
| `expect` | rules: `{"node": "Player", "property": "health", "op": ">=", "value": 0}` |
| `measure` | values to report: `{"score": {"node": "Hud", "property": "score", "how": "max"}}` |

A game fails when a script error happens, when it crashes, freezes or closes itself, or when a rule is
broken. A rule holds `always` (from `after` seconds), `once` or at the `end`. A rule can also count the
nodes of a `group`. `"."` is the root of the scene and `/root/Name` an autoload. A `property` may go
deeper, through objects, dictionaries and lists: `position:x`, `state:rides:0:price`. When `set` names a
place that the game has not built yet, it is changed as soon as it exists, within 3 s of play.

A failure comes with its message, file, line and stack, and with the fewest inputs that still cause it.

## What broke it?

1. The game is played until it fails, then twice more to check that the failure is stable.
2. Useless inputs are removed.
3. The checkpoints are played, several at a time, to find the last one that holds and the first that
   fails.
4. The changes between those two are split into files, then into separate groups of lines, and removed
   as long as the game still fails the same way.
5. The guilty lines alone are taken out of today's project. If it then holds, the answer is
   `confirmed`.

| Verdict | Meaning |
| --- | --- |
| `found` | `broken_by` lists the guilty lines, `last_good` and `first_bad` the checkpoints around them |
| `not_failing` | this scenario does not show the bug: add a rule, inputs or seeds |
| `always_failing` | it already failed in the oldest checkpoint |
| `unknown_origin` | no older checkpoint could be played without the failure |
| `unstable` | the same inputs do not always fail |

## Domino effect

The older version is played once and every value of every node is written down, frame by frame. Then it
is played again, next to the present version. A value that already differs between two games of the same
version is left out. What is left is the change itself (first frame), then what follows from it, in order.
Objects and dictionaries held by nodes are followed too, up to four levels deep.

## Tuning

`lab_tune` takes one to four numbers with their bounds, and a goal:

```json
{
  "scene": "res://duel.tscn", "seconds": 30, "games": 10,
  "tune": [{"node": "Boss", "property": "health", "min": 50, "max": 500}],
  "expect": [{"node": "Hero", "property": "won", "value": true, "when": "end"}],
  "goal": {"pass_rate": 0.6}
}
```

The goal is a share of games that keep the rules (`pass_rate`), a value for a measure
(`{"measure": "length", "value": 90}`), or the best of a measure (`{"measure": "gold", "best": "max"}`).

Every try plays the same seeds, so two tries differ by their settings only. The search spreads over the
whole range, then closes in on the best try. At the end, each setting is moved alone from one end to the
other, and the best values are played again on other seeds.

| Answer | Meaning |
| --- | --- |
| `reached` | the goal is reached, within `within` |
| `closest` | it is not, after this many tries |
| `no_effect` | none of these settings changes the result |
| `idle_settings` | the settings that change nothing here |
| `on_other_games`, `unsure` | what the same values give on other seeds, and whether they disagree |

Nothing is written to the project. A share of games needs many games: with 10 of them, one game is
already 10 %. A bot, or fixed inputs, is not a player: the figures are a starting point.

## Guard

When it is on, the guard plays the game a few seconds after each burst of changes by the AI. If the game
breaks, it looks for the cause and opens the panel. If the game holds, it looks for new errors in the
code that would break it later (see [Checks](checkup.md)). The AI reads the same verdict with `lab_result`. It
is off by default, and gives way to any other experiment.

## The receipt

Before it says that its work is done, the AI is told to ask for `work_receipt`. The answer has two lines: what was
played out of sight, and what was looked at in the running game.

> Played out of sight: 4 games of res://main.tscn, 20 s of play in all. Nothing broke.
> 2 pictures of the running game, the last one at 18:48:05 in res://.dcc-mcp/game.png. The game ran for 2.7 s and
> logged no error.

A run or a picture only counts for the files it was made with. If one of them has changed since, whoever changed it, the
line says "Not played" or "Not looked at" and names the files. A picture counts from the moment the game was started: a
game that was already running does not show a later change. Notes (`.md`) do not count as a change.

| Field | Meaning |
| --- | --- |
| `proof` | `played_and_pictured`, `played`, `pictured` or `none` |
| `played` | games of `lab_play` and of the guard: how many, failures, seconds, scenes, and what they caught |
| `pictures` | how many, the last one, how long the game ran, and the errors it logged |
| `one_color` | the last picture is a single color: there is nothing to see in it |
| `changed_since` | the files that changed since the last run or the last picture |
| `checks` | the [checks](checkup.md) made on this version |

A good run does not hide a bad one: both stay on the receipt until the project changes. You see it too, in the activity
of [Director Studio](director-studio.md).

Measured on a project of 5,000 files with an i5-12400F: about 1 s, without slowing the editor down. The first time, files
that were never opened before can take longer.

## How it works

Each game is a separate Godot started with `--headless --fixed-fps 60 --script`. The seed is set and the
other version of the project is laid over the files, as a resource pack, before the autoloads load.
Nothing is copied but the files that differ.

Measured on Windows with Godot 4.8 and an i5-12400F: four games of 30 s in 0.6 s on a small test game. On
a real 765 MB game, four games of 20 s in 10 s, and the guilty line among three separate changes in about
40 s and 13 games.

## Limits

- Nothing is drawn: images, shaders and frame rates are not checked. A green result means that the game ran, not
  that it looks right. The AI is told to open a picture of the running game before it says that a visible change
  works. This is an instruction, not a guarantee: ask it for the picture, or for the receipt.
- The receipt knows that a picture was taken, not that the AI opened it. It cannot stop the AI from saying "done"
  either. Only the last 20 summaries survive closing the editor.
- `randomize()`, the real clock, threads and the network make a game differ from one time to the next.
- Hidden games run the project's code. What the game does outside `user://` — a server, a file with a full
  path — it really does.
- Script errors need Godot 4.5 or newer. Before that, only crashes and rules are seen.
- An older version uses today's imported images, sounds and models. It cannot be played if its C# code
  differs, if it needs a `class_name` that is gone, or if a changed file was too large for a checkpoint.
- The cause is searched in the checkpoints of this project folder (the last 40), not in Git.
- One experiment at a time, 160 games at most, or 400 for `lab_tune`.

## Visual evidence

Call `work_receipt` with `{"require_visual":true}` for a visible change. The adapter returns
`visual_gate_blocked` unless current hidden games passed, the newest eligible capture is
nonuniform and matches its runtime pixel hash, and no recorded runtime or check errors remain.
The check covers the last image, up to 16 megapixels and 64 MiB. It cannot judge art direction,
prove that a person or agent looked, or require checks you never ran. Review the PNG separately.
A normal receipt still reports all blockers under `visual_gate`.

Director Studio → Receipts lists the last 20 summaries in
`.godot/dcc_mcp_godot/receipts.json`. Check `history_saved` for write failures.
`previous_receipt` is history only. Re-run the game and capture again after restarting.

## Find a Git regression from the CLI

In a trusted Git repository with project.godot at its root, run
`dcc-mcp-godot regression --project . --good HEAD~10 --bad HEAD --probe check.gd --workers 2`.
Use a fixed SceneTree script that prints exactly one QS_PASS or QS_FAIL line then calls quit(0).
The tool tests both ends, bisects the first-parent chain and repeats both neighboring commits.
It assumes a single transition within 4096 commits. A timeout, broken import, missing marker
or inconsistent result gives no verdict. Exit 0 means a boundary was found. Read the JSON runs.
Each check clones the committed project to a temporary directory, imports it and runs the same
probe. Allow disk space for one copy by default or two with parallel endpoints. Dirty changes
are excluded. No submodule initialization. Use only trusted revisions and scripts, which run
under your account. The separate directories do not sandbox access to files or networks.

Example probe for a scene that must have a Player child:

```gdscript
extends SceneTree
func _init() -> void:
    var scene = load("res://main.tscn").instantiate()
    print("QS_PASS" if scene.has_node("Player") else "QS_FAIL")
    scene.free()
    quit(0)
```
