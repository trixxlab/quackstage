# Install Quackstage

<img align="right" src="docs/assets/icon.svg" width="72" height="72" alt="">

The short way is in the [README](README.md#install). This page has every detail, for people and for AI
assistants. The commands are called `dcc-mcp-godot`, like the original project. `pip install dcc-mcp-godot`
would install that project, not Quackstage: use the address below. The two replace each other, so keep one of
them per Python environment.

## Requirements

- Windows 10/11, macOS 12+, or a current Linux distribution.
- Godot 4.0 or newer. The adapter does not download or cache Godot; install it
  from the official Godot distribution or your operating-system package manager.
- Python 3.9 or newer and `dcc-mcp-core` 0.22.2 or newer.
- A Godot project containing `project.godot`.

The Python interpreter runs the adapter outside Godot. The bundled GDScript
EditorPlugin is installed into one project and all Godot API calls remain on the
editor main thread.

## Supported host locations

Automatic discovery checks `godot4` and `godot` on `PATH`. Use `--dcc-path`
for any other installation. Common paths include:

- Windows: `C:\Program Files\Godot\Godot_v4.x-stable_win64.exe`
- macOS: `/Applications/Godot.app/Contents/MacOS/Godot`
- Linux: `/usr/bin/godot4`, `/usr/local/bin/godot`, or an operator-managed AppImage

## Agent quick path

Install the released wheel into the Python environment that will run the adapter:

```bash
python -m pip install https://github.com/trixxlab/quackstage/releases/download/v1.0.0/dcc_mcp_godot-1.0.0-py3-none-any.whl
```

The `dccmcp` command of the original project is optional. It lets an assistant
that only has a terminal call the tools: see the
[CLI instructions](docs/reference.md#install-or-update-the-cli).

Plan first. Replace the example paths with the target project, Godot executable,
and Python interpreter:

```bash
dcc-mcp-godot install /path/to/project --dcc-path /path/to/godot --python /path/to/python --dry-run --json
dcc-mcp-godot install /path/to/project --dcc-path /path/to/godot --python /path/to/python --yes --json
```

The installer validates the host, Python, Core, and project before mutation. It
stages a complete addon replacement, updates the `[editor_plugins]` entry, and
writes `.dcc-mcp/receipts/godot.json`. Exit 50 is expected until the adapter and
Godot editor are running. Follow the JSON `next_steps` exactly, then verify:

```bash
dcc-mcp-godot serve
dcc-mcp-godot verify /path/to/project --json
```

`verify` imports the adapter in the recorded interpreter, waits for Godot/Core
readiness, loads the typed project skill, calls `get_project_info`, and confirms
that the responding editor owns the requested project. A copied addon alone is
never reported as directly usable.

When several Godot editors are registered, `verify` probes them independently
and accepts only the matching project. An operator may narrow the same check
with `--instance-id <uuid>`; project-path readback is still mandatory.

## Manual install from a release archive

The path above is the standard one. Each
[release](https://github.com/trixxlab/quackstage/releases) also has the addon alone,
`quackstage-addon-<version>.zip`, for people who copy the files themselves. The
server of the wheel is still needed to talk to an AI. Quackstage is not in the
Godot AssetLib.

1. Download the archive and `SHA256SUMS` from the release. Verify it with
   `sha256sum --ignore-missing -c SHA256SUMS`, or `Get-FileHash` on Windows.
2. Close the Godot editor, then extract the archive into the project so the tree
   lands at `<project>/addons/dcc_mcp_godot` (the ZIP root already contains
   `addons/`). Do not open the project between extraction and adoption: opening
   it makes Godot 4.4+ generate `.gd.uid` sidecars for `class_name` scripts such
   as `mcp_test_suite.gd`, and `adopt` accepts only a byte-identical copy.
3. Adopt the copied addon into the receipt-owned lifecycle, then start the
   adapter and verify:

   ```bash
   dcc-mcp-godot adopt /path/to/project --dry-run --json
   dcc-mcp-godot adopt /path/to/project --yes --json
   dcc-mcp-godot serve
   dcc-mcp-godot verify /path/to/project --json
   ```

`adopt` never writes addon files. It accepts only a complete, byte-identical
copy of the addon shipped by this adapter version, then enables the plugin
itself (via the `[editor_plugins]` entry in `project.godot`) and writes the same
SHA-256-backed receipt as `install`; you do not need to enable the plugin under
**Project Settings > Plugins** first. A missing file, an extra file, a modified
file, or an invalid existing receipt fails closed. After
adoption the install is indistinguishable from a CLI install for `status`,
`upgrade`, `uninstall` and `verify`; exit 50 is expected until the editor has
restarted and a live bridge responds. Without adoption, a copied addon has no
receipt and cannot use the receipt-owned uninstall or upgrade commands.

## Status and repair

```bash
dcc-mcp-godot status /path/to/project --json
dcc-mcp-godot install /path/to/project --dcc-path /path/to/godot --python /path/to/python --yes --json
```

`status` distinguishes absent, partial, and receipt-complete installs without
claiming live readiness. Re-running `install` repairs a partial install only
when the typed receipt still proves ownership; an unknown or tampered addon
root fails closed instead of being overwritten. Locked files fail closed; exit
50 means close or restart Godot and repeat the same command.

The plugin writes bounded startup state to
`<project>/.godot/dcc_mcp_godot_bootstrap.json`. `starting` without `ready`, a
missing file, or an editor error indicates a bootstrap failure. This file is a
diagnostic only; live typed readiness remains authoritative.

## Upgrade

Upgrade the wheel, then transactionally replace the project addon. The address holds the
version: take the latest from [the releases](https://github.com/trixxlab/quackstage/releases/latest).
A project that uses the original dcc-mcp-godot switches to Quackstage in the same way.

```bash
python -m pip install --upgrade https://github.com/trixxlab/quackstage/releases/download/v1.0.0/dcc_mcp_godot-1.0.0-py3-none-any.whl
dcc-mcp-godot upgrade /path/to/project --dcc-path /path/to/godot --python /path/to/python --dry-run --json
dcc-mcp-godot upgrade /path/to/project --dcc-path /path/to/godot --python /path/to/python --yes --json
```

The staged replacement removes previously owned files no longer shipped by the
new version, preserves files outside the receipt-owned set, and rolls back to
the previous tree if the transaction fails. For an install adopted from a
manual copy, the same `upgrade` command replaces the addon and refreshes the
receipt, so ownership stays valid across versions. The plugin's toolbar menu
offers a **How to update...** entry that opens this guide; it is a pointer to
the supported CLI path, not an in-editor updater, and live verification stays
fail-closed.

The previous addon is kept in `addons/.dcc_mcp_godot.cleanup-pending-<id>`, which Godot
ignores, and the command ends with exit 50. Open the project to check that all is well, then
delete that folder: the next install or upgrade waits for it.

## Uninstall

Close Godot first.

```bash
dcc-mcp-godot uninstall /path/to/project --dry-run --yes --json
dcc-mcp-godot uninstall /path/to/project --yes --json
python -m pip uninstall dcc-mcp-godot
```

Uninstall requires the project receipt, validates its version, project and
destination identity, regular-file paths, and SHA-256 values, then removes only
the exact adapter-owned files, what Godot derived from them, the plugin entry it
created and the `DccMcpRuntimePeer` autoload of the plugin. Extra files,
other plugins, comments, line endings, and unrelated project settings are
preserved. Traversal, stale content, symlinks/reparse points, and malformed
receipts fail closed before deletion.

## JSON and exit codes

Every lifecycle verb (`install`, `status`, `verify`, `uninstall`, `upgrade`,
`adopt`) emits one JSON result (`--json` remains an accepted compatibility
flag); mutating verbs also accept `--yes` and `--dry-run`.
Dry-runs perform bounded host, Python, and receipt ownership preflight while
remaining zero-write. `--dcc-path` and `--python` override discovery. Results
follow Install SOP schema version 1 and use these stable exits:

| Exit | Meaning |
| ---: | --- |
| 0 | The requested plan, status, uninstall, or live verification succeeded. |
| 10 | Preflight or explicit confirmation failed. |
| 20 | Payload acquisition failed. The Godot adapter currently acquires no external payload. |
| 30 | Install, repair, receipt, or uninstall failed. |
| 40 | Target import, live readiness, typed ping, or project binding failed. |
| 50 | Files are locked or the newly installed plugin requires a host restart/load. |

## Telemetry and privacy

The adapter does not add its own usage telemetry. Observability is provided by
`dcc-mcp-core`, whose telemetry flag is opt-out: pass `enable_telemetry=False`
to `GodotMcpServer` or set `DCC_MCP_DISABLE_TELEMETRY=1`. Core's telemetry
reports anonymous adapter and tool-call counters and collects no project, file,
or script content; see [server configuration](docs/server-configuration.md).
No project or file content is sent by any distribution or update path.

## Troubleshooting

- **Godot was not found:** pass the real editor binary with `--dcc-path`; the
  adapter never scrapes or downloads a latest host build.
- **Exit 10 for Core or Python:** run the command from the intended Python
  environment and upgrade `dcc-mcp-core` before retrying.
- **Status is partial:** keep the project closed and rerun `install --yes`; the
  staged transaction converges the addon, plugin entry, and receipt.
- **Exit 40 at readiness:** start `dcc-mcp-godot serve` and the target Godot
  project with the same `DCC_MCP_GODOT_BRIDGE_PORT`, then rerun `verify`.
- **Target binding failed:** more than one Godot editor may be registered. Stop
  unrelated instances and verify the requested project again.
- **Bootstrap did not become ready:** inspect
  `.godot/dcc_mcp_godot_bootstrap.json` and the Godot editor Output panel. Fix
  the reported script/import problem, reload the plugin, and rerun `verify`.
- **Exit 50 for locked files:** close Godot, repeat the exact lifecycle command,
  then restart the editor. The previous addon remains recoverable until the
  staged replacement commits.
