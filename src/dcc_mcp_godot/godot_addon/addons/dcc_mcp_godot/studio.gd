@tool
extends RefCounted
# Director Studio: what stands between a request and the project.
#
# Every bridge request enters through submit() and every answer passes through
# answered(). In between, a request can wait for the person's approval, then for
# a checkpoint. Nothing here knows how a tool works: studio_safety.gd says what
# it can touch and plugin.gd runs it.

signal changed
signal entry_changed(entry: Dictionary)
signal checkpoints_changed
signal attention_needed
signal restore_prepared(point: Dictionary, plan: Dictionary)
signal notice(text: String, is_error: bool)

const Safety = preload("res://addons/dcc_mcp_godot/studio_safety.gd")
const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const Checkpoints = preload("res://addons/dcc_mcp_godot/studio_checkpoints.gd")
const Lab = preload("res://addons/dcc_mcp_godot/lab.gd")
const Bricks = preload("res://addons/dcc_mcp_godot/bricks.gd")
const Receipt = preload("res://addons/dcc_mcp_godot/work_receipt.gd")

const MODES := ["free", "careful", "strict"]
const MODE_ENV := "DCC_MCP_GODOT_STUDIO_MODE"
# Kept with the editor's own data for this project, where no AI tool can write.
const METADATA := "dcc_mcp_studio"

const WAITING_FOR_USER := -32010
const REFUSED_BY_USER := -32011
const STOPPED_BY_USER := -32012
const NOT_STARTED := -32013

const MAX_ENTRIES := 300
const MAX_DETAIL_TEXT := 600
# Time left after an approval for the checkpoint and the action itself.
const AFTER_APPROVAL_MS := 12000
const BEFORE_TIMEOUT_MS := 2000
const LATE_ANSWER_MS := 900000
# One checkpoint covers a burst of changes.
const BURST_PAUSE_MS := 60000
const MAX_POINT_AGE_MS := 300000

var mode := "careful"
var mode_forced := false
var guarded := false
var stopped := false
var checkpoints_enabled := true
var request_timeout_ms := 60000
var entries: Array[Dictionary] = []
var waiting: Array[Dictionary] = []
var checkpoints: Checkpoints
var lab: Lab
var bricks: Bricks
var receipt: Receipt

var _plugin
var _queue: Array[Dictionary] = []
var _running := {}
var _always := {}
var _grants := {}
var _sequence := 0
var _arrived := false
var _last_write_ms := -BURST_PAUSE_MS
var _last_point_ms := -MAX_POINT_AGE_MS
# {"point": …, "confirmed": bool} while going back to a checkpoint.
var _restore := {}
var _saving_by_hand := false


func _init(plugin, unattended: bool, checkpoint_root := Checkpoints.ROOT) -> void:
	_plugin = plugin
	checkpoints = Checkpoints.new(checkpoint_root)
	checkpoints.finished.connect(_on_checkpoint_finished)
	lab = Lab.new(plugin, checkpoints)
	bricks = Bricks.new(plugin)
	receipt = Receipt.new(plugin, lab, checkpoints)
	lab.broken.connect(func() -> void: attention_needed.emit())
	var settings := EditorInterface.get_editor_settings()
	# Nobody can click in an unattended editor: a question would only time out.
	mode = "free" if unattended else str(settings.get_project_metadata(METADATA, "mode", "careful"))
	checkpoints_enabled = not unattended and bool(settings.get_project_metadata(METADATA, "checkpoints", true))
	var requested := OS.get_environment(MODE_ENV).strip_edges().to_lower()
	guarded = requested == "guarded"
	if guarded:
		mode = "careful"
		mode_forced = true
		checkpoints_enabled = true
	if requested in MODES:
		mode = requested
		mode_forced = true
	if mode not in MODES: mode = "careful"
	lab.guard_enabled = not unattended and bool(settings.get_project_metadata(METADATA, "guard", false))
	lab.guard_switched.connect(func(on: bool) -> void: settings.set_project_metadata(METADATA, "guard", on))


func shutdown() -> void:
	lab.shutdown()
	bricks.shutdown()
	receipt.shutdown()
	checkpoints.shutdown()


