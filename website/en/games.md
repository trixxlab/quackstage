# By kind of game

Quackstage does not contain a game to copy. It has tools and [bricks](bricks.md) that the AI puts together for yours.
For each kind of game, this page says what helps today, and what the AI still has to write itself.

## Platformer, 2D or 3D

> *Make a platform level that starts easy, and check that every platform can be reached.*

- **Today**: the 2D and 3D characters, whose jump is a height and a time; the camera; hits, jumps and coins that you
  feel. The [explorer](checkup.md#levels) jumps everywhere with your character's real jump and says what is out of
  reach. Tiles and grid maps have their own tools.
- **Still to write**: swimming, climbing, enemies.

## Arena and rogue-lite

> *Balance the boss so that a careful player wins 60 % of the fights.*

- **Today**: a small 2D arena game to start from, game feel, and [`lab_tune`](labo.md#tuning), which plays hundreds of
  fights to find the settings. Generated dungeons are explored in several worlds.
- **Still to write**: weapons, upgrades, progress kept between two games.

## Exploration and adventure in 3D

> *Can the player get stuck somewhere in this level?*

- **Today**: the 3D character, lights, navigation, the check of AI-made models and their repair, characters who babble in
  speech bubbles, and holes in the ground found before your players do.
- **Still to write**: terrain, inventory, quests.

## Horror

> *Compose a creepy music for the cellar, and bring it closer with the monster.*

- **Today**: the `horror` and `mystery` styles, a music that rises when an enemy comes near, post-processing and
  lights.
- **Still to write**: how the monster hunts, beyond finding its way.

## Puzzle and story

> *Try all my menus on a phone, in French and in German.*

- **Today**: the check of [menus](checkup.md#menus) on every screen and in every language, voices that babble, themes for
  the interface, and a daily challenge that is the same for everybody.
- **Still to write**: branching dialogues, saves.

## Party games and streams

> *Every 45 seconds, let my Twitch viewers choose what happens to me.*

- **Today**: 22 surprises, votes with the keyboard or the Twitch chat, vertical clips with F8, trophies for silly things.
- **Still to write**: several players on the same screen, or online.

## Tower defence, management and strategy

> *Compare the two versions of my economy and show me what changes first.*

- **Today**: tiles, navigation, [comparison of two versions](labo.md#domino-effect), and tuning by playing many games.
- **Still to write**: building on a grid, large groups of units, fog of war, selection. This is where the AI works most
  by itself.

## Worlds of cubes, space, racing

- **Today**: the general tools, the checks and the bricks. Nothing made for these games.
- **Still to write**: chunks and digging, great distances, vehicles.

What is planned is in the [roadmap](fr/feuille-de-route/), in French. A missing piece that you would like first? [Say
so](https://github.com/trixxlab/quackstage/issues).
