extends Node

const Evidence = preload("res://addons/dcc_mcp_godot/visual_evidence.gd")
const MAX_DEPTH := 16
const MAX_RESULTS := 500
const MAX_FRAMES := 120
const MAX_SHOWN_BUTTONS := 20
const Metrics = preload("res://addons/dcc_mcp_godot/director_metrics.gd")
const DEFAULT_PAGE_SIZE := 64
const MAX_PAGE_SIZE := 128
const DEFAULT_MAIN_THREAD_BUDGET_MS := 40
const MAX_MAIN_THREAD_BUDGET_MS := 50
const MAX_CAPTURE_FRAMES := 10
const MAX_CAPTURE_INTERVAL_MS := 2000
const DEFAULT_CAPTURE_TIMEOUT_MS := 10000
const MAX_CAPTURE_TIMEOUT_MS := 15000
const TYPED_ACTION_MANIFEST_PATH := "res://.dcc-mcp/playtest-actions.v1.json"
const MAX_TYPED_ACTION_MANIFEST_BYTES := 65536
const TYPED_ACTION_RESERVATION_TTL_MSEC := 5000
const TYPED_ACTION_REQUEST_KEYS := [
	"project_id", "session_id", "runtime_id", "authority_id",
	"manifest_id", "manifest_digest", "action",
]
const TYPED_ACTION_COMMIT_CLAIM_KEYS := [
	"claim_id", "job_id", "project_id", "session_id", "runtime_id",
	"authority_id", "manifest_id", "manifest_digest", "action_id",
]
const FORBIDDEN_ACTION_SELECTOR_TERMS := [
	"script", "console", "eval", "shell", "exec", "file", "network", "http",
	"url", "socket", "account", "login", "auth", "payment", "purchase",
	"multiplayer", "peer", "rpc",
]

const PropertyCodec = preload("res://addons/dcc_mcp_godot/property_codec.gd")
const LogSupport = preload("res://addons/dcc_mcp_godot/log_support.gd")
const InputRecorder = preload("res://addons/dcc_mcp_godot/input_recorder.gd")
# These actions span several frames. Their answer is sent when they finish.
const MULTI_FRAME_ACTIONS := [
	"simulate_sequence", "replay_recording", "wait_for_node", "click_button_by_text", "run_stress_test",
	"monitor_properties", "run_test_scenario",
]
const INPUT_TYPES := ["action", "key", "mouse_click", "mouse_move"]
const MAX_INPUT_DELAY_MS := 30000
const MAX_INPUT_DELAY_FRAMES := 900
const INPUT_STEP_TIMEOUT_MS := 250
const DEFAULT_WAIT_MS := 5000
const MAX_WAIT_MS := 30000
const MAX_CAPTION_NODES := 48
const MAX_MONITOR_SAMPLES := 2000
const LOG_INTERVAL_MS := 100
const DirectorProbe = preload("res://addons/dcc_mcp_godot/director_probe.gd")
var _director: DirectorProbe
const DirectorSession = preload("res://addons/dcc_mcp_godot/director_session.gd")
var _director_session: DirectorSession
var _recorder := InputRecorder.new()
var _playing_input := false
# Inputs pressed by tools and not released yet. Stop releases them.
var _held_inputs := {}
var _stop_count := 0
var _log = null
var _log_sent_ms := 0
var _last_test_report := {"status": "not_run", "assertions": []}
var _debugger_registered := false
var _typed_manifest: Dictionary = {}
var _typed_manifest_digest := ""
var _typed_action_count := 0
var _typed_rate_count := 0
var _typed_rate_window_start_msec := 0
var _typed_runtime_id := ""
var _typed_reservation: Dictionary = {}
var _pending_capture_frames: Dictionary = {}


func _ready() -> void:
	if ProjectSettings.get_setting("dcc_mcp/director/enabled", false):
		_director = DirectorProbe.new()
		_director_session = DirectorSession.new()
	_ensure_typed_runtime_id()
	# Keep answering, capturing and replaying while the game is paused: a pause
	# menu is part of what gets tested.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_register_debugger()


func _exit_tree() -> void:
	_send_log()
	LogSupport.stop(_log)
	_log = null
	_recorder.stop()
	if not _pending_capture_frames.is_empty():
		_cleanup_screenshot_snapshots(_pending_capture_frames.snapshots)
	_pending_capture_frames = {}


func _director_scene() -> int:
	var scene := get_tree().current_scene
	return scene.get_instance_id() if scene else 0


func _director_emit(item: Dictionary) -> void:
	_simulate_event(item)


func _process(_delta: float) -> void:
	if _director != null:
		var now := Time.get_ticks_usec()
		var frame := Engine.get_process_frames()
		var scene := _director_scene()
		_director.sample(now)
		if _director_session.active:
			_director_session.sample(now, frame, scene)
		_director.advance(frame, scene, _director_emit)
	_expire_typed_action_reservation()
	_advance_capture_frames()
	if _log != null and _log.has_entries() and Time.get_ticks_msec() - _log_sent_ms >= LOG_INTERVAL_MS:
		_send_log()
	if not _debugger_registered:
		_register_debugger()


func _register_debugger() -> void:
	if not EngineDebugger.is_active():
		return
	if _log == null: _log = LogSupport.start()
	EngineDebugger.register_message_capture("dcc_mcp_godot", _capture)
	EngineDebugger.send_message("dcc_mcp_godot:ready", [{"version": Engine.get_version_info().get("string", "unknown")}])
	_debugger_registered = true


func _send_log() -> void:
	if _log == null or not EngineDebugger.is_active(): return
	var captured: Dictionary = _log.drain()
	_log_sent_ms = Time.get_ticks_msec()
	EngineDebugger.send_message("dcc_mcp_godot:log", [captured.entries, captured.dropped])


func _capture(message: String, data: Array) -> bool:
	# The editor asks for the log when a script error has stopped the game, since
	# no frame runs to send it.
	if message == "flush_log":
		_send_log()
		return true
	if message == "stop_tools":
		_stop_tools()
		return true
	if message != "request" or data.is_empty() or not data[0] is Dictionary:
		return false
	var request: Dictionary = data[0]
	var action := str(request.get("action", ""))
	if action == "capture_frames":
		var accepted := _begin_capture_frames(request)
		if accepted.has("__error__"):
			_send_debugger_response(request.get("id"), accepted)
		return true
	if action == "cancel_capture_frames":
		var cancelled := _cancel_capture_frames()
		_send_debugger_response(request.get("id"), cancelled)
		return true
	if action in MULTI_FRAME_ACTIONS:
		_answer_when_done(request.get("id"), action, request.get("params", {}))
		return true
	var result := _execute(str(request.get("action", "")), request.get("params", {}))
	_send_debugger_response(request.get("id"), result)
	return true


func _answer_when_done(request_id, action: String, params: Dictionary) -> void:
	var result: Dictionary = await _execute_multi_frame(action, params)
	_send_debugger_response(request_id, result)


func _execute_multi_frame(action: String, params: Dictionary) -> Dictionary:
	match action:
		"simulate_sequence": return await _simulate_sequence(params)
		"replay_recording": return await _replay_recording(params)
		"wait_for_node": return await _wait_for_node(params)
		"click_button_by_text": return await _click_button_by_text(params)
		"monitor_properties": return await _monitor_properties(params)
		"run_test_scenario": return await _run_test_scenario(params)
		"run_stress_test": return await _run_stress_test(params) if _director == null else _ask_director(params)
	return _execute(action, params)


func _send_debugger_response(request_id, result: Dictionary) -> void:
	var response := {"id": request_id}
	if result.has("__error__"): response["error"] = result.__error__
	else: response["result"] = result
	EngineDebugger.send_message("dcc_mcp_godot:response", [response])


func _execute(action: String, params: Dictionary) -> Dictionary:
	match action:
		"get_runtime_status": return _get_runtime_status(params)
		"execute_typed_action": return _execute_typed_action(params)
		"reserve_typed_action": return _reserve_typed_action(params)
		"commit_typed_action": return _commit_typed_action(params)
		"finalize_typed_action": return _finalize_typed_action(params)
		"rollback_typed_action": return _rollback_typed_action(params)
		"get_game_scene_tree": return _get_scene_tree(params)
		"get_game_node_properties": return _get_node_properties(params)
		"set_game_node_property": return _set_node_property(params)
		"execute_game_script": return _call_node_method(params)
		"get_game_screenshot": return _screenshot(params)
		"capture_frames": return _error("capture_frames must be requested through the runtime debugger")
		"cancel_capture_frames": return _error("cancel_capture_frames must be requested through the runtime debugger")
		"simulate_key": return _simulate_key(params)
		"simulate_mouse_click": return _simulate_mouse_click(params)
		"simulate_mouse_move": return _simulate_mouse_move(params)
		"simulate_action": return _simulate_action(params)
		"start_recording": return _start_recording(params)
		"stop_recording": return _stop_recording()
		"find_nodes_by_script": return _find_nodes_by_script(params)
		"get_autoload": return _get_autoload(params)
		"batch_get_properties": return _batch_get_properties(params)
		"find_ui_elements": return _find_ui_elements(params)
		"find_nearby_nodes": return _find_nearby_nodes(params)
		"navigate_to": return _navigate_to(params)
		"move_to": return _move_to(params)
		"assert_node_state": return _assert_node_state(params)
		"assert_screen_text": return _assert_screen_text(params)
		"run_stress_test": return _ask_director(params)
		"get_test_report": return _last_test_report
		"get_performance_monitors": return _get_performance_monitors()
		_: return _error("Unknown runtime action: %s" % action)


func _get_scene_tree(params: Dictionary) -> Dictionary:
	var root := get_tree().current_scene
	if root == null: return _error("Running game has no current scene")
	var cursor_result := _decode_node_cursor(str(params.get("cursor", "")))
	if cursor_result.has("__error__"): return cursor_result
	var cursor: Array[int] = cursor_result.indices
	var max_nodes := clampi(int(params.get("max_nodes", DEFAULT_PAGE_SIZE)), 1, MAX_PAGE_SIZE)
	var budget_ms := _main_thread_budget_ms(params)
	var started_usec := Time.get_ticks_usec()
	var nodes: Array[Dictionary] = []
	while nodes.size() < max_nodes and (nodes.is_empty() or not _budget_expired(started_usec, budget_ms)):
		var node := _node_at_cursor(root, cursor)
		if node == null: return _error("Runtime scene-tree cursor no longer identifies a node")
		nodes.append(_flat_snapshot(node))
		var next_cursor = _next_node_cursor(root, cursor)
		if next_cursor == null:
			cursor = []
			break
		cursor = next_cursor
	var has_more := not cursor.is_empty()
	var elapsed_ms := _elapsed_ms(started_usec)
	var budget_exceeded := elapsed_ms >= budget_ms and has_more
	var result := {
		"scene_path": root.scene_file_path,
		"nodes": nodes,
		"count": nodes.size(),
		"truncated": has_more,
		"next_cursor": _encode_node_cursor(cursor) if has_more else null,
		"budget_ms": budget_ms,
		"elapsed_ms": elapsed_ms,
		"budget_exceeded": budget_exceeded,
	}
	# Preserve the legacy root field for clients that have not adopted paging.
	if str(params.get("cursor", "")).is_empty() and not nodes.is_empty() and not has_more:
		result["root"] = _snapshot(root, 0) if not has_more else nodes[0]
	return result


func _flat_snapshot(node: Node) -> Dictionary:
	return {
		"name": node.name,
		"type": node.get_class(),
		"path": str(node.get_path()),
		"visible": node.is_visible_in_tree() if node is CanvasItem or node is Node3D else true,
		"children": [],
		"child_count": node.get_child_count(),
	}


func _decode_node_cursor(value: String) -> Dictionary:
	if value.is_empty(): return {"indices": [] as Array[int]}
	if not value.begins_with("v1:"): return _error("Runtime cursor is invalid")
	var indices: Array[int] = []
	var payload := value.trim_prefix("v1:")
	if payload.is_empty(): return {"indices": indices}
	for item in payload.split(","):
		if not str(item).is_valid_int(): return _error("Runtime cursor is invalid")
		var index := int(item)
		if index < 0 or indices.size() >= MAX_DEPTH: return _error("Runtime cursor is invalid")
		indices.append(index)
	return {"indices": indices}