func set_mode(value: String) -> void:
	if value not in MODES or mode_forced: return
	mode = value
	EditorInterface.get_editor_settings().set_project_metadata(METADATA, "mode", mode)
	changed.emit()


func set_checkpoints_enabled(value: bool) -> void:
	if guarded: return
	checkpoints_enabled = value
	EditorInterface.get_editor_settings().set_project_metadata(METADATA, "checkpoints", value)
	changed.emit()


# --- Requests -------------------------------------------------------------------

func submit(message: Dictionary) -> void:
	var entry := _new_entry(message)
	if stopped and entry.name != "context.snapshot":
		if not entry.hidden: _add_entry(entry)
		_answer(entry, "refused", STOPPED_BY_USER, "The user stopped the AI in Director Studio. Nothing was done. Do not retry: tell the user what you were about to do and wait until they resume.")
		return
	if guarded and (entry.level == Safety.RISKY or entry.name in ["get_export_job_context", "get_csharp_build_context", "execute_game_script"]):
		if not entry.hidden: _add_entry(entry)
		_answer(entry, "refused", REFUSED_BY_USER, "Guarded session: this operation needs a supervised editor.")
		return
	if entry.hidden:
		_run(entry)
		return
	if not _arrived:
		_arrived = true
		if checkpoints_enabled and not checkpoints.busy: checkpoints.begin(Text.get_text("checkpoint_first"))
	_add_entry(entry)
	if _needs_approval(entry) and not _use_grant(entry.digest): _ask(entry)
	else: _proceed(entry)


func _new_entry(message: Dictionary) -> Dictionary:
	var method := str(message.get("method", ""))
	var params: Dictionary = message.params if message.get("params") is Dictionary else {}
	var name := Safety.short_name(method)
	var level := Safety.level(method, params)
	_sequence += 1
	return {
		"key": _sequence,
		"id": message.get("id"),
		"name": name,
		"level": level,
		"reason": Safety.reason(method, params),
		"hidden": Safety.is_hidden(method),
		"action": Text.action(name, level == Safety.READ),
		"target": Text.target(name, params),
		"time": Time.get_time_string_from_system(),
		"received_ms": Time.get_ticks_msec(),
		"status": "running",
		"before": "",
		"after": "",
		"duration_ms": -1,
		"error": "",
		"digest": (method + JSON.stringify(params, "", true)).sha256_text(),
		"message": message,
	}


func _add_entry(entry: Dictionary) -> void:
	entries.append(entry)
	if entries.size() > MAX_ENTRIES: entries.pop_front()
	entry_changed.emit(entry)


func _needs_approval(entry: Dictionary) -> bool:
	if _always.has(_always_key(entry)): return false
	return (mode == "careful" and entry.level == Safety.RISKY) or (mode == "strict" and (entry.level in [Safety.WRITE, Safety.RISKY] or entry.reason == "variant"))


static func _always_key(entry: Dictionary) -> String:
	return "%s:%s" % [entry.name, entry.reason]


# Code differs from one call to the next, so it is read and approved each time.
static func can_always_allow(entry: Dictionary) -> bool:
	return entry.reason not in ["code", "unknown"]


func _ask(entry: Dictionary) -> void:
	# The same request again replaces the one that was not answered in time.
	for other in waiting.duplicate():
		if other.status == "expired" and other.digest == entry.digest: waiting.erase(other)
	entry.status = "waiting"
	entry.deadline_ms = Time.get_ticks_msec() + maxi(3000, request_timeout_ms - AFTER_APPROVAL_MS)
	waiting.append(entry)
	entry_changed.emit(entry)
	changed.emit()
	attention_needed.emit()


func allow(entry: Dictionary, always := false) -> void:
	if entry not in waiting: return
	waiting.erase(entry)
	if always and can_always_allow(entry): _always[_always_key(entry)] = true
	if entry.status == "expired": _grants[entry.digest] = Time.get_ticks_msec() + LATE_ANSWER_MS
	elif not _plugin._bridge_is_open(): _close(entry, "lost")
	else: _proceed(entry)
	changed.emit()


