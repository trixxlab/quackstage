---
template: home.html
title: "Quackstage · Stop waiting for Godot"
description: "An AI builds your Godot game with you, and you have the means to check its work: approvals, checkpoints, hidden playtests, checks, living music."
hide: [navigation, toc]
home:
  motto: "Stop waiting for Godot."
  line: assets/line-en.svg
  line_width: 1244
  line_height: 416
  duck: "The duck of Quackstage. Press it."
  quack: "Quack!"
  pitch: "Quackstage lets an AI assistant build your Godot game with you, and gives you the means to check its work."
  install: "Install Quackstage"
  source: "See the code on GitHub"
  small: "Free, under the MIT licence. For Godot 4, in 2D and in 3D, whatever the kind of game."
  layers: "Layers of the music"
  lamps: ["Chords", "Melody", "Bass", "Drums", "Extra"]
  play: "Listen"
  stop: "Stop"
  wait: "Tuning up…"
  error: "No sound. Try again"
  style: "Style of the music"
  musics:
    - { id: kazoo, name: "Kazoos" }
    - { id: horror, name: "Horror" }
    - { id: epic, name: "Epic" }
  calm: "Calm"
  danger: "Danger"
  slider: "Danger in the game"
  music: "Music composed by Quackstage, without samples. In your game, the danger brings the layers in by itself."
  acts:
    - number: "Act I"
      title: "You stay in charge"
      text: "Every action of the AI appears in the editor. Deleting, changing the project settings or running code waits for your click. One button stops the AI, and checkpoints bring your files back to an earlier moment."
      link: "Read about Director Studio"
      page: director-studio/
      image: images/studio/approvals.png
      alt: "A request to delete a node waits for an answer: Refuse, Always allow this tool, or Allow"
      width: 1346
      height: 316
      kind: q-frame
    - number: "Act II"
      title: "“What broke my game?”"
      text: "The Labo plays your game out of sight, much faster than real time. It goes through the older versions, finds the guilty lines, then checks that the game works without them. It can also look for the settings that make a level “won 60 % of the time”."
      link: "Read about the Labo"
      page: labo/
      image: images/studio/labo.png
      alt: "The Labo shows the line that broke the game, coins += 3, and confirms that the project works without it"
      width: 1346
      height: 280
      kind: q-frame
    - number: "Act III"
      title: "It finds what fails in silence"
      text: "A file that does not exist, a model with holes, a place where the player gets stuck, a button that nobody can click: none of these gives an error message. The checks walk everywhere in your level with the player's own body and try your menus on every screen."
      link: "Read about the checks"
      page: checkup/
      image: images/studio/checks.png
      alt: "The checks list an opening through which the player falls, a key out of reach, and a place without a way out"
      width: 1346
      height: 290
      kind: q-frame
    - number: "Act IV"
      title: "Fun in one click"
      text: "Eight bricks to drop into any game: hits that you feel, characters that jump well, music that follows the danger, 55 sounds, 22 silly surprises that Twitch viewers can vote for, vertical clips ready to post, a daily challenge and babbling voices. They stay if you remove Quackstage."
      link: "Read about the bricks"
      page: bricks/
      image: images/bricks/playground.jpg
      alt: "Eight moments of the playground: BOOM, confetti, googly eyes, a rain of ducks, disco, a silent film, a wildlife documentary, a vote"
      width: 1152
      height: 1296
      kind: q-poster
      board: "Twelve of the 55 sounds. Go on."
  sounds:
    - { id: quack, name: "Quack" }
    - { id: sad_trombone, name: "Sad trombone" }
    - { id: air_horn, name: "Air horn" }
    - { id: boing, name: "Boing" }
    - { id: fart, name: "Fart" }
    - { id: ta_da, name: "Ta-da!" }
    - { id: uh_oh, name: "Uh-oh" }
    - { id: honk, name: "Honk" }
    - { id: drum_joke, name: "Ba dum tss" }
    - { id: laugh, name: "Laugh" }
    - { id: splat, name: "Splat" }
    - { id: coin, name: "Coin" }
  script:
    title: "You talk, it works, you check"
    lines:
      - { who: "You", says: "Can the player get stuck somewhere in this level?" }
      - { who: "The AI", stage: "(explores the level with the player's own body)", says: "Yes. There is a pit 1.8 m wide that you can enter but never leave, an opening 2.1 m wide over the void, and the key is out of reach." }
      - { who: "You", says: "Close the opening and add a way out of the pit. Leave the key to me." }
      - { who: "The AI", stage: "(changes the scene; a checkpoint was made before)", says: "Done. I walked everywhere again: only the key is left." }
    note: "An example. The three problems are those of the picture in Act III."
  finale:
    title: "Curtain up"
    text: "You need Godot 4, Python 3.9 or newer, and an AI assistant that speaks MCP: Claude Code, Codex, Cursor or another. The first step is one line:"
    button: "The next three steps"
    games: "What it can do for my kind of game"
---

```bash
{install}
```