func _encode_node_cursor(indices: Array[int]) -> String:
	var values: Array[String] = []
	for index in indices: values.append(str(index))
	return "v1:%s" % ",".join(values)


func _decode_offset_cursor(value: String, prefix: String) -> Dictionary:
	if value.is_empty(): return {"offset": 0}
	var expected_prefix := "%s:" % prefix
	if not value.begins_with(expected_prefix): return _error("Runtime cursor is invalid")
	var payload := value.trim_prefix(expected_prefix)
	if not payload.is_valid_int() or int(payload) < 0: return _error("Runtime cursor is invalid")
	return {"offset": int(payload)}


func _encode_offset_cursor(prefix: String, offset: int) -> String:
	return "%s:%d" % [prefix, offset]


func _node_at_cursor(root: Node, indices: Array[int]) -> Node:
	var node := root
	for index in indices:
		if index < 0 or index >= node.get_child_count(): return null
		node = node.get_child(index)
	return node


func _next_node_cursor(root: Node, indices: Array[int]):
	var node := _node_at_cursor(root, indices)
	if node == null: return null
	if indices.size() < MAX_DEPTH and node.get_child_count() > 0:
		var child_cursor: Array[int] = indices.duplicate()
		child_cursor.append(0)
		return child_cursor
	var candidate: Array[int] = indices.duplicate()
	while not candidate.is_empty():
		var sibling_index: int = int(candidate.pop_back()) + 1
		var parent := _node_at_cursor(root, candidate)
		if parent != null and sibling_index < parent.get_child_count():
			candidate.append(sibling_index)
			return candidate
	return null


func _snapshot(node: Node, depth: int) -> Dictionary:
	var data := {"name": node.name, "type": node.get_class(), "path": str(node.get_path()), "visible": node.is_visible_in_tree() if node is CanvasItem or node is Node3D else true, "children": []}
	if depth >= MAX_DEPTH: return data
	for child in node.get_children(): data.children.append(_snapshot(child, depth + 1))
	return data


# Accept an absolute path, a path relative to the current scene, or that path
# prefixed with the scene name, as get_game_scene_tree and people write it.
func _node(params: Dictionary) -> Node:
	var path := str(params.get("node_path", params.get("path", "")))
	var scene := get_tree().current_scene
	if path.is_empty() or path == ".": return scene
	if not path.begins_with("/") and scene != null:
		var node := scene.get_node_or_null(NodePath(path))
		if node != null: return node
		if path == str(scene.name): return scene
		if path.begins_with(str(scene.name) + "/"): return scene.get_node_or_null(NodePath(path.trim_prefix(str(scene.name) + "/")))
	return get_node_or_null(NodePath(path))


func _get_node_properties(params: Dictionary) -> Dictionary:
	var node := _node(params)
	if node == null: return _error("Runtime node not found")
	var cursor_result := _decode_offset_cursor(str(params.get("cursor", "")), "p1")
	if cursor_result.has("__error__"): return cursor_result
	var offset: int = cursor_result.offset
	var max_properties := clampi(int(params.get("max_properties", DEFAULT_PAGE_SIZE)), 1, MAX_PAGE_SIZE)
	var budget_ms := _main_thread_budget_ms(params)
	var started_usec := Time.get_ticks_usec()
	var properties := {}
	var requested: Array = params.get("properties", [])
	var available: Array[Dictionary] = []
	for item in node.get_property_list():
		var name := str(item.get("name", ""))
		if (requested.is_empty() and int(item.get("usage", 0)) & PROPERTY_USAGE_STORAGE) or name in requested:
			available.append(item)
	if offset > available.size(): return _error("Runtime property cursor is no longer valid")
	var page_end := mini(offset + max_properties, available.size())
	var emitted_end := offset
	for index in range(offset, page_end):
		if emitted_end > offset and _budget_expired(started_usec, budget_ms):
			break
		var name := str(available[index].get("name", ""))
		properties[name] = _json_value(node.get(name))
		emitted_end = index + 1
	var truncated := emitted_end < available.size()
	return {
		"node_path": str(node.get_path()),
		"type": node.get_class(),
		"properties": properties,
		"count": properties.size(),
		"truncated": truncated,
		"next_cursor": _encode_offset_cursor("p1", emitted_end) if truncated else null,
		"budget_ms": budget_ms,
		"elapsed_ms": _elapsed_ms(started_usec),
		"budget_exceeded": _elapsed_ms(started_usec) >= budget_ms and truncated,
	}


func _set_node_property(params: Dictionary) -> Dictionary:
	var node := _node(params)
	if node == null: return _error("Runtime node not found")
	var property_name := str(params.get("property", ""))
	if not _has_property(node, property_name): return _error("Property not found: %s" % property_name)
	if not params.has("value"): return _error("value is required")
	var converted := PropertyCodec.convert_for(node, property_name, params.value, _resource_refusal)
	if converted.has("error"): return _error(converted.error)
	var previous = node.get(property_name)
	var kept := PropertyCodec.assign(node, property_name, converted.value)
	var result := {
		"updated": kept.matched or not PropertyCodec.same(previous, kept.value),
		"node_path": str(node.get_path()),
		"property": property_name,
		"value": _json_value(kept.value),
	}
	if kept.has("warning"): result["warning"] = kept.warning
	return result


func _resource_refusal(path: String) -> String:
	return "Path must not traverse a symbolic link" if _path_has_symlink_runtime(path) else ""


func _call_node_method(params: Dictionary) -> Dictionary:
	var node := _node(params)
	if node == null: return _error("Runtime node not found")
	var method_name := str(params.get("__method__", params.get("method", "")))
	if method_name.is_empty() or method_name.begins_with("_") or not node.has_method(method_name): return _error("A public node method is required")
	var arguments: Array = params.get("arguments", [])
	if arguments.size() > 8: return _error("At most 8 method arguments are allowed")
	return {"called": true, "method": method_name, "result": _json_value(node.callv(method_name, arguments))}


func _get_runtime_status(params: Dictionary) -> Dictionary:
	var budget_ms := _main_thread_budget_ms(params)
	var started_usec := Time.get_ticks_usec()
	_ensure_typed_runtime_id()
	var result := {
		"connected": true,
		"playing": true,
		"scene": get_tree().current_scene.scene_file_path if get_tree().current_scene else "",
		"typed_actions": _typed_action_status(),
	}
	if _director != null:
		result["director"] = _director.status()
		result["director"]["session"] = _director_session.status()
	result["budget_ms"] = budget_ms
	result["elapsed_ms"] = _elapsed_ms(started_usec)
	result["budget_exceeded"] = result.elapsed_ms >= budget_ms
	return result


func _ensure_typed_runtime_id() -> void:
	if not _typed_runtime_id.is_empty():
		return
	var source := "%s:%d:%d" % [
		ProjectSettings.globalize_path("res://"),
		OS.get_process_id(),
		Time.get_ticks_usec(),
	]
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(source.to_utf8_buffer())
	_typed_runtime_id = hashing.finish().hex_encode().substr(0, 32)


func _typed_action_status() -> Dictionary:
	var loaded := _load_typed_manifest()
	if loaded.has("__error__"):
		return {
			"available": false,
			"reason": loaded.__error__,
			"runtime_id": _typed_runtime_id,
		}
	var manifest: Dictionary = loaded.manifest
	var actions: Array[Dictionary] = []
	for action in manifest.actions:
		actions.append({
			"id": action.id,
			"kind": action.kind,
			"thread": action.thread,
			"target": action.target.duplicate(true),
		})
	var maximum := int(manifest.authority.max_actions)
	return {
		"available": true,
		"schema_version": 1,
		"manifest_id": manifest.manifest_id,
		"manifest_digest": loaded.digest,
		"project_id": _typed_project_id(),
		"session_id": _typed_session_id(),
		"runtime_id": _typed_runtime_id,
		"authority_id": _typed_authority_id(),
		"remaining_budget": maxi(0, maximum - _typed_action_count),
		"actions": actions,
	}


func _execute_typed_action(params: Dictionary) -> Dictionary:
	var reserved := _reserve_typed_action(params)
	if reserved.has("__error__"):
		return reserved
	var boundary := {"reservation_id": reserved.reservation_id}
	var committed := _commit_typed_action({
		"reservation_id": reserved.reservation_id,
		"commit_claim": _direct_typed_commit_claim(params),
	})
	if committed.has("__error__"):
		return committed
	return _finalize_typed_action(boundary)


func _reserve_typed_action(params: Dictionary) -> Dictionary:
	_expire_typed_action_reservation()
	if not _typed_reservation.is_empty():
		return _typed_error("action_in_progress")
	var resolved := _resolve_typed_action(params)
	if resolved.has("__error__"):
		return resolved
	var snapshot := _capture_typed_action_snapshot(resolved.declared)
	if snapshot.has("__error__"):
		return snapshot
	if str(resolved.declared.kind) == "input_action" \
		and bool(snapshot.pressed) == bool(params.action.arguments.pressed):
		return _typed_error("input_state_unchanged")
	if str(resolved.declared.kind) == "set_property" and _typed_values_equal(
		snapshot.value,
		params.action.arguments.value,
		str(resolved.declared.arguments.value.type),
	):
		return _typed_error("setter_effect_unchanged")
	var authority_error := _typed_action_authority_error(resolved.manifest.authority)
	if not authority_error.is_empty():
		return _typed_error(authority_error)
	var reservation_id := _new_typed_reservation_id(str(resolved.declared.id))
	_typed_reservation = {
		"id": reservation_id,
		"created_msec": Time.get_ticks_msec(),
		"params": params.duplicate(true),
		"declared": resolved.declared.duplicate(true),
		"manifest_digest": resolved.digest,
		"snapshot": snapshot,
		"committed": false,
		"rollback_only": false,
	}
	return {"status": "reserved", "reservation_id": reservation_id}


func _commit_typed_action(params: Dictionary) -> Dictionary:
	var reservation_error := _typed_commit_reservation_error(params)
	if not reservation_error.is_empty():
		return _typed_error(reservation_error)
	if bool(_typed_reservation.rollback_only):
		return _typed_error("reservation_rollback_required")
	var resolved := _resolve_typed_action(_typed_reservation.params)
	if resolved.has("__error__"):
		_clear_typed_reservation(false)
		return resolved
	if resolved.digest != _typed_reservation.manifest_digest \
		or resolved.declared != _typed_reservation.declared:
		_clear_typed_reservation(false)
		return _typed_error("reservation_contract_drift")
	var authority_error := _typed_action_authority_error(resolved.manifest.authority)
	if not authority_error.is_empty():
		_clear_typed_reservation(false)
		return _typed_error(authority_error)
	var current := _capture_typed_action_snapshot(resolved.declared)
	if current.has("__error__"):
		_clear_typed_reservation(false)
		return current
	if not _typed_snapshots_match(
		resolved.declared,
		current,
		_typed_reservation.snapshot,
	):
		_clear_typed_reservation(false)
		return _typed_error("target_drift_before_commit")
	var arguments: Dictionary = _typed_reservation.params.action.arguments
	var applied := (
		_apply_typed_input_action(resolved.declared, arguments, _typed_reservation.snapshot)
		if str(resolved.declared.kind) == "input_action"
		else _apply_typed_property_action(
			resolved.declared,
			arguments,
			_typed_reservation.snapshot,
		)
	)
	if applied.has("__error__"):
		if "rollback_failed" in str(applied.__error__):
			# Keep ownership so frame processing can continue fail-closed rollback attempts.
			_typed_reservation.committed = true
			_typed_reservation.rollback_only = true
		else:
			_clear_typed_reservation(false)
		return applied
	_typed_reservation.committed = true
	_typed_reservation.commit_claim = params.commit_claim.duplicate(true)
	_typed_reservation.readback = applied.readback
	return {
		"status": "pending_commit",
		"reservation_id": _typed_reservation.id,
	}