func refuse(entry: Dictionary) -> void:
	if entry not in waiting: return
	waiting.erase(entry)
	if entry.status == "waiting":
		_answer(entry, "refused", REFUSED_BY_USER, "The user refused this action in Director Studio. Nothing was changed. Do not retry it: ask the user what they prefer.")
	changed.emit()


func _use_grant(digest: String) -> bool:
	var until := int(_grants.get(digest, 0))
	_grants.erase(digest)
	return Time.get_ticks_msec() < until


func _proceed(entry: Dictionary) -> void:
	if not checkpoints_enabled or entry.level not in [Safety.WRITE, Safety.RISKY]:
		_run(entry)
		return
	entry.status = "checkpoint"
	_queue.append(entry)
	_run_queue()


# Changes run in order. One that needs a checkpoint starts it, then waits here.
func _run_queue() -> void:
	while not _queue.is_empty() and not checkpoints.busy and _restore.is_empty():
		var entry: Dictionary = _queue.front()
		if Time.get_ticks_msec() - int(entry.received_ms) > request_timeout_ms - BEFORE_TIMEOUT_MS:
			_queue.pop_front()
			_answer(entry, "expired", NOT_STARTED, "Director Studio was still saving a checkpoint of the project. Nothing was changed. Send the same request again.")
			continue
		if not entry.has("covered") and _checkpoint_is_due(entry):
			entry.covered = true
			entry_changed.emit(entry)
			var subject: String = entry.action if entry.target.is_empty() else "%s · %s" % [entry.action, entry.target]
			checkpoints.begin(Text.get_text("checkpoint_before") % subject.left(90), "auto", _named_paths(entry))
			checkpoints_changed.emit()
			return
		_queue.pop_front()
		_run(entry)


func _checkpoint_is_due(entry: Dictionary) -> bool:
	if guarded: return true
	if checkpoints.points.is_empty() or entry.level == Safety.RISKY: return true
	var now := Time.get_ticks_msec()
	return now - _last_write_ms > BURST_PAUSE_MS or now - _last_point_ms > MAX_POINT_AGE_MS


# Project files named by a request, so that even a large one is kept.
static func _named_paths(entry: Dictionary) -> Array[String]:
	var paths: Array[String] = []
	for value in entry.message.get("params", {}).values():
		if value is String and value.begins_with("res://"): paths.append(value.simplify_path())
	return paths


func _run(entry: Dictionary) -> void:
	entry.status = "running"
	entry.started_ms = Time.get_ticks_msec()
	if _running.has(entry.id): _close(_running[entry.id], "lost")
	_running[entry.id] = entry
	if entry.hidden:
		_plugin._run_bridge_request(entry.message)
		return
	if entry.level in [Safety.WRITE, Safety.RISKY]: _last_write_ms = entry.started_ms
	var params: Dictionary = entry.message.params if entry.message.get("params") is Dictionary else {}
	entry.request = _readable(params)
	entry.before = _state_of(entry.name, params)
	entry.params = params
	entry_changed.emit(entry)
	_plugin._run_bridge_request(entry.message)
	entry.erase("message")


# Called with every response that leaves for the adapter.
func answered(response: Dictionary) -> void:
	var entry: Dictionary = _running.get(response.get("id"), {})
	if entry.is_empty(): return
	_running.erase(response.id)
	if entry.hidden: return
	var params: Dictionary = entry.get("params", {})
	entry.erase("params")
	entry.duration_ms = Time.get_ticks_msec() - int(entry.started_ms)
	if response.has("error"):
		entry.status = "error"
		entry.error = str(response.error.get("message", ""))
		entry.answer = entry.error
	else:
		var result: Dictionary = response.result if response.get("result") is Dictionary else {}
		entry.status = "ok"
		entry.answer = _readable(result)
		if entry.name == "rename_node": entry.after = str(result.get("name", ""))
		elif entry.name == "set_game_node_property": entry.after = _short(result.get("value"))
		elif entry.name == Receipt.TOOL: entry.after = Receipt.summary(result)
		else: entry.after = _state_of(entry.name, params)
	if entry.before == entry.after: entry.before = ""
	if entry.status == "ok" and entry.level in [Safety.WRITE, Safety.RISKY]:
		checkpoints.actions.append([entry.name, entry.target])
		lab.project_changed()
	entry_changed.emit(entry)


