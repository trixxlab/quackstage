# Director Studio

Director Studio is a panel in the Godot editor. It shows what the AI does, asks you before a risky
action, stops the AI in one click and brings the project back to an earlier moment. It is in English,
or in French when the editor is.

Open it with **Quackstage → Open Director Studio**. It also opens by itself when the AI needs an answer.
With Godot 4.6+ it is a dock you can move or float; before that it is a bottom panel.

## Activity

Each request of the AI is one line: what it does, on what, before → after, and the result. The colour
gives its level:

| Colour | Level | Examples |
| --- | --- | --- |
| Grey | reads the project | scene tree, errors, screenshots |
| Blue | acts in the running game | keys, clicks, runtime properties |
| Yellow | changes the project | add a node, edit a script, save |
| Red | risky | delete, project settings, many files at once, run code |

A batch takes the level of its riskiest step. A tool that Director Studio does not know is risky.
Select a line to read the full request, including the code it would run.

## Approvals

**Ask me** has three settings, kept per project:

- **Never**: nothing waits.
- **Before risky actions** (default): red lines wait for you.
- **Before every change**: yellow lines wait too.

The AI's call waits while the card is on screen, a little less than the bridge timeout. When the time
is up, the AI gets an error saying that you have not answered, and the card stays: **Allow the next
try** lets the identical request through once. **Always allow this tool** lasts until the editor
closes and is never offered for tools that run code.

| Code | Meaning for the AI |
| --- | --- |
| `-32010` | still waiting for you; nothing was done |
| `-32011` | you refused |
| `-32012` | you stopped the AI |
| `-32013` | the checkpoint took too long, so the action was not started |

Approvals protect you against mistakes. They are not a sandbox: code you allow can do anything you
can do. Export jobs, project tests and C# builds run in the adapter, outside the editor, and are not
held.

## Stop

**Stop the AI** refuses every request until you press **Resume**. Requests that were waiting are
answered at once. In the running game, input sequences and replays end, and keys or buttons the AI
was holding are released. A function that is already running in the editor finishes first.

## Checkpoints

A checkpoint is made when the AI starts changing the project, after a pause in its work, and before
each risky action. **Save one now** makes one by hand. **Go back here…** lists the files that would be
put back or removed, and asks before touching them. The present state is saved first, so you can come
back from a return.

- Going back concerns the whole project, your own changes included.
- Open scenes are stored with their unsaved changes. Unsaved text in the script editor is not.
- Files over 16 MB are not stored, unless the request names them (then up to 128 MB). The panel lists
  the files it cannot bring back.
- Hidden folders, folders with a `.gdignore`, links and this addon are left out.
- A checkpoint adds 256 MB at most, smallest files first, so that scripts and scenes come before sounds
  and models.
- The last 40 checkpoints are kept in `res://.godot/dcc_mcp_godot/checkpoints`, 12 of them for the Labo. Deleting `.godot`
  deletes them. They do not replace version control.

Measured on Windows with an SSD and 5,000 small files plus 60 files of 2 MB: 3.4 s for the first
checkpoint, 1.7 s for the next ones. On a real 765 MB game: 7 s, then 1 s. The editor stays usable
meanwhile.

## Labo

The **Labo** tab plays the game out of sight to look for crashes, to find which change broke it or to
compare two versions. See [The Labo](labo.md).

## Checks

The **Checks** tab looks for broken references, damaged models, holes in levels and unreadable menus,
says whether the game is ready to publish, and repairs models with a hidden Blender. What the AI has just
broken comes first. See [Checks](checkup.md).

## Automation

A headless editor, or one started with `dcc-mcp-godot unattended`, has nobody to answer: nothing waits
and no checkpoint is made. To choose the setting yourself, start the editor with
`DCC_MCP_GODOT_STUDIO_MODE` set to `free`, `careful` or `strict`.

### Guarded automation

Set `DCC_MCP_GODOT_STUDIO_MODE=guarded` before starting Godot to refuse risky operations,
direct runtime script execution, export job contexts and C# build contexts immediately.
Each classified write waits for a checkpoint. Errors and reported uncovered files block
the write. Standard exclusions still apply. Use a dedicated checkout of a trusted project.
Tests and scripts still run with your permissions. For live debugger approval use a separate
supervised editor as described in [the reference](reference.md).

### MCP debugging

Reserve an unused local port for one supervised editor. Set QUACKSTAGE_DAP_PORT=16228
and start Godot with --editor --dap-port 16228. Start the game, load godot-editor and
call debug_snapshot with a res:// script path, a line and replace_breakpoints=true.
Enable step_over to inspect the next line. The agent receives local variables and the
script's existing breakpoints are cleared. Guarded mode rejects this request.

### Local agent queue

In the Godot directory use `dcc-mcp-godot tasks --project . add "Inspect HUD" --resource ui`,
then `dcc-mcp-godot tasks --project . claim --owner agent1`. All agents must use the same
project directory for the queue. Use separate working copies for parallel edits.
A claim holds one resource for 1800 seconds by default. Use renew, release or submit
with the task number and --token from the lease. Include progress in --note. Submit
requires a note and moves the task to review. After reviewing use approve or requeue.
Three abandoned claims block a task until requeued. Use list to inspect progress.
This is cooperative scheduling. The CLI does not launch agents, enforce permissions,
check submitted claims, lock physical resources or stop expired workers.
Removing .godot removes the SQLite queue.

PowerShell example for claiming a task and recording progress:

```powershell
dcc-mcp-godot tasks --project . add "Check the menu" --resource interface
dcc-mcp-godot tasks --project . add "Check the character" --resource gpu
$job = dcc-mcp-godot tasks --project . claim --owner agent1 | ConvertFrom-Json
if ($job.claimed) {
    dcc-mcp-godot tasks --project . renew $job.id --token $job.lease --note "Checking"
}
dcc-mcp-godot tasks --project . list
```

Submit the actual results after completing the task:

```powershell
dcc-mcp-godot tasks --project . submit $job.id --token $job.lease --note "Result and evidence"
```

### Debug a function call

In `debug_snapshot`, use `"steps":["next","stepIn","stepOut"]` instead of `step_over`
to follow a call. You can request up to five actions. The tool shares locals at each stop.
Stepping out advances up to 20 lines until the stack gets shorter. Use a disposable editor
and check the debugger if the trace stops unexpectedly.