func _finalize_typed_action(params: Dictionary) -> Dictionary:
	var reservation_error := _typed_reservation_error(params)
	if not reservation_error.is_empty():
		return _typed_error(reservation_error)
	if bool(_typed_reservation.rollback_only):
		return _typed_error("reservation_rollback_required")
	if not bool(_typed_reservation.committed):
		return _typed_error("reservation_not_committed")
	var resolved := _resolve_typed_action(_typed_reservation.params)
	if resolved.has("__error__"):
		_clear_typed_reservation(true)
		return resolved
	var arguments: Dictionary = _typed_reservation.params.action.arguments
	var current := _capture_typed_action_snapshot(resolved.declared)
	if current.has("__error__"):
		_clear_typed_reservation(true)
		return current
	if str(resolved.declared.kind) == "set_property" and not _typed_property_identities_match(
		current,
		_typed_reservation.snapshot,
	):
		_clear_typed_reservation(true)
		return _typed_error("target_identity_drift_before_readback")
	var measured := _measure_typed_action_effect(resolved.declared, arguments)
	if measured.has("__error__"):
		_clear_typed_reservation(true)
		return measured
	if str(resolved.declared.kind) == "set_property" and (
		not measured.has("post_identity")
		or not _typed_property_identities_match(
			measured.post_identity,
			_typed_reservation.snapshot,
		)
	):
		_clear_typed_reservation(true)
		return _typed_error("target_identity_drift_during_readback")
	var authority_error := _typed_action_authority_error(resolved.manifest.authority)
	if not authority_error.is_empty():
		_clear_typed_reservation(true)
		return _typed_error(authority_error)
	_commit_typed_action_authority()
	var maximum := int(resolved.manifest.authority.max_actions)
	var result := {
		"status": "applied",
		"schema_version": 1,
		"manifest_id": resolved.manifest.manifest_id,
		"manifest_digest": resolved.digest,
		"action_id": resolved.declared.id,
		"kind": resolved.declared.kind,
		"target": resolved.declared.target.duplicate(true),
		"readback": measured.readback,
		"budget": {
			"used": _typed_action_count,
			"remaining": maxi(0, maximum - _typed_action_count),
			"limit": maximum,
		},
	}
	_clear_typed_reservation(false)
	return result


func _rollback_typed_action(params: Dictionary) -> Dictionary:
	var reservation_error := _typed_reservation_error(params)
	if not reservation_error.is_empty():
		return _typed_error(reservation_error)
	var rollback_error := _clear_typed_reservation(true)
	if not rollback_error.is_empty():
		return _typed_error(rollback_error)
	return {"status": "rolled_back"}


func _resolve_typed_action(params: Dictionary) -> Dictionary:
	_ensure_typed_runtime_id()
	var request_error := _validate_typed_action_request(params)
	if not request_error.is_empty():
		return _typed_error(request_error)
	if OS.get_thread_caller_id() != OS.get_main_thread_id():
		return _typed_error("main_thread_mismatch")
	var loaded := _load_typed_manifest()
	if loaded.has("__error__"):
		return loaded
	var manifest: Dictionary = loaded.manifest
	if str(params.project_id) != _typed_project_id():
		return _typed_error("project_identity_mismatch")
	if str(params.session_id) != _typed_session_id():
		return _typed_error("session_identity_mismatch")
	if str(params.runtime_id) != _typed_runtime_id:
		return _typed_error("runtime_identity_mismatch")
	if str(params.authority_id) != _typed_authority_id():
		return _typed_error("authority_mismatch")
	if str(params.manifest_id) != str(manifest.manifest_id):
		return _typed_error("manifest_identity_mismatch")
	if str(params.manifest_digest) != str(loaded.digest):
		return _typed_error("manifest_digest_mismatch")
	var requested: Dictionary = params.action
	var declared := _find_declared_action(manifest, str(requested.id))
	if declared.is_empty():
		return _typed_error("unknown_action")
	if str(declared.kind) != str(requested.kind) or declared.target != requested.target:
		return _typed_error("action_contract_mismatch")
	if str(declared.thread) == "physics":
		return _typed_error("physics_thread_unavailable")
	if str(declared.thread) != "main":
		return _typed_error("thread_owner_mismatch")
	var argument_error := _validate_typed_action_arguments(declared, requested.arguments)
	if not argument_error.is_empty():
		return _typed_error(argument_error)
	return {
		"manifest": manifest,
		"digest": loaded.digest,
		"declared": declared,
	}


func _load_typed_manifest() -> Dictionary:
	var path_error := _typed_path_error(TYPED_ACTION_MANIFEST_PATH)
	if not path_error.is_empty():
		return _typed_error(path_error)
	if not FileAccess.file_exists(TYPED_ACTION_MANIFEST_PATH):
		return _typed_error("manifest_absent")
	var size := FileAccess.get_size(TYPED_ACTION_MANIFEST_PATH)
	if size < 1 or size > MAX_TYPED_ACTION_MANIFEST_BYTES:
		return _typed_error("manifest_size_invalid")
	var digest := FileAccess.get_sha256(TYPED_ACTION_MANIFEST_PATH)
	if digest.is_empty():
		return _typed_error("manifest_digest_unavailable")
	if not _typed_manifest_digest.is_empty() and digest != _typed_manifest_digest:
		return _typed_error("manifest_drift")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(TYPED_ACTION_MANIFEST_PATH))
	if not parsed is Dictionary:
		return _typed_error("manifest_json_invalid")
	var manifest: Dictionary = parsed
	var shape_error := _validate_typed_manifest(manifest)
	if not shape_error.is_empty():
		return _typed_error(shape_error)
	var identity_error := _validate_typed_manifest_identity(manifest)
	if not identity_error.is_empty():
		return _typed_error(identity_error)
	if _typed_manifest_digest.is_empty():
		_typed_manifest_digest = digest
		_typed_manifest = manifest.duplicate(true)
		_typed_action_count = 0
		_typed_rate_count = 0
		_typed_rate_window_start_msec = Time.get_ticks_msec()
	elif manifest != _typed_manifest:
		return _typed_error("manifest_replacement")
	return {"manifest": _typed_manifest, "digest": _typed_manifest_digest}


func _validate_typed_manifest(manifest: Dictionary) -> String:
	if not _keys_exact(manifest, [
		"schema_version", "manifest_id", "project_id", "session_id", "authority", "actions",
	]):
		return "manifest_shape_invalid"
	if not _is_integer_number(manifest.schema_version) or int(manifest.schema_version) != 1:
		return "manifest_version_unsupported"
	for field in ["manifest_id", "project_id", "session_id"]:
		if not manifest[field] is String or not _valid_identity(str(manifest[field])):
			return "manifest_identity_invalid"
	if not manifest.authority is Dictionary or not _keys_exact(
		manifest.authority, ["id", "max_actions", "rate_limit"]
	):
		return "manifest_shape_invalid"
	var authority: Dictionary = manifest.authority
	if not authority.id is String or not _valid_identity(str(authority.id)):
		return "manifest_identity_invalid"
	if not _is_integer_number(authority.max_actions) or int(authority.max_actions) < 1 or int(authority.max_actions) > 10000:
		return "manifest_budget_invalid"
	if not authority.rate_limit is Dictionary or not _keys_exact(
		authority.rate_limit, ["max_actions", "window_msec"]
	):
		return "manifest_shape_invalid"
	var rate: Dictionary = authority.rate_limit
	if not _is_integer_number(rate.max_actions) or int(rate.max_actions) < 1 or int(rate.max_actions) > 100:
		return "manifest_rate_invalid"
	if not _is_integer_number(rate.window_msec) or int(rate.window_msec) < 10 or int(rate.window_msec) > 60000:
		return "manifest_rate_invalid"
	if not manifest.actions is Array or manifest.actions.is_empty() or manifest.actions.size() > 64:
		return "manifest_actions_invalid"
	var ids := {}
	for value in manifest.actions:
		if not value is Dictionary:
			return "manifest_action_invalid"
		var action: Dictionary = value
		var action_error := _validate_typed_manifest_action(action)
		if not action_error.is_empty():
			return action_error
		if ids.has(str(action.id)):
			return "manifest_action_duplicate"
		ids[str(action.id)] = true
	return ""


func _validate_typed_manifest_action(action: Dictionary) -> String:
	if not _keys_exact(action, ["id", "kind", "thread", "target", "arguments", "readback"]):
		return "manifest_action_invalid"
	if not action.id is String or not _valid_identity(str(action.id)) \
		or not action.kind is String or not action.thread is String \
		or not action.target is Dictionary:
		return "manifest_action_invalid"
	if str(action.thread) not in ["main", "physics"]:
		return "manifest_action_invalid"
	if not _selector_values_allowed(str(action.id), action.target):
		return "forbidden_surface"
	if str(action.kind) == "input_action":
		if not _keys_exact(action.target, ["action"]):
			return "manifest_action_invalid"
		if not action.target.action is String or not _valid_identity(str(action.target.action)):
			return "manifest_action_invalid"
		if not action.arguments is Dictionary or not _keys_exact(
			action.arguments, ["pressed", "strength"]
		):
			return "manifest_action_invalid"
		if not action.arguments.pressed is Array or action.arguments.pressed.is_empty() or action.arguments.pressed.size() > 2:
			return "manifest_action_invalid"
		for pressed in action.arguments.pressed:
			if not pressed is bool:
				return "manifest_action_invalid"
		if not _array_values_unique(action.arguments.pressed):
			return "manifest_action_invalid"
		if not action.arguments.strength is Dictionary or not _keys_exact(
			action.arguments.strength, ["minimum", "maximum"]
		):
			return "manifest_action_invalid"
		var minimum = action.arguments.strength.minimum
		var maximum = action.arguments.strength.maximum
		if not _is_number(minimum) or not _is_number(maximum):
			return "manifest_action_invalid"
		if float(minimum) < 0.0 or float(maximum) > 1.0 or float(minimum) > float(maximum):
			return "manifest_action_invalid"
		if not action.readback is Dictionary or not _keys_exact(action.readback, ["kind"]):
			return "manifest_action_invalid"
		if str(action.readback.kind) != "input_action":
			return "manifest_action_invalid"
		return ""
	if str(action.kind) == "set_property":
		if not _keys_exact(action.target, [
			"node_path", "node_type", "script_path", "script_sha256", "property",
		]):
			return "manifest_action_invalid"
		if not action.target.node_path is String or not _valid_node_path(str(action.target.node_path)):
			return "manifest_action_invalid"
		if not action.target.script_path is String \
			or not _valid_script_path(str(action.target.script_path)):
			return "manifest_action_invalid"
		if not action.target.script_sha256 is String \
			or not _valid_digest(str(action.target.script_sha256)):
			return "manifest_action_invalid"
		if not action.target.node_type is String \
			or not _valid_identity(str(action.target.node_type)) \
			or not action.target.property is String \
			or not _valid_identity(str(action.target.property)):
			return "manifest_action_invalid"
		if not action.arguments is Dictionary or not _keys_exact(action.arguments, ["value"]):
			return "manifest_action_invalid"
		if not action.arguments.value is Dictionary:
			return "manifest_action_invalid"
		var value_error := _validate_value_contract(action.arguments.value)
		if not value_error.is_empty():
			return value_error
		if not action.readback is Dictionary or not _keys_exact(
			action.readback, ["kind", "node_path", "property"]
		):
			return "manifest_action_invalid"
		if not action.readback.kind is String \
			or str(action.readback.kind) != "property" \
			or not action.readback.node_path is String \
			or not _valid_node_path(str(action.readback.node_path)) \
			or str(action.readback.node_path) != str(action.target.node_path) \
			or not action.readback.property is String \
			or str(action.readback.property) != str(action.target.property):
			return "manifest_action_invalid"
		return ""
	return "manifest_action_kind_invalid"