func _answer(entry: Dictionary, status: String, code: int, text: String) -> void:
	_close(entry, status)
	_plugin._send_json({"type": "response", "id": entry.id, "error": {"code": code, "message": text}})


func _close(entry: Dictionary, status: String) -> void:
	entry.status = status
	if entry.has("message") and not entry.has("request"): entry.request = _readable(entry.message.get("params", {}))
	# The panel still shows the full request of an approval that came too late.
	if status != "expired": entry.erase("message")
	entry.erase("params")
	_running.erase(entry.id)
	if not entry.hidden: entry_changed.emit(entry)


# --- Stop -----------------------------------------------------------------------

func stop() -> void:
	if stopped: return
	stopped = true
	_grants.clear()
	var text := "The user stopped the AI in Director Studio. Do not retry: tell the user what you were doing and wait until they resume."
	for entry in waiting + _queue:
		if entry.status != "expired": _answer(entry, "refused", STOPPED_BY_USER, text)
	waiting.clear()
	_queue.clear()
	lab.stop(STOPPED_BY_USER, text)
	_plugin._stop_running_requests(STOPPED_BY_USER, text)
	changed.emit()


func resume() -> void:
	stopped = false
	changed.emit()


# The adapter went away. Nobody is left to receive an answer, so nothing that
# was still waiting may run.
func connection_lost() -> void:
	for entry in waiting + _queue + _running.values():
		if entry.status != "expired": _close(entry, "lost")
	lab.forget_waits()
	receipt.forget_requests()
	waiting = waiting.filter(func(entry): return entry.status == "expired")
	_queue.clear()
	_running.clear()
	changed.emit()


func process() -> void:
	checkpoints.process()
	lab.process()
	bricks.process()
	receipt.process()
	var now := Time.get_ticks_msec()
	for entry in waiting.duplicate():
		if entry.status == "waiting" and now > int(entry.deadline_ms):
			_answer(entry, "expired", WAITING_FOR_USER, "This action needs the user's approval in the Director Studio panel in Godot, and they have not answered yet. Nothing was changed. Tell the user, then send the same request again once they approved it.")
			changed.emit()
		elif entry.status == "expired" and now > int(entry.deadline_ms) + LATE_ANSWER_MS:
			waiting.erase(entry)
			changed.emit()


# --- Checkpoints ----------------------------------------------------------------

func save_checkpoint() -> void:
	if checkpoints.busy: return
	_saving_by_hand = true
	checkpoints.begin(Text.get_text("checkpoint_manual"), "manual")
	checkpoints_changed.emit()


# First step of going back: record the present, then report what would change.
func prepare_restore(point: Dictionary) -> void:
	if not _restore.is_empty(): return
	_restore = {"point": point, "confirmed": false}
	_begin_restore_point()


func confirm_restore(point: Dictionary) -> void:
	if not _restore.is_empty(): return
	_restore = {"point": point, "confirmed": true}
	_begin_restore_point()


func is_restoring() -> bool:
	return not _restore.is_empty()


func _begin_restore_point() -> void:
	checkpoints_changed.emit()
	if checkpoints.busy: return
	# Text typed in the script editor but not saved would be lost otherwise.
	var editor := EditorInterface.get_script_editor()
	if editor != null and editor.has_method("get_unsaved_files") and not editor.call("get_unsaved_files").is_empty(): editor.call("save_all_scripts")
	checkpoints.protected_id = _restore.point.id
	_restore.started = true
	checkpoints.begin(Text.get_text("checkpoint_before_restore"), "restore")


func _on_checkpoint_finished(result: Dictionary) -> void:
	if guarded and not _queue.is_empty():
		var pending: Dictionary = _queue.front()
		var saved: Dictionary = result.get("point", result.get("same", {}))
		if pending.has("covered") and (saved.is_empty() or int(saved.get("uncovered", 0)) > 0):
			_queue.pop_front()
			_answer(pending, "refused", NOT_STARTED, "No complete checkpoint. The guarded write was skipped.")
	_last_point_ms = Time.get_ticks_msec()
	if lab.session_point.is_empty() and not checkpoints.points.is_empty(): lab.session_point = checkpoints.points.back().id
	if result.has("error"): notice.emit(Text.get_text("checkpoint_failed") % result.error, true)
	if not _restore.is_empty():
		if not _restore.has("started"):
			_begin_restore_point()
			return
		_finish_restore(result)
	elif _saving_by_hand and not result.has("error"): notice.emit(Text.get_text("checkpoint_saved" if result.has("point") else "checkpoint_same"), false)
	_saving_by_hand = false
	checkpoints_changed.emit()
	_run_queue()


