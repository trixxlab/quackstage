# The Labo

The Labo plays your game out of sight, several games at a time and much faster than real time. It
answers four questions:

| Button | Tool | Question |
| --- | --- | --- |
| **Look for crashes** | `lab_play` | Does the game hold? |
| **What broke it?** | `lab_find_cause` | Which change broke it, down to the lines? |
| **Domino effect** | `lab_compare` | What does a change really change, and in what order? |
| | `lab_try_variants` | Which of these settings or edits works best? |

It never writes to the project, and each hidden game gets an empty `user://` folder, so your saves are
neither read nor touched. It needs Windows or Linux.

Open it with **DCC Buddy → Open Director Studio**, tab **Labo**. The buttons play the main scene with a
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
nodes of a `group`. `"."` is the root of the scene and `/root/Name` an autoload.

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

## Guard

When it is on, the guard plays the game a few seconds after each burst of changes by the AI. If the game
breaks, it looks for the cause and opens the panel. The AI reads the same verdict with `lab_result`. It
is off by default, and gives way to any other experiment.

## How it works

Each game is a separate Godot started with `--headless --fixed-fps 60 --script`. The seed is set and the
other version of the project is laid over the files, as a resource pack, before the autoloads load.
Nothing is copied but the files that differ.

Measured on Windows with Godot 4.8 and an i5-12400F: four games of 30 s in 0.6 s on a small test game. On
a real 765 MB game, four games of 20 s in 10 s, and the guilty line among three separate changes in about
40 s and 13 games.

## Limits

- Nothing is drawn: images, shaders and frame rates are not checked.
- `randomize()`, the real clock, threads and the network make a game differ from one time to the next.
- Hidden games run the project's code. What the game does outside `user://` — a server, a file with a full
  path — it really does.
- Script errors need Godot 4.5 or newer. Before that, only crashes and rules are seen.
- An older version uses today's imported images, sounds and models. It cannot be played if its C# code
  differs, if it needs a `class_name` that is gone, or if a changed file was too large for a checkpoint.
- The cause is searched in the checkpoints of this project folder (the last 40), not in Git.
- One experiment at a time, 160 games at most.