func _validate_value_contract(contract: Dictionary) -> String:
	if not contract.get("type") is String:
		return "manifest_action_invalid"
	var kind := str(contract.get("type", ""))
	if kind == "boolean":
		return "" if _keys_exact(contract, ["type"]) else "manifest_action_invalid"
	if kind in ["integer", "number"]:
		if not _keys_exact(contract, ["type", "minimum", "maximum"]):
			return "manifest_action_invalid"
		if not _is_number(contract.minimum) or not _is_number(contract.maximum):
			return "manifest_action_invalid"
		if float(contract.minimum) < -1000000.0 or float(contract.maximum) > 1000000.0 or float(contract.minimum) > float(contract.maximum):
			return "manifest_action_invalid"
		return ""
	if kind == "string":
		if not _keys_exact(contract, ["type", "enum"]) or not contract.enum is Array:
			return "manifest_action_invalid"
		if contract.enum.is_empty() or contract.enum.size() > 32:
			return "manifest_action_invalid"
		for value in contract.enum:
			if not value is String or str(value).length() > 128:
				return "manifest_action_invalid"
		if not _array_values_unique(contract.enum):
			return "manifest_action_invalid"
		return ""
	return "manifest_action_invalid"


func _validate_typed_manifest_identity(manifest: Dictionary) -> String:
	if _typed_project_id().is_empty() or str(manifest.project_id) != _typed_project_id():
		return "project_identity_mismatch"
	if _typed_session_id().is_empty() or str(manifest.session_id) != _typed_session_id():
		return "session_identity_mismatch"
	if _typed_authority_id().is_empty() or str(manifest.authority.id) != _typed_authority_id():
		return "authority_mismatch"
	return ""


func _validate_typed_action_request(params: Dictionary) -> String:
	if not _keys_exact(params, TYPED_ACTION_REQUEST_KEYS):
		return "request_shape_invalid"
	for field in ["project_id", "session_id", "runtime_id", "authority_id", "manifest_id"]:
		if not params[field] is String or not _valid_identity(str(params[field])):
			return "request_identity_invalid"
	if not params.manifest_digest is String or not _valid_digest(str(params.manifest_digest)):
		return "request_digest_invalid"
	if not params.action is Dictionary:
		return "action_shape_invalid"
	var action: Dictionary = params.action
	if not _keys_exact(action, ["id", "kind", "target", "arguments"]):
		return "action_shape_invalid"
	if not action.id is String or not _valid_identity(str(action.id)) \
		or not action.kind is String or not action.target is Dictionary \
		or not action.arguments is Dictionary:
		return "action_shape_invalid"
	if str(action.kind) == "input_action":
		if not _keys_exact(action.target, ["action"]) or not _keys_exact(action.arguments, ["pressed", "strength"]):
			return "action_shape_invalid"
		if not action.target.action is String or not _valid_identity(str(action.target.action)):
			return "action_shape_invalid"
		if not action.arguments.pressed is bool or not _is_number(action.arguments.strength):
			return "argument_type_mismatch"
		return ""
	if str(action.kind) == "set_property":
		if not _keys_exact(action.target, [
			"node_path", "node_type", "script_path", "script_sha256", "property",
		]) or not _keys_exact(action.arguments, ["value"]):
			return "action_shape_invalid"
		if not action.target.node_path is String \
			or not _valid_node_path(str(action.target.node_path)) \
			or not action.target.node_type is String \
			or not _valid_identity(str(action.target.node_type)) \
			or not action.target.script_path is String \
			or not _valid_script_path(str(action.target.script_path)) \
			or not action.target.script_sha256 is String \
			or not _valid_digest(str(action.target.script_sha256)) \
			or not action.target.property is String \
			or not _valid_identity(str(action.target.property)):
			return "action_shape_invalid"
		if not _json_scalar(action.arguments.value):
			return "argument_type_mismatch"
		return ""
	return "unknown_action_kind"


func _validate_typed_action_arguments(declared: Dictionary, arguments: Dictionary) -> String:
	if str(declared.kind) == "input_action":
		if arguments.pressed not in declared.arguments.pressed:
			return "argument_not_allowed"
		var strength := float(arguments.strength)
		if strength < float(declared.arguments.strength.minimum) or strength > float(declared.arguments.strength.maximum):
			return "argument_out_of_bounds"
		return ""
	var value = arguments.value
	var contract: Dictionary = declared.arguments.value
	if not _matches_value_type(value, str(contract.type)):
		return "argument_type_mismatch"
	if str(contract.type) in ["integer", "number"]:
		if float(value) < float(contract.minimum) or float(value) > float(contract.maximum):
			return "argument_out_of_bounds"
	elif str(contract.type) == "string" and value not in contract.enum:
		return "argument_not_allowed"
	return ""


func _typed_action_authority_error(authority: Dictionary) -> String:
	if _typed_action_count >= int(authority.max_actions):
		return "action_budget_exhausted"
	var now := Time.get_ticks_msec()
	var window_msec := int(authority.rate_limit.window_msec)
	if _typed_rate_window_start_msec == 0 or now - _typed_rate_window_start_msec >= window_msec:
		_typed_rate_window_start_msec = now
		_typed_rate_count = 0
	if _typed_rate_count >= int(authority.rate_limit.max_actions):
		return "rate_limit_exceeded"
	return ""


func _commit_typed_action_authority() -> void:
	_typed_action_count += 1
	_typed_rate_count += 1


func _apply_typed_input_action(
	declared: Dictionary,
	arguments: Dictionary,
	snapshot: Dictionary,
) -> Dictionary:
	var action := StringName(str(declared.target.action))
	if bool(arguments.pressed):
		Input.action_press(action, float(arguments.strength))
	else:
		Input.action_release(action)
	var measured := _measure_typed_action_effect(declared, arguments)
	if measured.has("__error__"):
		var rollback_error := _restore_typed_action_snapshot(declared, snapshot)
		if not rollback_error.is_empty():
			return _typed_error("rollback_failed")
		return measured
	return measured


func _apply_typed_property_action(
	declared: Dictionary,
	arguments: Dictionary,
	snapshot: Dictionary,
) -> Dictionary:
	# Re-resolve and hash immediately before the only property mutation.
	var before := _capture_typed_action_snapshot(declared)
	if before.has("__error__"):
		return before
	if not _typed_snapshots_match(declared, before, snapshot):
		return _typed_error("target_drift_before_commit")
	var node: Node = before.node
	node.set(str(declared.target.property), arguments.value)
	# Recapture physical node/script identity and SHA immediately after mutation.
	var after := _capture_typed_action_snapshot(declared)
	if after.has("__error__"):
		var rollback_error := _restore_typed_action_snapshot(declared, snapshot)
		if not rollback_error.is_empty():
			return _typed_error("rollback_failed")
		return after
	if not _typed_property_identities_match(after, snapshot):
		var rollback_error := _restore_typed_action_snapshot(declared, snapshot)
		if not rollback_error.is_empty():
			return _typed_error("rollback_failed")
		return _typed_error("target_identity_drift_after_commit")
	if not _typed_values_equal(
		after.value,
		arguments.value,
		str(declared.arguments.value.type),
	):
		var rollback_error := _restore_typed_action_snapshot(declared, snapshot)
		if not rollback_error.is_empty():
			return _typed_error("rollback_failed")
		return _typed_error("setter_effect_mismatch")
	return {"readback": {
		"kind": "property",
		"node_path": after.node_path,
		"node_type": after.node_type,
		"property": after.property,
		"value": after.value,
		"script_sha256": after.script_sha256,
	}}


func _measure_typed_action_effect(declared: Dictionary, arguments: Dictionary) -> Dictionary:
	if str(declared.kind) == "input_action":
		var action := StringName(str(declared.target.action))
		if not InputMap.has_action(action):
			return _typed_error("target_action_missing")
		var pressed := Input.is_action_pressed(action)
		var strength := Input.get_action_strength(action)
		var expected_strength := float(arguments.strength) if bool(arguments.pressed) else 0.0
		if pressed != bool(arguments.pressed) or strength != expected_strength:
			return _typed_error("setter_effect_mismatch")
		return {"readback": {
			"kind": "input_action",
			"action": str(action),
			"pressed": pressed,
			"strength": strength,
		}}
	var before := _capture_typed_property_identity(declared)
	if before.has("__error__"):
		return before
	var measured = before.node.get(str(declared.target.property))
	var after := _capture_typed_property_identity(declared)
	if after.has("__error__") or not _typed_property_identities_match(after, before):
		return _typed_error("target_identity_drift_during_readback")
	if not _typed_values_equal(measured, arguments.value, str(declared.arguments.value.type)):
		return _typed_error("setter_effect_mismatch")
	return {
		"post_identity": after,
		"readback": {
			"kind": "property",
			"node_path": after.node_path,
			"node_type": after.node_type,
			"property": str(declared.target.property),
			"value": measured,
			"script_sha256": after.script_sha256,
		},
	}


func _capture_typed_action_snapshot(declared: Dictionary) -> Dictionary:
	if str(declared.kind) == "input_action":
		var action := StringName(str(declared.target.action))
		if not InputMap.has_action(action):
			return _typed_error("target_action_missing")
		return {
			"kind": "input_action",
			"action": str(action),
			"pressed": Input.is_action_pressed(action),
			"strength": Input.get_action_strength(action),
		}
	var target := _capture_typed_property_identity(declared)
	if target.has("__error__"):
		return target
	var property_name := str(declared.target.property)
	var value = target.node.get(property_name)
	if not _matches_value_type(value, str(declared.arguments.value.type)):
		return _typed_error("target_type_drift")
	target.value = value
	return target


func _capture_typed_property_identity(declared: Dictionary) -> Dictionary:
	var target := _resolve_typed_property_target(declared)
	if target.has("__error__"):
		return target
	var node: Node = target.node
	return {
		"kind": "set_property",
		"node": node,
		"instance_id": node.get_instance_id(),
		"parent": node.get_parent(),
		"sibling_index": node.get_index(),
		"node_name": node.name,
		"node_path": str(node.get_path()),
		"node_type": node.get_class(),
		"script": target.script,
		"script_instance_id": target.script_instance_id,
		"script_path": str(declared.target.script_path),
		"script_sha256": target.script_sha256,
		"property": str(declared.target.property),
	}


func _resolve_typed_property_target(declared: Dictionary) -> Dictionary:
	var target: Dictionary = declared.target
	var script_path := str(target.script_path)
	var path_error := _typed_path_error(script_path)
	if not path_error.is_empty():
		return _typed_error("script_target_reparse")
	var script_sha256 := FileAccess.get_sha256(script_path)
	if script_sha256 != str(target.script_sha256):
		return _typed_error("target_script_drift")
	var node := get_node_or_null(NodePath(str(target.node_path)))
	if node == null:
		return _typed_error("target_missing")
	if node.get_class() != str(target.node_type):
		return _typed_error("target_type_drift")
	var script = node.get_script()
	if script == null or str(script.resource_path) != script_path:
		return _typed_error("target_script_drift")
	if not _has_property(node, str(target.property)):
		return _typed_error("target_property_missing")
	return {
		"node": node,
		"script": script,
		"script_instance_id": script.get_instance_id(),
		"script_sha256": script_sha256,
	}


func _typed_snapshots_match(
	declared: Dictionary,
	current: Dictionary,
	reserved: Dictionary,
) -> bool:
	if current.get("kind") != reserved.get("kind"):
		return false
	if current.kind == "input_action":
		return current.action == reserved.action \
			and current.pressed == reserved.pressed \
			and current.strength == reserved.strength
	return _typed_property_identities_match(current, reserved) \
		and _typed_values_equal(
			current.value,
			reserved.value,
			str(declared.arguments.value.type),
		)


func _typed_property_identities_match(current: Dictionary, reserved: Dictionary) -> bool:
	return current.node == reserved.node \
		and current.instance_id == reserved.instance_id \
		and current.parent == reserved.parent \
		and current.sibling_index == reserved.sibling_index \
		and current.node_name == reserved.node_name \
		and current.node_path == reserved.node_path \
		and current.node_type == reserved.node_type \
		and current.script == reserved.script \
		and current.script_instance_id == reserved.script_instance_id \
		and current.script_path == reserved.script_path \
		and current.script_sha256 == reserved.script_sha256 \
		and current.property == reserved.property