func _finish_restore(result: Dictionary) -> void:
	var step := _restore
	_restore = {}
	checkpoints.protected_id = ""
	if result.has("error"): return
	if not step.confirmed:
		restore_prepared.emit(step.point, checkpoints.plan(step.point))
		return
	var done := checkpoints.restore(step.point)
	if done.has("error"):
		notice.emit(Text.get_text("restore_failed") % done.error, true)
		return
	var problems: Array = done.failed + done.uncovered
	var text: String = Text.get_text("restore_done") % [time_of(step.point), done.written.size(), done.removed.size()]
	if not problems.is_empty(): text += " " + Text.get_text("restore_partial") % [problems.size(), ", ".join(problems.slice(0, 3))]
	if done.restart: text += " " + Text.get_text("restore_restart")
	notice.emit(text, not problems.is_empty())


static func time_of(point: Dictionary) -> String:
	var bias := int(Time.get_time_zone_from_system().bias) * 60
	return Time.get_time_string_from_unix_time(int(point.time) + bias)


# --- Words ----------------------------------------------------------------------

# The value a request is about to change, read the same way before and after.
func _state_of(name: String, params: Dictionary) -> String:
	match name:
		"update_property", "scene.set_property":
			var node: Node = _plugin._commands.capabilities()._scene_node(str(params.get("node_path", ".")))
			return _short(node.get(str(params.get("property", "")))) if node != null else ""
		"rename_node":
			var node: Node = _plugin._commands.capabilities()._scene_node(str(params.get("node_path", "")))
			return str(node.name) if node != null else ""
		"set_project_setting":
			return _short(ProjectSettings.get_setting(str(params.get("key", ""))))
		"edit_script", "edit_shader", "edit_csharp_script", "write_project_file", "create_script", "project.write_script":
			var path := str(params.get("path", ""))
			if not path.begins_with("res://") or not FileAccess.file_exists(path): return ""
			return Text.get_text("lines") % FileAccess.get_file_as_string(path).split("\n").size()
	return ""


static func _short(value) -> String:
	if value == null: return "∅"
	if value is Resource: return value.resource_path if not value.resource_path.is_empty() else value.get_class()
	if value is Object: return value.get_class()
	return str(value).replace("\n", " ").left(60)


# What the person must see before allowing a request: all of it.
func full_request(entry: Dictionary) -> String:
	var params: Dictionary = entry.get("message", {}).get("params", {})
	var text := JSON.stringify(params, "  ", false)
	var path := str(params.get("path", params.get("script_path", "")))
	if entry.reason == "code" and path.begins_with("res://") and FileAccess.file_exists(path):
		text = "# %s — %s\n%s\n\n# %s\n%s" % [Text.get_text("detail_code"), path, FileAccess.get_file_as_string(path), Text.get_text("detail_request"), text]
	return text


static func _readable(value) -> String:
	return JSON.stringify(_compact(value, 0), "  ", false)


static func _compact(value, depth: int):
	if value is String:
		return value if value.length() <= MAX_DETAIL_TEXT else value.left(MAX_DETAIL_TEXT) + " " + Text.get_text("detail_cut") % (value.length() - MAX_DETAIL_TEXT)
	if value is Dictionary:
		if depth >= 6: return "{…}"
		var copy := {}
		for key in value.keys().slice(0, 60): copy[key] = _compact(value[key], depth + 1)
		return copy
	if value is Array:
		if depth >= 6: return "[…]"
		var items := []
		for item in value.slice(0, 30): items.append(_compact(item, depth + 1))
		if value.size() > 30: items.append(Text.get_text("restore_more") % (value.size() - 30))
		return items
	return value
