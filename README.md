<p align="center"><img src="docs/assets/banner.svg" alt="Quackstage: a rubber duck in a bowler hat, alone on a stage. Stop waiting for Godot." width="860"></p>

<p align="center">
  <a href="https://github.com/trixxlab/quackstage/releases/latest"><img src="https://img.shields.io/github/v/release/trixxlab/quackstage?color=6B46E5" alt="Latest release"></a>
  <a href="https://github.com/trixxlab/quackstage/actions/workflows/ci.yml"><img src="https://github.com/trixxlab/quackstage/actions/workflows/ci.yml/badge.svg?branch=main" alt="Tests"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-FFD23E" alt="MIT licence"></a>
</p>

<p align="center"><b>English</b> · <a href="README.fr.md">Français</a> · <a href="https://trixxlab.github.io/quackstage/">Web site: hear the music, press the duck</a></p>

**Quackstage lets an AI assistant build your Godot game with you, and gives you the means to check its work.**
It connects Claude Code, Codex, Cursor or any other [MCP](https://modelcontextprotocol.io) client to the
Godot 4 editor. The AI gets 245 tools. You get a panel to approve, stop, test and go back, and ready-made
pieces that make a game feel good.

It works for any kind of game, in 2D and in 3D.

## What it does

### You stay in charge

Every action of the AI appears in the editor. Deleting, changing the project settings or running code waits
for your click. **Stop the AI** refuses everything it asks from then on, and checkpoints bring your files back to an earlier
moment.
[More about Director Studio](docs/director-studio.md)

![A request to delete a node waits for an answer: Refuse, Always allow this tool, or Allow](docs/images/studio/approvals.png)

### "What broke my game?"

The Labo plays your game out of sight, much faster than real time. It goes through the older versions, finds
the guilty lines, then checks that the game works without them. It can also compare two versions, or look for the
settings that make a level "won 60 % of the time". When the AI calls its work done, a receipt says what was really
played and looked at. [More about the Labo](docs/labo.md)

![The Labo shows the line that broke the game, coins += 3, and confirms that the project works without it](docs/images/studio/labo.png)

### It finds what fails in silence

A file that does not exist, a model with holes, a place where the player gets stuck, a button that nobody can
click: none of these gives an error message. The checks walk everywhere in your level with the player's own body,
try your menus on every screen, and say whether the game is ready to publish. [More about the checks](docs/checkup.md)

![The checks list an opening through which the player falls, a key out of reach, and a place without a way out](docs/images/studio/checks.png)

### Fun in one click

Eight bricks to drop into any game: hits that you feel, characters that jump well, music that follows the
danger, 55 sounds, 22 silly surprises that Twitch viewers can vote for, vertical clips ready to post, a daily
challenge and babbling voices. The music and the sounds are composed on your computer, kazoo orchestra included. The
bricks are ordinary scenes and scripts, and they stay if you remove Quackstage. [More about the bricks](docs/bricks.md)

![Eight moments of the playground brick](docs/images/bricks/playground.jpg)

## Install

You need [Godot 4](https://godotengine.org/download) (made for 4.8), [Python](https://www.python.org/downloads/)
3.9 or newer, and an AI assistant that speaks MCP.

1. Install Quackstage:

   ```bash
   python -m pip install https://github.com/trixxlab/quackstage/releases/download/v1.0.1/dcc_mcp_godot-1.0.1-py3-none-any.whl
   ```

2. Close Godot, then add Quackstage to your project. Add `--dry-run` to see the changes without making them.

   ```bash
   dcc-mcp-godot install path/to/your/project --dcc-path path/to/godot --yes
   ```

3. Start the server, leave it open, then open your project in Godot:

   ```bash
   dcc-mcp-godot serve
   ```

4. In Godot, choose **Quackstage → Configure MCP client…**, pick your assistant, copy the text into the file it
   names, and restart the assistant.

Then ask for something:

> *Look at my project and tell me what is broken.*
>
> *Make the hits feel stronger, and compose a creepy music for the cave.*
>
> *Can the player get stuck somewhere in this level?*

The commands are called `dcc-mcp-godot`, like the project that Quackstage comes from. If you already use that
project, step 2 becomes `dcc-mcp-godot upgrade`. The [installation guide](install.md) covers updates,
removal, installing by hand and problems.

## The 245 tools

The AI loads a group only when it needs it.

| Group | Tools |
| --- | ---: |
| Project, files, assets, resources | 26 |
| Scenes, nodes, scripts, C#, editor | 56 |
| Input and running game | 28 |
| Animation | 16 |
| 3D, physics, particles, navigation, audio, cameras | 43 |
| Tiles, interface, shaders | 23 |
| Visual effects | 5 |
| Batches, analysis, tests, speed, export | 29 |
| Labo, checks and bricks | 17 |
| Example of a 2D arena game | 2 |

## Good to know

- **Local.** Everything runs on your computer, and the server only accepts connections from it. Your assistant,
  however, sends what it reads to its own provider. The shared server library counts tool calls
  anonymously; set `DCC_MCP_DISABLE_TELEMETRY=1` to turn that off.
- **Not a sandbox.** Code that you allow can do anything you can do. Keep using version control.
- **Systems.** The panel and the bricks were made and tried on Windows with Godot 4.8. Their automatic tests also
  pass on Linux. The Labo and the checks do not run on macOS. Each page lists its limits.
- Repairing a 3D model needs [Blender](https://www.blender.org), and MP4 clips need ffmpeg. The rest needs nothing more.

## Learn more

[All the documentation](docs/README.md) · [Technical reference](docs/reference.md) ·
[What comes next](docs/feuille-de-route.md) (in French) · [Changes](CHANGELOG.md) ·
[Contribute](CONTRIBUTING.md) · [Report a security problem](SECURITY.md)

## Credits

Quackstage is a fork of [dcc-mcp-godot](https://github.com/dcc-mcp/dcc-mcp-godot) by loonghao and its
contributors. The connection with Godot, the installer and most of the tools come from there. Quackstage adds
Director Studio, the Labo, the checks and the bricks, and makes the tools more reliable.

Both are under the [MIT licence](LICENSE). Quackstage is not affiliated with the Godot Foundation or with the
DCC MCP project. The duck was drawn for Quackstage.