func _restore_typed_action_snapshot(declared: Dictionary, snapshot: Dictionary) -> String:
	if snapshot.kind == "input_action":
		var action := StringName(str(snapshot.action))
		if not InputMap.has_action(action):
			return "rollback_target_missing"
		if bool(snapshot.pressed):
			Input.action_press(action, float(snapshot.strength))
		else:
			Input.action_release(action)
		if Input.is_action_pressed(action) != bool(snapshot.pressed) \
			or Input.get_action_strength(action) != float(snapshot.strength):
			return "rollback_effect_mismatch"
		return ""
	var node = snapshot.node
	var parent = snapshot.parent
	if not is_instance_valid(node) or node.get_instance_id() != int(snapshot.instance_id) \
		or not is_instance_valid(parent):
		return "rollback_target_drift"
	var script = node.get_script()
	if script == null or script != snapshot.script \
		or script.get_instance_id() != int(snapshot.script_instance_id) \
		or str(script.resource_path) != str(snapshot.script_path):
		return "rollback_target_drift"
	var structure_error := _restore_typed_property_structure(node, parent, snapshot)
	if not structure_error.is_empty():
		return structure_error
	node.set(str(snapshot.property), snapshot.value)
	structure_error = _restore_typed_property_structure(node, parent, snapshot)
	if not structure_error.is_empty():
		return structure_error
	var measured = node.get(str(snapshot.property))
	structure_error = _restore_typed_property_structure(node, parent, snapshot)
	if not structure_error.is_empty():
		return structure_error
	if not _typed_values_equal(
		measured,
		snapshot.value,
		str(declared.arguments.value.type),
	):
		return "rollback_effect_mismatch"
	return ""


func _restore_typed_property_structure(node: Node, parent: Node, snapshot: Dictionary) -> String:
	var current := get_node_or_null(NodePath(str(snapshot.node_path)))
	if current != node and current != null:
		var current_script = current.get_script()
		if current.get_class() != str(snapshot.node_type) \
			or current_script == null \
			or str(current_script.resource_path) != str(snapshot.script_path):
			return "rollback_target_drift"
		var current_parent = current.get_parent()
		if current_parent == null:
			return "rollback_target_drift"
		current_parent.remove_child(current)
		current.queue_free()
	if node.get_parent() != parent:
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.name = snapshot.node_name
		parent.add_child(node)
	else:
		node.name = snapshot.node_name
	var sibling_index := int(snapshot.sibling_index)
	if sibling_index < 0 or sibling_index >= parent.get_child_count():
		return "rollback_structure_mismatch"
	parent.move_child(node, sibling_index)
	var node_script = node.get_script()
	if node.get_instance_id() != int(snapshot.instance_id) \
		or node.get_parent() != parent \
		or node.get_index() != sibling_index \
		or node.name != snapshot.node_name \
		or str(node.get_path()) != str(snapshot.node_path) \
		or node.get_class() != str(snapshot.node_type) \
		or node_script == null \
		or node_script != snapshot.script \
		or node_script.get_instance_id() != int(snapshot.script_instance_id) \
		or str(node_script.resource_path) != str(snapshot.script_path) \
		or not _has_property(node, str(snapshot.property)):
		return "rollback_structure_mismatch"
	return ""


func _typed_values_equal(actual, expected, expected_type: String) -> bool:
	if not _matches_value_type(actual, expected_type) \
		or not _matches_value_type(expected, expected_type):
		return false
	if expected_type == "integer":
		return int(actual) == int(expected)
	if expected_type == "number":
		return float(actual) == float(expected)
	return actual == expected


func _typed_reservation_error(params: Dictionary) -> String:
	_expire_typed_action_reservation()
	if not _keys_exact(params, ["reservation_id"]) \
		or not params.reservation_id is String \
		or not _valid_identity(str(params.reservation_id)):
		return "reservation_shape_invalid"
	if _typed_reservation.is_empty():
		return "reservation_missing"
	if str(params.reservation_id) != str(_typed_reservation.id):
		return "reservation_identity_mismatch"
	return ""


func _typed_commit_reservation_error(params: Dictionary) -> String:
	if not _keys_exact(params, ["reservation_id", "commit_claim"]):
		return "commit_claim_shape_invalid"
	var reservation_error := _typed_reservation_error({
		"reservation_id": params.get("reservation_id", ""),
	})
	if not reservation_error.is_empty():
		return reservation_error
	if not params.commit_claim is Dictionary:
		return "commit_claim_shape_invalid"
	var claim: Dictionary = params.commit_claim
	if not _keys_exact(claim, TYPED_ACTION_COMMIT_CLAIM_KEYS):
		return "commit_claim_shape_invalid"
	if not claim.claim_id is String or not _valid_claim_id(str(claim.claim_id)) \
		or not claim.job_id is String or not _valid_identity(str(claim.job_id)):
		return "commit_claim_shape_invalid"
	for field in [
		"project_id", "session_id", "runtime_id", "authority_id", "manifest_id",
	]:
		if not claim[field] is String or not _valid_identity(str(claim[field])):
			return "commit_claim_shape_invalid"
	if not claim.manifest_digest is String or not _valid_digest(str(claim.manifest_digest)) \
		or not claim.action_id is String or not _valid_identity(str(claim.action_id)):
		return "commit_claim_shape_invalid"
	var request: Dictionary = _typed_reservation.params
	if str(claim.project_id) != str(request.project_id) \
		or str(claim.session_id) != str(request.session_id) \
		or str(claim.runtime_id) != str(request.runtime_id) \
		or str(claim.authority_id) != str(request.authority_id) \
		or str(claim.manifest_id) != str(request.manifest_id) \
		or str(claim.manifest_digest) != str(request.manifest_digest) \
		or str(claim.action_id) != str(request.action.id):
		return "commit_claim_identity_mismatch"
	return ""


func _direct_typed_commit_claim(params: Dictionary) -> Dictionary:
	return {
		"claim_id": _new_typed_reservation_id(str(params.get("action", {}).get("id", ""))),
		"job_id": "direct-runtime-call",
		"project_id": params.get("project_id", ""),
		"session_id": params.get("session_id", ""),
		"runtime_id": params.get("runtime_id", ""),
		"authority_id": params.get("authority_id", ""),
		"manifest_id": params.get("manifest_id", ""),
		"manifest_digest": params.get("manifest_digest", ""),
		"action_id": params.get("action", {}).get("id", ""),
	}


func _clear_typed_reservation(rollback: bool) -> String:
	if _typed_reservation.is_empty():
		return ""
	if rollback and bool(_typed_reservation.get("committed", false)):
		var rollback_error := _restore_typed_action_snapshot(
			_typed_reservation.declared,
			_typed_reservation.snapshot,
		)
		if not rollback_error.is_empty():
			return rollback_error
	_typed_reservation.clear()
	return ""


func _expire_typed_action_reservation() -> void:
	if _typed_reservation.is_empty():
		return
	var age := Time.get_ticks_msec() - int(_typed_reservation.created_msec)
	if age >= TYPED_ACTION_RESERVATION_TTL_MSEC:
		_clear_typed_reservation(true)


func _new_typed_reservation_id(action_id: String) -> String:
	var source := "%s:%s:%d" % [_typed_runtime_id, action_id, Time.get_ticks_usec()]
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(source.to_utf8_buffer())
	return hashing.finish().hex_encode().substr(0, 32)


func _find_declared_action(manifest: Dictionary, action_id: String) -> Dictionary:
	for value in manifest.actions:
		if str(value.id) == action_id:
			return value
	return {}


func _typed_path_error(path: String) -> String:
	if not path.begins_with("res://") or ".." in path or path.contains("\\"):
		return "manifest_path_escape"
	var relative := path.trim_prefix("res://")
	var parts := relative.split("/", false)
	var current_path := "res://"
	for part in parts:
		var directory := DirAccess.open(current_path)
		if directory == null:
			return "" if part == parts[-1] else "manifest_path_unavailable"
		if directory.is_link(part):
			return "manifest_path_reparse"
		current_path = current_path.path_join(part)
	return ""


func _keys_exact(value: Dictionary, required: Array) -> bool:
	if value.size() != required.size():
		return false
	for key in required:
		if not value.has(key):
			return false
	return true


func _array_values_unique(values: Array) -> bool:
	for index in range(values.size()):
		for prior in range(index):
			if values[index] == values[prior]:
				return false
	return true


func _valid_node_path(value: String) -> bool:
	if value.length() > 500:
		return false
	var pattern := RegEx.new()
	pattern.compile("^/root/[A-Za-z0-9_./:-]+$")
	return pattern.search(value) != null


func _valid_script_path(value: String) -> bool:
	if value.length() > 500:
		return false
	var pattern := RegEx.new()
	pattern.compile("^res://[A-Za-z0-9_./-]+[.]gd$")
	return pattern.search(value) != null


func _valid_identity(value: String) -> bool:
	if value.is_empty() or value.length() > 128:
		return false
	var pattern := RegEx.new()
	pattern.compile("^[A-Za-z0-9][A-Za-z0-9._:-]*$")
	return pattern.search(value) != null


func _valid_digest(value: String) -> bool:
	if value.length() != 64:
		return false
	var pattern := RegEx.new()
	pattern.compile("^[0-9a-f]{64}$")
	return pattern.search(value) != null


func _valid_claim_id(value: String) -> bool:
	if value.length() != 32:
		return false
	var pattern := RegEx.new()
	pattern.compile("^[0-9a-f]{32}$")
	return pattern.search(value) != null


func _selector_values_allowed(action_id: String, target: Dictionary) -> bool:
	var values := [action_id]
	for field in target:
		var value = target[field]
		# A valid script path binds provenance; it does not select an executable surface.
		# Shape, project containment, digest and the node's actual script are checked separately.
		if field == "script_path" and value is String and _valid_script_path(value):
			continue
		values.append(value)
	for value in values:
		var lowered := str(value).to_lower()
		for term in FORBIDDEN_ACTION_SELECTOR_TERMS:
			if term in lowered:
				return false
	return true


func _typed_project_id() -> String:
	return str(ProjectSettings.get_setting("dcc_mcp/playtest/project_id", ""))


func _typed_session_id() -> String:
	var operator_value := OS.get_environment("DCC_MCP_GODOT_PLAYTEST_SESSION_ID")
	return operator_value if not operator_value.is_empty() else str(
		ProjectSettings.get_setting("dcc_mcp/playtest/session_id", "")
	)


func _typed_authority_id() -> String:
	var operator_value := OS.get_environment("DCC_MCP_GODOT_PLAYTEST_AUTHORITY_ID")
	return operator_value if not operator_value.is_empty() else str(
		ProjectSettings.get_setting("dcc_mcp/playtest/authority_id", "")
	)


func _is_number(value) -> bool:
	return value is int or value is float


func _is_integer_number(value) -> bool:
	return value is int or (value is float and is_equal_approx(value, round(value)))


func _json_scalar(value) -> bool:
	return value is bool or value is int or value is float or value is String


func _matches_value_type(value, expected: String) -> bool:
	if expected == "boolean": return value is bool
	if expected == "integer": return _is_integer_number(value) and not value is bool
	if expected == "number": return _is_number(value) and not value is bool
	if expected == "string": return value is String
	return false


func _typed_error(code: String) -> Dictionary:
	return {"__error__": "typed_action_rejected:%s" % code}


