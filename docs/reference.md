# Technical reference

How Quackstage talks to Godot, and the rules its tools follow. To start, read the [README](../README.md) and
[install.md](../install.md). Commands, folders and the server keep the name of the original project,
`dcc-mcp-godot`.

## Security

The bridge and MCP gateway bind to loopback only. A rotating token authenticates the
editor's bridge connection, shared through an owner-only local file; rotate or revoke it
with `dcc-mcp-godot rotate-token` / `revoke-token`. AI-facing write tools refuse to touch
`project.godot`, `override.cfg`, or `.godot/`. Addon installs carry a SHA-256 manifest that
the in-editor `verify_addon_integrity` capability checks; run `dcc-mcp-godot verify-addon`
from the command line as well. See [SECURITY.md](../SECURITY.md) for the disclosure process.

## Agent workflow

AI agents use `dccmcp` for discovery and calls; the default local profile may
call an instance directly, while gateway routing is available. IDE users may
continue to use the MCP endpoint. Prefer typed skills and tools over raw scripts.

### Install or update the CLI

`dccmcp` is the standard control path for every shell-capable agent. The
`dcc-mcp-cli` executable remains a compatibility alias for existing automation.
Install the official standalone release from the
[CLI repository](https://github.com/dcc-mcp/dcc-mcp-cli#install). If `dccmcp`
is missing, ask the user before running one of the official installers:

```bash
# Linux/macOS
curl -fL https://raw.githubusercontent.com/dcc-mcp/dcc-mcp-cli/main/scripts/install-cli.sh -o install-cli.sh
sh ./install-cli.sh

# Windows PowerShell
Invoke-WebRequest https://raw.githubusercontent.com/dcc-mcp/dcc-mcp-cli/main/scripts/install-cli.ps1 -OutFile .\install-cli.ps1
& .\install-cli.ps1
```

Keep an official build current through the release manifest:

```bash
dccmcp update check
dccmcp update
```

`update` downloads and stages the latest CLI for the next launch. It does not
update a running `dcc-mcp-server`; update that server in its own environment.

```bash
dccmcp dcc-types
dccmcp list
dccmcp search --query "<task>" --dcc-type godot
# Follow the returned next_step to load a skill or describe a tool.
dccmcp call <tool-slug> --json '{"key":"value"}'
```

`dcc-types` reports release-catalog support; `list` reports live sessions. If a
search returns a `next_step`, follow it to load a skill, describe the tool, or
call it as directed. For post-task improvement, route task calls with
`--require-gateway --agent-session-id <task-id>`, then query
`dccmcp stats --range 24h --session-id <task-id>`. Direct local MCP calls are
not included in gateway statistics. Pass the bounded evidence to the
`review_skill_improvement` prompt from `dcc-mcp-skills-creator`.

For release packaging, load `godot-build-optimization` after choosing the
target export preset. It scans the project, generates a version-aware
`custom.py` and optional `.gdbuild` profile in a staging directory, and records
artifact sizes and SHA-256 digests. Generated disable flags remain hypotheses
until the packaged build is launched and smoke-tested.

## Ports and fallback install

Each adapter instance uses an OS-assigned MCP port and registers it for CLI discovery.
Connect through the stable gateway at `http://127.0.0.1:9765/mcp`; set
`DCC_MCP_GODOT_PORT` only when a fixed direct endpoint is required. The plugin connects
to the loopback bridge at `ws://127.0.0.1:3847`; override the bridge port with
`DCC_MCP_GODOT_BRIDGE_PORT` before starting both processes.

For hosts where the lifecycle installer cannot run, the legacy install-only
alias remains as a host-side fallback:

```bash
dcc-mcp-godot-install /path/to/project
```

When using only that legacy alias, enable **Quackstage** under
**Project Settings > Plugins**. The compatible `dcc-mcp-godot` form also serves:

```bash
dcc-mcp-godot
```

## Using skills

1. Search skills for the required domain, such as `Godot animation`, `Godot runtime`, or
   `Godot TileMap`.
2. Load only the returned domain skill. Tools remain deferred until their skill is loaded.
3. Inspect the project or scene before mutating it, then save and validate the result.
4. Load `godot-runtime`, `godot-input`, or `godot-testing-qa` after starting the game when
   live inspection, input simulation, or QA assertions are required.

Load `godot-testing-qa` and call `test_run` to discover and run your project's own
`res://tests/test_*.gd` GDScript suites in the editor and receive structured pass/fail
results. See the [GDScript test-suite API](test-suite-api.md) for the base class,
assertions, lifecycle hooks, result shape, and a worked example.

The original `godot-project`, `godot-scene`, and `godot-roguelike` skills remain available.

## Capability skills

The adapter groups 246 fine-grained tools into 40 independently loadable domains:

| Domains | Tools |
| --- | ---: |
| Project, project management, files, assets, resource | 26 |
| Scene, scene management, node, script, C#, editor | 57 |
| Input and runtime | 28 |
| Animation, presets and AnimationTree | 16 |
| 3D scene, CSG, GridMap, physics, particles, navigation, audio, cameras | 43 |
| TileMap, Theme/UI, shader, visual shader | 23 |
| VFX | 5 |
| Batch/refactor, analysis, testing/QA, profiling, export | 29 |
| Labo: hidden games, cause of a bug, comparison, variants, tuning | 8 |
| Checkup: code, models, levels, menus, release, model repair | 4 |
| Bricks: game feel, characters, music, sounds, party, clips | 5 |
| Roguelike | 2 |

Runtime tools use the official `EditorDebuggerPlugin` and `EngineDebugger` channel, so input
events and game-node operations run in the game process rather than the editor process. Enabling
the plugin registers the bundled runtime peer as an autoload; disabling it removes the autoload.

Scene edits use Godot's undo manager and file operations are restricted to `res://` with size and
extension checks. `execute_editor_script` only calls a method on an existing `@tool` project
script. The compatibility tool execute_game_script is not an allowlist: it is a broad public-method
call on an existing runtime node. It must not be used for playtest or RL control, and neither broad
tool accepts raw source for immediate evaluation.

Load `godot-shader` to create a complete animated 3D fire with `create_fire_vfx`.
It combines a subdivided cylinder, two procedural noise textures, a color gradient,
vertex motion, and dissolve. Shader parameters accept checked scalar, vector, color,
and project texture values. See [Shader VFX](../src/dcc_mcp_godot/skills/godot-shader/references/shader-vfx.md)
for the executable reference, or start with the independent
[Shader usage manual](shader-manual.md).

Load `godot-vfx` for billowing particle fire, sparks, lighting, and animated spellcasting.
`create_dynamic_fire_vfx` builds an editable particle effect; `create_spell_projectile`
adds travel, impact, and cleanup; `create_spellcasting_demo` installs a portable scene
with an articulated mage and an animation-keyed release event. It also accepts an
imported skinned mage with a `Cast` animation and a `RightCastSocket` bone.
See [Spell VFX](../src/dcc_mcp_godot/skills/godot-vfx/references/spell-vfx.md)
for reusable recipes, the Hyper3D asset workflow, texture sourcing, and renderer checks.

For reuse across games, `install_combat_vfx_library` installs native scene presets
for melee slashes, impact rings, magic-circle auras, fire projectiles, mesh fire,
and particle fire. The
installed scenes have relative dependencies and run without the adapter.
`create_combat_vfx` places an adjustable effect in the current scene. The shared
play/stop/finished lifecycle supports one-shot cleanup and persistent attached
auras. See [Combat VFX](../src/dcc_mcp_godot/skills/godot-vfx/references/combat-vfx.md)
and [Gameplay integration](../src/dcc_mcp_godot/skills/godot-vfx/references/combat-integration.md)
for animation events, combat ownership, and a reusable acceptance checklist.

For bounded playtest control, use `execute_typed_action`. It accepts only the strict
`input_action` and exact script-digest-bound `set_property` variants declared in the fixed
`res://.dcc-mcp/playtest-actions.v1.json` project manifest. Calls bind the project, session,
process-unique redacted runtime ID, authority, manifest ID, and manifest SHA-256; replacement,
identity drift, reparse points, extra fields, exhausted budgets, and rate limits fail closed.
The host verifies the exact setter effect and script digest on both sides of mutation. Rejected or
cancelled actions do not consume authority; a cancelled or orphaned claimed mutation is rolled
back before its reservation expires. The editor forwards a typed mutation only after an exact
request-digest authorization handshake; a timeout that wins before authorization leaves a
terminal fence, so a delayed WebSocket commit is rejected before reaching the runtime.
Read [Typed playtest actions](playtest-actions.md) before enabling this path. This foundation
does not provide episodes, rewards, trajectories, NPC control, an RL trainer, or another recorder.

### Errors, waiting and real input

With Godot 4.5+, `get_editor_errors` returns what Godot logged in the editor and in the running game:
message, file, line and call stack. Pass `next_since` back as `since` to read only what is new. When
a script error stops the game in the debugger, the calls that were waiting for it fail at once with
that error. The stopped game can still be inspected.

Property writes convert JSON to the property type and read the result back. A value that does not fit
is refused, and a value the node changed or rejected comes with a `warning`.

`simulate_sequence` holds each event until the game has seen it; `delay_ms` or `delay_frames` on an
event waits before sending it. `wait_for_node` waits up to `timeout_ms`. `click_button_by_text` searches
the whole scene for the caption a player reads: the button's own text or its Label children, translated
or not. It uses the real pointer, so a covered button is an error that names what covers it.

### Main-thread work budgets

`get_game_scene_tree`, `get_game_node_properties`, and `find_ui_elements` accept opaque `cursor`
values returned as `next_cursor`. Their `max_nodes` or `max_properties` limits are clamped to 128,
and the default page is 64 items. Each read reports its measured `elapsed_ms`, requested/clamped
`budget_ms` (1–50, default 40), and `budget_exceeded`. When the budget is exhausted the response
is an incomplete page; continue with the returned cursor and never infer a complete snapshot. Do
not construct or retain a second host-side job. `find_ui_elements` may read more nodes than `max_nodes`: it goes on
until it finds a control or spends its budget. Legacy calls without a cursor still return the
original top-level fields, plus the first bounded page and continuation metadata.

`get_game_screenshot` reads the viewport and copies its RGB8/RGBA8 bytes on the Godot runtime
thread. The existing adapter execution thread then encodes and atomically replaces the requested
PNG; `include_base64=true` also encodes that PNG there. No Godot `Image` resource crosses threads.

`get_editor_screenshot` and `capture_frames` use the same immutable raw-pixel handoff; PNG encoding
is never performed on the editor or game thread. `capture_frames` may return fewer frames than
requested when its budget is exhausted; resume with `start_index=next_index`.

### Unattended scene rendering

`render_scene_preview` renders a `.tscn`/`.scn` offscreen and returns `{path, width, height,
bytes}` plus `rendering_method` and `unique_colors`, so a caller can check which backend produced
the frame and that it carries real shading. Both are diagnostics, not proof: they rule out a blank
frame or a foreign backend, not a frame that renders the wrong scene.

The host must be **windowed**. Under `--headless` Godot degrades to `rendering/dummy`, where an
offscreen `SubViewport` reads back nothing; the tool refuses instead of returning a blank PNG that
looks like success. To run without a visible window, launch the host through the unattended
launcher, which starts a windowed editor and, on Windows, places the whole process on a private
desktop so nothing appears on the interactive desktop:

```bash
dcc-mcp-godot unattended --godot /path/to/godot --project /path/to/project --timeout 300 --json
```

Off Windows the launcher reports `mode=plain`: the host still renders, but its window is part of
the current desktop. Ask for a `rendering_method` that is not the one actually active and the tool
errors instead of silently rendering on another backend — cross-renderer frames differ enough to
invalidate any comparison baseline. Never hide the host by minimizing: under `gl_compatibility` a
minimized window reports success while rendering an entirely black frame.

Pixels are staged raw by the host and encoded by the adapter, so the PNG encode stays off the
Godot thread.

Support is per platform, and every row is either measured or explicitly not measured:
windowed, hidden-window and private-desktop runs are measured on Windows; the Xvfb lane is
measured on Linux; macOS has no host and is unmeasured; a host with no logon session is
unmeasured everywhere. "Unattended" never means headless — see the full matrix, the acceptance
tiers and the measured noise floors in [Scene previews](scene-preview.md).

`execute_editor_script` accepts `budget_ms` from 1 to 50 and reports `elapsed_ms` plus
`budget_exceeded`; this is an observational contract and cannot preempt GDScript. With
`chunked=true`, the existing method must return `{done: bool, next_cursor?: value}`. An incomplete
chunk returns a machine-executable `next_step` that calls the same path and method with the next
cursor. The adapter does not add a script executor, timer, thread, or job registry.

## Sizes of messages

Bridge requests and responses have a finite UTF-8 wire budget, distinct from
source-file size limits. See [Bridge capacity and recovery](bridge-capacity.md)
for legacy-addon behavior, structured size errors and the focused live test.

## Tests on a real Godot

CI resolves the official `godotengine/godot` latest stable GitHub release and downloads the Linux
editor (reusing the existing cache when present). It starts the packaged MCP server and EditorPlugin, sends real JSON-RPC `load_skill`,
paginated `tools/list`, `tools/call`, and `jobs_get_status` requests, creates and edits a scene,
starts the game, verifies the runtime scene tree, then runs the generated gameplay simulation and
requires `ROGUELIKE_SMOKE_OK`.

Run the same smoke locally:

```bash
python tools/download_latest_godot.py --output .godot-bin
python tests/live_godot_smoke.py --godot /path/to/Godot
```

## GDScript debug snapshot (CLI)

Use a dedicated local Godot editor and a running debug game. Pick a line that will run again.
Check the editor's DAP port (default 6006). For a temporary test scene, put this in main.gd:

```gdscript
extends Node
func _process(_delta):
    var score = 7
    score += 1
    if score != 8:
        get_tree().quit()
```

Attach the script to the root node, run the scene, then from the project directory run:

```sh
dcc-mcp-godot debug-snapshot main.gd 4 --replace-breakpoints --step-over
```

**Use a disposable session.** The required flag authorizes replacing and then clearing that
file's breakpoints. Existing breakpoints are not restored. Godot may also clear editor
breakpoints on DAP connection depending on its synchronization settings. Use a separate port
(`--port`) for each editor. The command connects only to IPv4 loopback and cannot authenticate
the editor. It runs outside Director Studio approvals.

The JSON output includes the call stack and top-frame locals (which may contain private data).
With the optional step, expect score "7" and then "8" under after_step.locals.
The command requests resume after inspecting its stop. An unrelated stop is left for the
developer. On error or interrupted cleanup, check the debugger and breakpoints manually.
Use --timeout 1 through 300 to limit each wait for a stop in seconds (default 20).
Tested with Godot 4.8 on Linux. This command does not start the game or register MCP tools.

### MCP and Director Studio

In a dedicated editor process set the environment variable `QUACKSTAGE_DAP_PORT=16228`
and launch Godot with `--editor --dap-port 16228` on an unused local port. Ensure only this
editor owns that port. The environment value enables the adapter. Godot does not authenticate
the process on the other end. Never point it at a shared editor.
Start the game, load `godot-editor` and call `debug_snapshot` with
`{"path":"res://main.gd","line":4,"replace_breakpoints":true,"step_over":true}`.
Director Studio displays the authorization request as risky. Approval covers access to locals
and breakpoint replacement. In free mode the owner opts in through the environment alone.
The activity entry records authorization, while the tool result contains the actual snapshot.
Stop blocks new requests. An already authorized DAP operation can still finish.

For several stops in one approved MCP call, omit `step_over` and use, for example,
`"steps":["next","stepIn","stepOut"]`. Choose a starting line just before a function call.
The top-level snapshot describes the original stop. Each entry in `steps` contains the stack
and top-frame locals after that action. `after_step` repeats the last entry for compatibility.
MCP accepts 1–5 actions and stops starting new steps after a 30-second budget. The CLI
accepts up to 20 actions via `--steps`. On Godot 4.8 a direct DAP stepOut request timed out
during testing, so both clients use up to 20 next operations until the call stack shrinks.
This executes game code. A stop in another thread or on an unrelated breakpoint interrupts
the trace for manual inspection. An outermost return or an exhausted line budget is an error.

### Repeatable scene measurements

Use `dcc-mcp-godot benchmark --project . --scene res://main.tscn --out measurements --repeat 3`
on an imported, deterministic scene with a fixed camera. Each of 2–10 fresh launches saves
its own samples, log, frame and report in run-01, run-02, etc. With one launch (default)
the original output layout is preserved. Specify a new output directory on every invocation.

The first frame captured after measurement becomes the reference for the remaining runs.
With `--baseline ref.png` every run uses that image. `--max-diff` limits the mean absolute
RGB difference normalized to [0,1] (default 0.01). Use `--max-p95-ms` and `--min-fps` to
limit per-run frame time and rate. `--max-spread-pct` limits 100 × (highest FPS − lowest
FPS) / median FPS across the launches. Spread and p95 gates are opt-in. The summary rejects
a change of renderer, adapter, engine version or resolution. Exit codes are 0 for passing all
requested checks, 1 for a missed threshold and 2 for an invalid measurement.

From a checkout with the dependencies installed, run the bundled 960 × 540 sample in a
temporary Godot project with `python tools/probe_render_stability.py --godot godot --out sample`.
Use a graphical session. The renderer defaults to gl_compatibility, with forward_plus and
mobile selectable using `--renderer`. Check the adapter in each report before comparing PCs.

### Validate incremental test selection

From the checkout with the development dependencies installed, run each probe with an
absolute path to the Godot editor. Each command downloads its pinned addon from GitHub,
creates a disposable Git repository and runs Godot twice.

```sh
python tests/probe_incremental.py --godot /path/to/godot --framework gut
python tests/probe_incremental.py --godot /path/to/godot --framework gdunit4
```

A mapped change selects a single passing suite. Adding a file without a mapping then
triggers the full suite, which must report exactly one deliberately broken assertion.
The probe succeeds only if both results and exit codes match.
