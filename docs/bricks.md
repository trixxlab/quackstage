# Bricks: feel, music and laughs, ready to use

A **brick** is a piece of game that works at once, in 2D and in 3D, in any kind of game. It is copied into
your project as ordinary scenes and scripts. It still works if you remove this addon, and there is no
licence to buy, no account and no server.

Open **Quackstage → Open Director Studio**, tab **Bricks**, and press **Add**. Or ask the AI: "make the hits
feel stronger", "compose a creepy music for the cave", "make it funny".

![The Bricks tab](images/bricks/panel.png)

| Brick | What you get | Name in scripts |
| --- | --- | --- |
| [Sensations](#sensations) | Hits, jumps, coins and buttons that are felt | `Feel` |
| [Living music](#living-music) | Music in layers that follows the danger | `Music` |
| [Characters that feel good](#characters) | A 2D and a 3D character, and a camera | scenes |
| [Party](#party) | 22 ways to change any game for a laugh, with votes | `Party` |
| [Clips to share](#clips) | F8 writes a vertical video of the last seconds | `Clips` |
| [Challenge of the day](#challenge) | The same draw for everybody, a result in emoji, trophies | `Challenge` |
| [Babble voices](#voices) | Characters who babble while their text appears | `Voices` |
| Playground | A small place to try all this | scenes |

Try everything in one minute: add **Playground**, **Sensations**, **Party** and **Clips**, then play
`res://bricks/playground/playground_3d.tscn`. F9 draws a surprise, F8 keeps a clip.

The settings of a brick are in the inspector of its scene, `res://bricks/<name>/<name>.tscn`. **Remove**
takes away the files that were added, and keeps those that you changed.

![Eight moments of the playground](images/bricks/playground.jpg)

## Sensations

```gdscript
Feel.play("hit", enemy)
```

One line gives a short stop, a shake, a squash, sparks, a sound with a different take each time, and the
rumble of the gamepad. Buttons, jumps and landings need no line at all.

- **Moments**: `hit`, `hurt`, `jump`, `land`, `dash`, `coin`, `gem`, `heal`, `power_up`, `shoot`, `slash`,
  `explosion`, `death`, `win`, `lose`, `boing`, `splat`, `fart`, `click`…
- **Looks**: `punchy`, `cartoon` (POW!), `soft` and `retro`, with `Feel.look`.
- Coins picked up in a row climb the scale.
- Shakes and flashes make some players ill. Put `Feel.strength` (0 to 2) and `Feel.flashes` in your options.

Separate pieces: `shake`, `freeze`, `slow`, `squash`, `say` and `burst`.

## Living music

Composing makes a loop in five layers: chords, melody, bass, drums and extra. The game brings them in with
the danger, and goes to another music on the beat.

```gdscript
Music.play("res://music/cave/cave.tres")
Music.intensity = 0.9   # 0 calm, 1 danger
Music.stinger("win")    # or lose, surprise
```

Without code: set `danger_group` to a group of enemies, and the music follows them.

| Style | | Style | |
| --- | --- | --- | --- |
| `cartoon` | xylophone and clarinet | `folk` | village dance |
| `kazoo` | a proud orchestra of kazoos | `space` | slow and wide |
| `cats` | a choir of cats | `mystery` | something is hidden |
| `arcade` | old consoles | `horror` | do not go there |
| `party` | everybody dances | `epic` | horns and drums |
| `chill` | relaxed | `boss` | fast and heavy |
| `tropical`, `western` | sun, or dust | `surprise` | drawn at random |

In the tab: choose a style, press **Another** until you like it, move **Calm – Danger** to hear the layers,
then **Keep**. The same number always gives the same music. A `.mid` file comes with it, to go on in any
music software. The notes are computed on your computer, without samples or a model: they belong to you.

`Music.on_beat()` says whether the player acts on the beat, and `Music.beat` is a signal: enough to make
a scenery that dances.

## Sounds

`make_sounds`, or the sound board of the tab, writes 55 sound effects: 21 for the game, 8 for menus and 26
silly ones, from the duck to the sad trombone. Each comes in several takes, so that a repeated sound does
not tire.

## Characters

Add `mover_2d.tscn` or `mover_3d.tscn` to a scene with a floor and play: keyboard and gamepad are ready.

- `jump_height` and `jump_time` replace gravity: "150 pixels in 0.36 seconds" is what you really want.
- `preset`: `tight`, `floaty`, `heavy` or `slippery`.
- A jump still counts just after an edge, or just before the floor. Corners do not stop the head.
- `jumps`, `wall_jump`, `dash_length`, and `from_above` for a game seen from the top.

## Party

F9 draws one of 22 surprises for 20 seconds, then puts everything back.

`big_heads`, `googly_eyes`, `party_hats`, `tiny`, `giant`, `jelly`, `dance`, `moon`, `slow_motion`, `turbo`,
`duck_rain`, `confetti`, `upside_down`, `mirror`, `dizzy`, `disco`, `silent_movie`, `pixels`, `old_tv`,
`chipmunk`, `deep_voice` and `documentary`, where a voice of wildlife films comments on the player.

- `every = 45` draws one every 45 seconds, `by_vote` lets the players choose with keys 1 to 3.
- `twitch_channel` lets viewers vote by typing 1, 2 or 3 in the chat. The game only reads the public chat,
  without an account, and only when you fill in this setting.
- `never` lists what you do not want. For players sensitive to light, put `disco` there.

## Clips

F8 writes the last 8 seconds: a vertical video, a caption, a slow replay of the best moment, and the name
of the game. The file goes to `user://clips`. **Nothing leaves the computer**: the player decides whether to
post it.

- Formats: animated WebP and AVI with sound, without any other program. MP4 while you develop, when ffmpeg
  is installed; a published game never starts a program it finds.
- `Clips.save("caption")` from a script, and `Clips.mark()` for the moment to replay.
- `shape`: `tall`, `wide` or `square`. A picture is taken 15 times a second, without stopping the game.

## Challenge

```gdscript
var luck := Challenge.random("level")        # the same for everybody today
Challenge.finish(score, [2, 1, 0, 3])        # 0 missed, 1 close, 2 good, 3 perfect
Challenge.copy()                             # the result, ready to paste
```

The result is a line of coloured squares that spoils nothing, and `card()` makes a picture of it. Thirteen
trophies reward silly things, such as doing nothing for a minute.

## Voices

```gdscript
Voices.bubble($Npc, "Hello! Have you seen my duck?")
```

The text appears letter by letter in a bubble that follows the character, and each name has its own voice.
`Voices.say(text, "Marcel", $Label)` writes in your own dialogue box. It babbles: there are no real words,
so nothing to translate or record.

## For the AI

The skill is `godot-bricks`: `list_bricks`, `add_brick`, `remove_brick`, `compose_music` and `make_sounds`.
It cannot hear: `compose_music` measures the loudness, the peaks and the join of the loop, and a person
decides whether it is good.

## Limits

- Made for Godot 4.8, and tested on Windows. Clips and votes were not tried on Linux, a phone or the web.
- Clips need a game that draws: `--headless` has no picture to keep.
- The music is composed by rules. It is meant for a game made quickly, not to replace a composer.