func _screenshot(params: Dictionary) -> Dictionary:
	var path := str(params.get("path", "res://.dcc-mcp/game.png"))
	if not _safe_png_path(path): return _error("Screenshot path must be a .png below res://")
	if not _screenshot_path_is_confined(path): return _error("Screenshot path is under a protected project component")
	# A lexical res:// check is not enough: a symlinked parent directory would
	# make the staging write and the published PNG land outside the project.
	if _path_has_symlink_runtime(path): return _error("Screenshot path must not traverse a symlink")
	var image := get_viewport().get_texture().get_image()
	var format_name := "rgba8" if image.get_format() == Image.FORMAT_RGBA8 else ("rgb8" if image.get_format() == Image.FORMAT_RGB8 else "")
	if format_name.is_empty() or image.has_mipmaps():
		return _error("Game screenshot requires a non-mipmapped RGB8 or RGBA8 viewport image")
	var directory := ProjectSettings.globalize_path(path.get_base_dir())
	var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
	if mkdir_error != OK: return _error("Unable to create game screenshot directory: %s" % error_string(mkdir_error))
	# Godot documents get_data() as a copy. Capture that immutable snapshot while
	# the viewport belongs to this thread; the adapter encodes it after this call.
	var pixels := image.get_data()
	var staging_path := "%s.dcc-mcp-%d.raw" % [path, Time.get_ticks_usec()]
	var staging_file := FileAccess.open(staging_path, FileAccess.WRITE)
	if staging_file == null: return _error("Unable to stage game screenshot pixels")
	staging_file.store_buffer(pixels)
	var write_error := staging_file.get_error()
	staging_file.close()
	if write_error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(staging_path))
		return _error("Unable to stage game screenshot pixels: %s" % error_string(write_error))
	var result := {
		"path": path,
		"width": image.get_width(),
		"height": image.get_height(),
		"__raw_snapshot__": {
			"path": ProjectSettings.globalize_path(staging_path),
			"output_path": ProjectSettings.globalize_path(path),
			"format": format_name,
			"byte_length": pixels.size(),
		},
	}
	result.pixel_sha256 = Evidence.digest(pixels)
	if _is_one_color(pixels, 4 if format_name == "rgba8" else 3): result.one_color = true
	return result


# A screen that shows nothing. Moved by one pixel, it is still the same.
static func _is_one_color(pixels: PackedByteArray, pixel_bytes: int) -> bool:
	return pixels.slice(0, pixel_bytes) == pixels.slice(-pixel_bytes) and pixels.slice(pixel_bytes) == pixels.slice(0, -pixel_bytes)


func _begin_capture_frames(request: Dictionary) -> Dictionary:
	if not _pending_capture_frames.is_empty():
		return _error("capture_frames_busy")
	var params: Dictionary = request.get("params", {})
	var base := str(params.get("path", "res://.dcc-mcp/frames/frame"))
	if not base.begins_with("res://") or ".." in base or "\\" in base:
		return _error("Frame path must remain below res://")
	var count := clampi(int(params.get("count", 1)), 1, MAX_CAPTURE_FRAMES)
	var interval_ms := clampi(int(params.get("interval_ms", 0)), 0, MAX_CAPTURE_INTERVAL_MS)
	var timeout_ms := clampi(
		int(params.get("timeout_ms", DEFAULT_CAPTURE_TIMEOUT_MS)),
		1000,
		MAX_CAPTURE_TIMEOUT_MS,
	)
	_pending_capture_frames = {
		"request_id": request.get("id"),
		"count": count,
		"base": base,
		"next_index": maxi(0, int(params.get("start_index", 0))),
		"interval_ms": interval_ms,
		"timeout_ms": timeout_ms,
		"budget_ms": _main_thread_budget_ms(params),
		"started_usec": Time.get_ticks_usec(),
		"last_capture_usec": 0,
		"last_frame": Engine.get_process_frames(),
		"paths": [],
		"snapshots": [],
		"frames": [],
		"budget_exceeded": false,
	}
	return {"accepted": true}


func _advance_capture_frames() -> void:
	if _pending_capture_frames.is_empty(): return
	var now_usec := Time.get_ticks_usec()
	var started_usec := int(_pending_capture_frames.get("started_usec", now_usec))
	if _elapsed_ms(started_usec) > int(_pending_capture_frames.get("timeout_ms", DEFAULT_CAPTURE_TIMEOUT_MS)):
		_finish_capture_frames(_error("capture_frames_timeout"))
		return
	var frame_id := Engine.get_process_frames()
	if frame_id <= int(_pending_capture_frames.get("last_frame", -1)): return
	var last_capture_usec := int(_pending_capture_frames.get("last_capture_usec", 0))
	if last_capture_usec > 0 and _elapsed_ms(last_capture_usec) < int(_pending_capture_frames.interval_ms): return
	var host_started_usec := Time.get_ticks_usec()
	var path := "%s_%03d.png" % [
		_pending_capture_frames.base,
		int(_pending_capture_frames.next_index),
	]
	var captured := _screenshot({"path": path})
	_pending_capture_frames.last_frame = frame_id
	if captured.has("__error__"):
		_finish_capture_frames(captured)
		return
	var host_elapsed_ms := _elapsed_ms(host_started_usec)
	var interval_ms := 0
	if last_capture_usec > 0:
		interval_ms = _elapsed_ms(last_capture_usec)
	var snapshot: Dictionary = captured.__raw_snapshot__.duplicate(true)
	snapshot["width"] = captured.width
	snapshot["height"] = captured.height
	snapshot["frame_id"] = frame_id
	snapshot["captured_at_usec"] = now_usec
	snapshot["interval_ms"] = interval_ms
	snapshot["host_elapsed_ms"] = host_elapsed_ms
	_pending_capture_frames.paths.append(path)
	_pending_capture_frames.snapshots.append(snapshot)
	_pending_capture_frames.frames.append({
		"pixel_sha256": captured.pixel_sha256,
		"frame_id": frame_id,
		"captured_at_usec": now_usec,
		"interval_ms": interval_ms,
		"host_elapsed_ms": host_elapsed_ms,
	}.merged({"one_color": true} if captured.get("one_color", false) else {}))
	_pending_capture_frames.next_index = int(_pending_capture_frames.next_index) + 1
	_pending_capture_frames.last_capture_usec = now_usec
	_pending_capture_frames.budget_exceeded = (
		bool(_pending_capture_frames.budget_exceeded)
		or host_elapsed_ms > int(_pending_capture_frames.budget_ms)
	)
	if _pending_capture_frames.paths.size() >= int(_pending_capture_frames.count):
		_finish_capture_frames({})


func _finish_capture_frames(result: Dictionary) -> void:
	if _pending_capture_frames.is_empty(): return
	var pending := _pending_capture_frames
	_pending_capture_frames = {}
	if result.has("__error__"):
		_cleanup_screenshot_snapshots(pending.snapshots)
		_send_debugger_response(pending.request_id, result)
		return
	_send_debugger_response(pending.request_id, {
		"paths": pending.paths,
		"count": pending.paths.size(),
		"truncated": false,
		"next_index": null,
		"budget_ms": pending.budget_ms,
		"elapsed_ms": _elapsed_ms(int(pending.started_usec)),
		"budget_exceeded": pending.budget_exceeded,
		"frames": pending.frames,
		"__raw_snapshots__": pending.snapshots,
		"note": "Frames were captured on distinct completed runtime frames; PNG encoding runs in the adapter.",
	})


func _cancel_capture_frames() -> Dictionary:
	if _pending_capture_frames.is_empty():
		return {"cancelled": false, "reason": "no_capture_frames_request"}
	var request_id = _pending_capture_frames.request_id
	_cleanup_screenshot_snapshots(_pending_capture_frames.snapshots)
	_pending_capture_frames = {}
	_send_debugger_response(request_id, {"__error__": "capture_frames_cancelled"})
	return {"cancelled": true}


func _cleanup_screenshot_snapshots(snapshots: Array[Dictionary]) -> void:
	for snapshot in snapshots:
		var raw_path := str(snapshot.get("path", ""))
		if not raw_path.is_empty():
			DirAccess.remove_absolute(raw_path)


func _monitor_properties(params: Dictionary) -> Dictionary:
	var targets: Array = params.get("targets", []).slice(0, MAX_RESULTS)
	var frames := clampi(int(params.get("frames", 1)), 1, MAX_FRAMES)
	var interval := clampi(int(params.get("interval_frames", 1)), 1, 60)
	if targets.size() * frames > MAX_MONITOR_SAMPLES: return _error("targets x frames is limited to %d samples" % MAX_MONITOR_SAMPLES)
	var samples: Array[Dictionary] = []
	var missing := {}
	for index in frames:
		if index > 0: await _wait_frames(interval)
		for target in targets:
			if not target is Dictionary: continue
			var node := _node(target)
			var property_name := str(target.get("property", ""))
			if node == null or not _has_property(node, property_name):
				missing["%s:%s" % [target.get("node_path", ""), property_name]] = true
				continue
			samples.append({"node_path": str(node.get_path()), "property": property_name, "value": _json_value(node.get(property_name)), "frame": Engine.get_process_frames()})
	var result := {"samples": samples, "frame": Engine.get_process_frames()}
	if not missing.is_empty(): result["missing"] = missing.keys()
	return result


func _wait_frames(count: int) -> void:
	for index in count: await get_tree().process_frame


# Wait until the game has seen the last event. Input is delivered on the next
# frame, and code polling in _physics_process needs one physics tick after that.
# Several frames can pass between two ticks, and none runs at time scale zero.
func _wait_input_step() -> void:
	var tick := Engine.get_physics_frames()
	var deadline := Time.get_ticks_msec() + INPUT_STEP_TIMEOUT_MS
	await get_tree().process_frame
	while Engine.get_physics_frames() == tick and Time.get_ticks_msec() < deadline: await get_tree().process_frame


func _simulate_event(item: Dictionary) -> Dictionary:
	match str(item.get("type", "action")):
		"key": return _simulate_key(item)
		"mouse_click": return _simulate_mouse_click(item)
		"mouse_move": return _simulate_mouse_move(item)
	return _simulate_action(item)


# Mark the event, so that a recording can leave the player's own input out.
func _send_input(event: InputEvent) -> void:
	event.set_meta(InputRecorder.TOOL_MARK, true)
	if event is InputEventKey or event is InputEventAction or event is InputEventMouseButton:
		var name := str([event.get_class(), event.get("keycode"), event.get("physical_keycode"), event.get("action"), event.get("button_index")])
		if event.is_pressed(): _held_inputs[name] = event
		else: _held_inputs.erase(name)
	Input.parse_input_event(event)


func _stop_tools() -> void:
	_stop_count += 1
	if _director != null: _director.cancel(_simulate_event)
	for event in _held_inputs.values():
		var release: InputEvent = event.duplicate()
		release.set("pressed", false)
		# Outside the window, so that letting go of the button clicks nothing.
		if release is InputEventMouse:
			release.position = Vector2(-1, -1)
			release.global_position = release.position
		_send_input(release)
	_held_inputs.clear()


func _set_modifiers(event: InputEventWithModifiers, params: Dictionary) -> void:
	for name in ["shift_pressed", "ctrl_pressed", "alt_pressed", "meta_pressed"]: event.set(name, bool(params.get(name, false)))


func _simulate_key(params: Dictionary) -> Dictionary:
	var event := InputEventKey.new()
	event.keycode = int(params.get("keycode", 0))
	event.physical_keycode = int(params.get("physical_keycode", 0))
	event.pressed = bool(params.get("pressed", true))
	event.echo = bool(params.get("echo", false))
	event.unicode = int(params.get("unicode", 0))
	_set_modifiers(event, params)
	_send_input(event)
	return {"simulated": true, "type": "key", "pressed": event.pressed}


func _simulate_mouse_click(params: Dictionary) -> Dictionary:
	var event := InputEventMouseButton.new()
	event.position = _vector2(params.get("position", [0, 0]))
	event.global_position = event.position
	event.button_index = int(params.get("button", MOUSE_BUTTON_LEFT)) as MouseButton
	event.pressed = bool(params.get("pressed", true))
	event.double_click = bool(params.get("double_click", false))
	event.window_id = int(params.get("window_id", 0))
	_set_modifiers(event, params)
	_send_input(event)
	return {"simulated": true, "type": "mouse_click", "position": _json_value(event.position), "pressed": event.pressed}


func _simulate_mouse_move(params: Dictionary) -> Dictionary:
	var event := InputEventMouseMotion.new()
	event.position = _vector2(params.get("position", [0, 0]))
	event.global_position = event.position
	event.relative = _vector2(params.get("relative", [0, 0]))
	event.screen_relative = event.relative
	event.button_mask = int(params.get("button_mask", 0))
	event.window_id = int(params.get("window_id", 0))
	_send_input(event)
	return {"simulated": true, "type": "mouse_move", "position": _json_value(event.position)}


# Send an event instead of only changing the polled state, so that _input() and
# is_action_pressed() agree, as they do with a real key.
func _simulate_action(params: Dictionary) -> Dictionary:
	var action := StringName(str(params.get("action", "")))
	if not InputMap.has_action(action): return _error("Input action not found: %s" % action)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = bool(params.get("pressed", true))
	event.strength = float(params.get("strength", 1.0)) if event.pressed else 0.0
	_send_input(event)
	return {"simulated": true, "type": "action", "action": str(action), "pressed": event.pressed}


# Play events one after the other. Each one is held until the game has seen it,
# plus the delay_ms or delay_frames of the next event.
func _simulate_sequence(params: Dictionary) -> Dictionary:
	var events: Array = params.get("events", [])
	if events.size() > 100: return _error("Input sequence is limited to 100 events")
	var delay_ms := 0
	var delay_frames := 0
	for index in events.size():
		var item = events[index]
		var kind := str(item.get("type", "action")) if item is Dictionary else ""
		if kind not in INPUT_TYPES: return _error("Event %d: type must be one of %s, got \"%s\"" % [index, ", ".join(INPUT_TYPES), kind])
		if kind == "action" and not InputMap.has_action(StringName(str(item.get("action", "")))):
			return _error("Event %d: input action not found: %s" % [index, item.get("action", "")])
		delay_ms += maxi(0, int(item.get("delay_ms", 0)))
		delay_frames += maxi(0, int(item.get("delay_frames", 0)))
	if delay_ms > MAX_INPUT_DELAY_MS or delay_frames > MAX_INPUT_DELAY_FRAMES:
		return _error("Delays are limited to %d ms and %d frames per sequence" % [MAX_INPUT_DELAY_MS, MAX_INPUT_DELAY_FRAMES])
	if _playing_input: return _error("Another input sequence is playing")
	_playing_input = true
	var results: Array[Dictionary] = []
	var stop_count := _stop_count
	for item in events:
		var ready_ms := Time.get_ticks_msec() + int(item.get("delay_ms", 0))
		for index in int(item.get("delay_frames", 0)):
			if stop_count == _stop_count: await get_tree().process_frame
		while Time.get_ticks_msec() < ready_ms and stop_count == _stop_count: await get_tree().process_frame
		if stop_count != _stop_count:
			_playing_input = false
			return _error("Stopped by the user")
		var result := _simulate_event(item)
		result["frame"] = Engine.get_process_frames()
		results.append(result)
		await _wait_input_step()
	_playing_input = false
	return {"simulated": true, "count": results.size(), "results": results}


func _start_recording(params: Dictionary) -> Dictionary:
	var source := str(params.get("source", "all"))
	if source not in ["all", "tools"]: return _error("source must be all or tools")
	_recorder.start(get_window(), source == "tools")
	return {"recording": true, "source": source}


func _stop_recording() -> Dictionary:
	# Input sent just before this call may still be waiting for the next frame.
	Input.flush_buffered_events()
	_recorder.stop()
	return _recorder.report()


func _replay_recording(params: Dictionary) -> Dictionary:
	if _recorder.active: return _error("Stop recording before replay")
	var events: Array = params.get("events", _recorder.events)
	if events.is_empty(): return {"simulated": true, "count": 0, "results": []}
	if events[0] is Dictionary and events[0].has("frame"):
		# With Director on, the replay runs in the background and the runtime
		# status reports its progress. Otherwise the answer waits for the end.
		if _director != null:
			var scheduled := _director.schedule(events, Engine.get_process_frames(), _director_scene())
			return _error(scheduled.error) if scheduled.has("error") else scheduled
		return await _play_recording(events)
	var normalized: Array[Dictionary] = []
	for item in events:
		if not item is Dictionary:
			continue
		var event: Dictionary = item.get("params", item).duplicate(true)
		if item.has("type") and not event.has("type"):
			event["type"] = item.type
		normalized.append(event)
	return await _simulate_sequence({"events": normalized})


func _play_recording(events: Array) -> Dictionary:
	if _playing_input: return _error("Another input sequence is playing")
	var player := DirectorProbe.new()
	var scheduled := player.schedule(events, Engine.get_process_frames(), _director_scene())
	if scheduled.has("error"): return _error(scheduled.error)
	_playing_input = true
	var results: Array[Dictionary] = []
	var emit := func(item: Dictionary) -> void:
		var result := _simulate_event(item)
		result["frame"] = Engine.get_process_frames()
		results.append(result)
	var stop_count := _stop_count
	while player.status().state in ["scheduled", "playing"]:
		await get_tree().process_frame
		if stop_count != _stop_count: player.cancel(emit)
		player.advance(Engine.get_process_frames(), _director_scene(), emit)
	await _wait_input_step()
	_playing_input = false
	return {"simulated": player.status().state == "completed", "state": player.status().state, "count": results.size(), "results": results}


func _find_nodes_by_script(params: Dictionary) -> Dictionary:
	var root := get_tree().current_scene
	if root == null: return _error("Running game has no current scene")
	var script_path := str(params.get("script_path", ""))
	var paths: Array[String] = []
	_collect_nodes(root, func(node): return node.get_script() != null and node.get_script().resource_path == script_path, paths)
	return {"script_path": script_path, "nodes": paths}


func _get_autoload(params: Dictionary) -> Dictionary:
	var name := str(params.get("name", ""))
	var node := get_node_or_null("/root/%s" % name)
	if node == null: return _error("Autoload not found: %s" % name)
	return {"name": name, "snapshot": _snapshot(node, 0), "properties": _get_node_properties({"node_path": str(node.get_path())}).properties}


func _batch_get_properties(params: Dictionary) -> Dictionary:
	var targets: Array = params.get("targets", [])
	var results: Array[Dictionary] = []
	for target in targets.slice(0, MAX_RESULTS):
		if target is Dictionary: results.append(_get_node_properties(target))
	return {"results": results, "count": results.size()}


func _find_ui_elements(params: Dictionary) -> Dictionary:
	var root := get_tree().current_scene
	if root == null: return _error("Running game has no current scene")
	var cursor_result := _decode_node_cursor(str(params.get("cursor", "")))
	if cursor_result.has("__error__"): return cursor_result
	var cursor: Array[int] = cursor_result.indices
	var max_nodes := clampi(int(params.get("max_nodes", DEFAULT_PAGE_SIZE)), 1, MAX_PAGE_SIZE)
	var budget_ms := _main_thread_budget_ms(params)
	var started_usec := Time.get_ticks_usec()
	var text_query := str(params.get("text", "")).to_lower()
	var elements: Array[Dictionary] = []
	var nodes_scanned := 0
	# An interface often comes after thousands of nodes of scenery. An empty page
	# teaches nothing, so go on until something is found or the time is spent.
	while (nodes_scanned < max_nodes or elements.is_empty()) and (nodes_scanned == 0 or not _budget_expired(started_usec, budget_ms)):
		var node := _node_at_cursor(root, cursor)
		if node == null: return _error("Runtime UI cursor no longer identifies a node")
		if node is Control and node.is_visible_in_tree():
			var text := str(node.get("text")) if _has_property(node, "text") else ""
			var captions := _button_captions(node) if node is BaseButton else PackedStringArray()
			if text_query.is_empty() or _shows_text(node, text, captions, text_query):
				var element := {"path": str(node.get_path()), "type": node.get_class(), "text": text, "position": _json_value(node.global_position), "size": _json_value(node.size)}
				if not captions.is_empty(): element["labels"] = Array(captions)
				# `position` is in canvas units. The mouse actions use window
				# pixels, which differ as soon as the window is stretched.
				var target := _click_target(node)
				if not target.is_empty(): element["click_position"] = target.position
				if target.get("window_id", 0) != 0: element["window_id"] = target.window_id
				elements.append(element)
		nodes_scanned += 1
		var next_cursor = _next_node_cursor(root, cursor)
		if next_cursor == null:
			cursor = []
			break
		cursor = next_cursor
	var has_more := not cursor.is_empty()
	var elapsed_ms := _elapsed_ms(started_usec)
	return {
		"elements": elements,
		"count": elements.size(),
		"nodes_scanned": nodes_scanned,
		"truncated": has_more,
		"next_cursor": _encode_node_cursor(cursor) if has_more else null,
		"budget_ms": budget_ms,
		"elapsed_ms": elapsed_ms,
		"budget_exceeded": elapsed_ms >= budget_ms and has_more,
	}


# Many games draw a button's caption with Label children instead of its own
# `text`. Collect those captions, but not the ones of a nested button.
func _button_captions(button: BaseButton) -> PackedStringArray:
	var captions := PackedStringArray()
	var pending: Array[Node] = [button]
	var visited := 0
	while not pending.is_empty() and visited < MAX_CAPTION_NODES:
		var node: Node = pending.pop_front()
		visited += 1
		if node != button and (node is BaseButton or (node is CanvasItem and not node.visible)): continue
		if node is Label or node is RichTextLabel:
			var caption: String = node.get_parsed_text() if node is RichTextLabel else node.text
			if not caption.strip_edges().is_empty(): captions.append(caption)
		pending.append_array(node.get_children())
	return captions


# Every way a player could read this control: its text, its captions one by one
# or together, each as written in the scene and as translated on screen.
func _readable_texts(node: Node, text: String, captions: PackedStringArray) -> PackedStringArray:
	var texts := PackedStringArray()
	var translated := PackedStringArray()
	for caption in captions: translated.append(node.atr(caption))
	for item: String in [text, node.atr(text), " ".join(captions), " ".join(translated)]:
		if not item.is_empty() and item not in texts: texts.append(item)
	for item: String in captions + translated:
		if item not in texts: texts.append(item)
	return texts


func _shows_text(node: Node, text: String, captions: PackedStringArray, query: String) -> bool:
	for item in _readable_texts(node, text, captions):
		if query in item.to_lower(): return true
	return false


# Click the way a player does: move the pointer over the button, check that the
# button is what lies under it, press, release, and confirm that it reacted.
func _click_button_by_text(params: Dictionary) -> Dictionary:
	if _playing_input: return _error("Another input sequence is playing")
	var wanted := str(params.get("text", ""))
	if wanted.is_empty(): return _error("text must not be empty")
	if get_tree().current_scene == null: return _error("Running game has no current scene")
	var blocked := ""
	for button in await _buttons_showing(wanted, _main_thread_budget_ms(params)):
		if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled: continue
		var item := {"path": str(button.get_path())}
		var target := _click_target(button)
		if not target.is_empty(): item["click_position"] = target.position
		if target.get("window_id", 0) != 0: item["window_id"] = target.window_id
		_playing_input = true
		var problem: String = await _press_button(button, item)
		_playing_input = false
		if problem.is_empty(): return {"clicked": true, "path": item.path, "text": wanted, "position": item.click_position}
		if blocked.is_empty(): blocked = problem
	if not blocked.is_empty(): return _error(blocked)
	var shown := await _visible_captions(_main_thread_budget_ms(params))
	return _error("Visible enabled button text was not found. Buttons on screen: %s" % ("none" if shown.is_empty() else ", ".join(shown)))


# What the caller could have asked for, so that the next call is the right one.
func _visible_captions(budget_ms: int) -> PackedStringArray:
	var shown := PackedStringArray()
	for button in await _buttons_showing("", budget_ms):
		var text := str(button.get("text")) if _has_property(button, "text") else ""
		var texts := _readable_texts(button, text, _button_captions(button))
		if texts.is_empty(): continue
		var caption := "\"%s\"" % texts[0].left(40)
		if caption not in shown: shown.append(caption)
		if shown.size() >= MAX_SHOWN_BUTTONS: break
	return shown


# Search the whole scene in tree order. A big game holds tens of thousands of
# nodes, so give the frame back each time the budget is spent.
func _buttons_showing(wanted: String, budget_ms: int) -> Array:
	var matches := []
	var pending := [get_tree().current_scene]
	var started_usec := Time.get_ticks_usec()
	var visited := 0
	while not pending.is_empty():
		# Untyped: the game may free a waiting node between two frames.
		var node = pending.pop_back()
		if not is_instance_valid(node): continue
		if node is BaseButton and not node.disabled and node.is_visible_in_tree():
			var text := str(node.get("text")) if _has_property(node, "text") else ""
			if wanted.is_empty() or wanted in _readable_texts(node, text, _button_captions(node)): matches.append(node)
		var children: Array = node.get_children()
		children.reverse()
		pending.append_array(children)
		visited += 1
		if visited % 64 == 0 and _budget_expired(started_usec, budget_ms):
			await get_tree().process_frame
			started_usec = Time.get_ticks_usec()
	return matches


# Return an empty string on success, otherwise why a player could not click it.
func _press_button(button: BaseButton, item: Dictionary) -> String:
	if not item.has("click_position"): return "%s is drawn inside a viewport the mouse cannot reach" % item.path
	var pointer := {"position": item.click_position, "window_id": item.get("window_id", 0)}
	_simulate_mouse_move(pointer)
	await _wait_input_step()
	await get_tree().process_frame
	if not is_instance_valid(button): return "%s disappeared before the click" % item.path
	var hovered := button.get_viewport().gui_get_hovered_control()
	if hovered == null: return "%s is not under the pointer at %s: it is outside the visible area, covered by another window, or ignores the mouse" % [item.path, item.click_position]
	if hovered != button and not button.is_ancestor_of(hovered): return "%s is covered by %s (%s); a player could not click it" % [item.path, hovered.get_path(), hovered.get_class()]
	var presses := [0]
	var listener := func() -> void: presses[0] += 1
	button.pressed.connect(listener)
	_simulate_mouse_click(pointer)
	await _wait_input_step()
	_simulate_mouse_click(pointer.merged({"pressed": false}))
	await _wait_input_step()
	if is_instance_valid(button) and button.pressed.is_connected(listener): button.pressed.disconnect(listener)
	return "" if presses[0] > 0 else "%s received the click but did not react" % item.path


# Return the center of a control in window pixels, or an empty dictionary when
# the mouse cannot reach the viewport that draws it.
func _click_target(control: Control) -> Dictionary:
	var point: Vector2 = control.get_global_transform_with_canvas() * (control.size / 2.0)
	var viewport := control.get_viewport()
	while viewport != null:
		point = viewport.get_final_transform() * point
		var window := viewport as Window
		if window != null:
			if not window.is_embedded(): return {"position": _json_value(point), "window_id": window.get_window_id()}
			point += Vector2(window.position)
			viewport = window.get_parent().get_viewport()
			continue
		var container := viewport.get_parent() as SubViewportContainer
		if container == null: return {}
		if container.stretch: point *= container.stretch_shrink
		point = container.get_global_transform_with_canvas() * point
		viewport = container.get_viewport()
	return {}


func _wait_for_node(params: Dictionary) -> Dictionary:
	var timeout := clampi(int(params.get("timeout_ms", DEFAULT_WAIT_MS)), 0, MAX_WAIT_MS)
	var started := Time.get_ticks_msec()
	var node := _node(params)
	while node == null and Time.get_ticks_msec() - started < timeout:
		await get_tree().process_frame
		node = _node(params)
	return {
		"found": node != null,
		"timed_out": node == null,
		"node_path": str(node.get_path()) if node else str(params.get("node_path", "")),
		"waited_ms": Time.get_ticks_msec() - started,
		"frame": Engine.get_process_frames(),
	}


func _find_nearby_nodes(params: Dictionary) -> Dictionary:
	var origin_node := _node(params)
	if origin_node == null: return _error("Origin node not found")
	var radius := float(params.get("radius", 100.0))
	var nearby: Array[Dictionary] = []
	var root := get_tree().current_scene
	_collect_nearby(root, origin_node, radius, nearby)
	return {"origin": str(origin_node.get_path()), "radius": radius, "nodes": nearby}


func _navigate_to(params: Dictionary) -> Dictionary:
	var node := _node(params)
	if node is NavigationAgent2D: node.target_position = _vector2(params.get("target", [0, 0]))
	elif node is NavigationAgent3D: node.target_position = _vector3(params.get("target", [0, 0, 0]))
	else: return _error("node_path must identify NavigationAgent2D or NavigationAgent3D")
	return {"updated": true, "node_path": str(node.get_path()), "target": _json_value(node.target_position)}


func _move_to(params: Dictionary) -> Dictionary:
	var node := _node(params)
	var amount := maxf(0.0, float(params.get("amount", params.get("speed", 100.0) * get_process_delta_time())))
	if node is Node2D: node.global_position = node.global_position.move_toward(_vector2(params.get("target", [0, 0])), amount)
	elif node is Node3D: node.global_position = node.global_position.move_toward(_vector3(params.get("target", [0, 0, 0])), amount)
	else: return _error("node_path must identify Node2D or Node3D")
	return {"moved": true, "node_path": str(node.get_path()), "position": _json_value(node.global_position)}


func _assert_node_state(params: Dictionary) -> Dictionary:
	var node := _node(params)
	var failures: Array[String] = []
	if node == null: failures.append("Node not found")
	else:
		for key in (params.get("equals", {}) as Dictionary):
			var expected := PropertyCodec.convert_for(node, str(key), params.equals[key], _resource_refusal)
			var actual = node.get(str(key))
			if expected.has("error"): failures.append("%s did not equal expected value: %s" % [key, expected.error])
			elif not PropertyCodec.same(expected.value, actual): failures.append("%s did not equal expected value: expected %s, got %s" % [key, _json_value(expected.value), _json_value(actual)])
	var result := {"passed": failures.is_empty(), "failures": failures, "node_path": str(params.get("node_path", ""))}
	_last_test_report = {"status": "passed" if result.passed else "failed", "assertions": [result]}
	return result


func _assert_screen_text(params: Dictionary) -> Dictionary:
	var found := _find_ui_elements(params)
	if found.has("__error__"): return found
	var result := {"passed": not found.elements.is_empty(), "text": str(params.get("text", "")), "matches": found.elements, "next_cursor": found.next_cursor}
	_last_test_report = {"status": "passed" if result.passed else "failed", "assertions": [result]}
	return result


func _run_test_scenario(params: Dictionary) -> Dictionary:
	var steps: Array = params.get("steps", [])
	if steps.size() > 100: return _error("Test scenario is limited to 100 steps")
	var results: Array[Dictionary] = []
	var passed := true
	for step in steps:
		if not step is Dictionary: continue
		var result: Dictionary = await _execute_multi_frame(str(step.get("action", "")), step.get("params", {}))
		results.append(result)
		if result.has("__error__") or result.get("passed") == false: passed = false
	_last_test_report = {"status": "passed" if passed else "failed", "assertions": results, "step_count": results.size()}
	return _last_test_report


# The Director has been watching every frame: it answers at once.
func _ask_director(params: Dictionary) -> Dictionary:
	if _director_session != null and params.has("director"):
		var response := _director_session.request(params.director, get_tree().current_scene)
		if response.has("__error__"): return response
		_last_test_report = {"status": "director", "director": response}
		return _last_test_report
	var frames := clampi(int(params.get("frames", 60)), 1, MAX_FRAMES)
	_last_test_report = {"status": "sampled", "frames_requested": frames, "metrics": _get_performance_monitors(), "note": "metrics describe the current frame."}
	if _director != null:
		_last_test_report["window"] = _director.window(frames)
		_last_test_report["note"] = "metrics describe the current frame. The window contains completed wall-time frame intervals."
	return _last_test_report


func _run_stress_test(params: Dictionary) -> Dictionary:
	var frames := clampi(int(params.get("frames", 60)), 1, MAX_FRAMES)
	var intervals: Array[float] = []
	var before := -1
	var started := Time.get_ticks_msec()
	# A frozen game must not hold the answer: what was measured is given.
	while intervals.size() < frames and Time.get_ticks_msec() - started < MAX_WAIT_MS:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		if before >= 0: intervals.append((now - before) / 1000.0)
		before = now
	var measured := Metrics.summarize(intervals)
	measured.erase("worst_index")
	for name in measured:
		if measured[name] is float: measured[name] = snappedf(measured[name], 0.01)
	_last_test_report = {"status": "measured", "frames_requested": frames, "frames_measured": intervals.size(), "frame_times": measured, "metrics": _get_performance_monitors(), "note": "frame_times are real intervals between frames, vertical sync included. metrics describe the last frame."}
	return _last_test_report


func _get_performance_monitors() -> Dictionary:
	var monitors := {}
	for name in ClassDB.class_get_enum_constants("Performance", "Monitor"):
		if name != "MONITOR_MAX": monitors[name.to_lower()] = Performance.get_monitor(ClassDB.class_get_integer_constant("Performance", name))
	return {"fps": Engine.get_frames_per_second(), "frame": Engine.get_process_frames(), "monitors": monitors}


func _collect_nodes(node: Node, predicate: Callable, output: Array[String]) -> void:
	if predicate.call(node): output.append(str(node.get_path()))
	for child in node.get_children(): _collect_nodes(child, predicate, output)


func _collect_nearby(node: Node, origin: Node, radius: float, output: Array[Dictionary]) -> void:
	if node != origin and node is Node2D and origin is Node2D:
		var distance: float = node.global_position.distance_to(origin.global_position)
		if distance <= radius: output.append({"path": str(node.get_path()), "distance": distance})
	elif node != origin and node is Node3D and origin is Node3D:
		var distance: float = node.global_position.distance_to(origin.global_position)
		if distance <= radius: output.append({"path": str(node.get_path()), "distance": distance})
	for child in node.get_children(): _collect_nearby(child, origin, radius, output)


func _has_property(object: Object, property_name: String) -> bool:
	for item in object.get_property_list():
		if str(item.get("name", "")) == property_name: return true
	return false


func _json_value(value):
	if value == null or value is bool or value is int or value is float or value is String: return value
	if value is StringName or value is NodePath: return str(value)
	if value is Vector2 or value is Vector2i: return [value.x, value.y]
	if value is Vector3 or value is Vector3i: return [value.x, value.y, value.z]
	if value is Color: return [value.r, value.g, value.b, value.a]
	if value is Resource: return {"type": value.get_class(), "path": value.resource_path}
	if value is Object: return {"type": value.get_class(), "instance_id": value.get_instance_id()}
	if value is Array:
		var array: Array = []
		for item in value: array.append(_json_value(item))
		return array
	if value is Dictionary:
		var dictionary := {}
		for key in value: dictionary[str(key)] = _json_value(value[key])
		return dictionary
	return str(value)


func _vector2(value) -> Vector2:
	return Vector2(float(value[0]), float(value[1])) if value is Array and value.size() >= 2 else Vector2.ZERO


func _vector3(value) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2])) if value is Array and value.size() >= 3 else Vector3.ZERO


func _safe_png_path(path: String) -> bool:
	return path.begins_with("res://") and path.ends_with(".png") and ".." not in path


# The runtime stages screenshot bytes before the adapter's central denylist
# sees the published path. Apply the same protected-component check here so
# nothing is written under project.godot, override.cfg or .godot/ even briefly.
func _screenshot_path_is_confined(path: String) -> bool:
	var parts := path.trim_prefix("res://").to_lower().split("/")
	for part in parts:
		if part in ["project.godot", "override.cfg", ".godot"]: return false
	return true


# Walk a res:// path component by component and refuse any symlink/reparse
# component, including the final one. FileAccess follows links, so a linked
# directory is the only way a project-looking screenshot path can redirect the
# staged bytes or the published PNG outside the project.
func _path_has_symlink_runtime(resource_path: String) -> bool:
	var relative := resource_path.trim_prefix("res://")
	var current := "res://"
	var parts := relative.split("/")
	for index in parts.size():
		var part: String = parts[index]
		if part.is_empty() or part == ".": continue
		if part == "..": return true
		var directory := DirAccess.open(current)
		if directory == null: return false
		if directory.is_link(part): return true
		if index < parts.size() - 1: current = current.path_join(part)
	return false


func _main_thread_budget_ms(params: Dictionary) -> int:
	return clampi(
		int(params.get("budget_ms", DEFAULT_MAIN_THREAD_BUDGET_MS)),
		1,
		MAX_MAIN_THREAD_BUDGET_MS,
	)


func _elapsed_ms(started_usec: int) -> int:
	return maxi(0, int((Time.get_ticks_usec() - started_usec) / 1000))


func _budget_expired(started_usec: int, budget_ms: int) -> bool:
	return _elapsed_ms(started_usec) >= budget_ms


func _error(message: String) -> Dictionary:
	return {"__error__": message}
