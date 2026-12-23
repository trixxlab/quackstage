extends SceneTree
# Plays one experiment of the Labo in a hidden game, as fast as the processor
# allows, then writes what happened. lab_runner.gd starts it with --script, so
# the scene tree holds the game and nothing else.
#
# The project folder is never modified. Another version of the project comes as
# packs, laid over the files before the autoloads and the first scene load.

const LogSupport = preload("res://addons/dcc_mcp_godot/log_support.gd")
const Recorder = preload("res://addons/dcc_mcp_godot/input_recorder.gd")
const State = preload("res://addons/dcc_mcp_godot/lab_state.gd")

const ARGUMENT := "--dcc-lab="
const FPS := 60
const KEPT_ERRORS := 8
const KEPT_DIFFERENCES := 60
const SHOWN_TEXT := 90

var _job := {}
var _frame := 0
var _next_event := 0
var _log
var _result := {}
var _errors: Array[Dictionary] = []
var _seen := {}
var _measures := {}
var _state: State
var _trace: FileAccess
var _theirs := {}
var _differences: Array[Dictionary] = []
var _different := {}


func _init() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(ARGUMENT): _job = FileAccess.open(argument.trim_prefix(ARGUMENT), FileAccess.READ).get_var()
	# Before the autoloads: they may already draw random numbers.
	seed(int(_job.seed))
	for pack in _job.packs:
		if not ProjectSettings.load_resource_pack(pack, true): _finish("error", {"kind": "lab", "message": "The other version of the project could not be loaded"})
	_apply_settings(_job.settings)
	_log = LogSupport.start()


func _initialize() -> void:
	if not _result.is_empty(): return
	root.size = Vector2i(ProjectSettings.get_setting("display/window/size/viewport_width"), ProjectSettings.get_setting("display/window/size/viewport_height"))
	var packed := load(_job.scene) as PackedScene
	var scene := packed.instantiate() if packed != null else null
	_read_errors()
	if scene == null:
		_finish("failed", _errors[0].duplicate() if not _errors.is_empty() else {"kind": "broken", "message": "%s cannot be loaded" % _job.scene})
		return
	if not _result.is_empty(): return
	root.add_child(scene)
	current_scene = scene
	for change in _job.set:
		var node := _node(change.node)
		var names := NodePath(str(change.property)).get_as_property_path()
		if node == null or not str(names.get_subname(0)) in node:
			_finish("invalid", {"kind": "lab", "message": "Nothing to set: %s has no %s" % [change.node, change.property]})
			return
		node.set_indexed(names, _like(node.get_indexed(names), change.value))
	if _job.trace != "":
		_state = State.new()
		_trace = FileAccess.open_compressed(_job.trace, FileAccess.READ if _job.compare else FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	process_frame.connect(_on_frame)


# The game may leave by itself: that is an end like any other.
func _finalize() -> void:
	if _result.is_empty(): _finish("passed" if _job.may_quit else "failed", {"kind": "quit", "message": "The game closed itself"})


func _on_frame() -> void:
	if not _result.is_empty(): return
	_frame += 1
	_read_errors()
	if _result.is_empty() and current_scene != null:
		_check("always")
		_measure()
	if _trace != null and _result.is_empty(): _follow()
	if not _result.is_empty(): return
	if _frame >= int(_job.frames):
		_check("end")
		if _result.is_empty(): _finish("passed", {})
		return
	while _next_event < _job.events.size() and int(_job.events[_next_event].frame) <= _frame:
		var event := Recorder.build(_job.events[_next_event])
		_next_event += 1
		if event == null: continue
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func _finish(status: String, failure: Dictionary) -> void:
	if not _result.is_empty(): return
	_result = {
		"status": status,
		"frame": _frame,
		"time": snappedf(_frame / float(FPS), 0.01),
		"measures": _measures,
		"errors": _errors,
		"errors_watched": _log != null,
	}
	if not failure.is_empty(): _result.failure = failure.merged({"frame": _frame, "time": _result.time})
	if _job.compare: _result.differences = _differences
	if _trace != null: _trace.close()
	var path: String = _job.out
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	file.store_var(_result)
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path)
	quit()


# --- Errors ---------------------------------------------------------------------

func _read_errors() -> void:
	if _log == null or not _log.has_entries(): return
	for entry in _log.drain().entries:
		if entry.level != "script_error": continue
		var broken: bool = _frame == 0 and str(entry.message).begins_with("Parse Error")
		var failure := {"kind": "broken" if broken else "error", "message": entry.message, "file": entry.get("file", ""), "line": entry.get("line", 0), "function": entry.get("function", "")}
		if entry.has("stack"): failure.stack = entry.stack.slice(0, 6)
		var known := _errors.find_custom(func(other): return other.message == failure.message and other.file == failure.file and other.line == failure.line)
		if known >= 0: _errors[known].times += 1
		elif _errors.size() < KEPT_ERRORS: _errors.append(failure.merged({"times": 1}))
		if not _job.allow_errors: _finish("failed", failure)


# --- Reading the game -----------------------------------------------------------

func _node(path: String) -> Node:
	if path.begins_with("/root/") or path == "/root": return root.get_node_or_null(path)
	return current_scene.get_node_or_null(path) if current_scene != null else null


# [found, value] of {"node", "property"}, {"node"} or {"group"}.
func _read(subject: Dictionary) -> Array:
	if subject.has("group"): return [true, get_node_count_in_group(subject.group)]
	var node := _node(subject.node)
	if node == null: return [false, null]
	if not subject.has("property"): return [true, node.name]
	var names := NodePath(str(subject.property)).get_as_property_path()
	if not str(names.get_subname(0)) in node: return [false, null]
	return [true, node.get_indexed(names)]


func _check(moment: String) -> void:
	for index in _job.expect.size():
		var rule: Dictionary = _job.expect[index]
		if rule.when == "always" and moment == "always" and _frame < int(rule.after): continue
		if rule.when == "once" and moment == "end":
			if not _seen.has(index): _finish("failed", _broken_rule(index, rule, _read(rule)))
			continue
		if rule.when != moment and not (rule.when == "once" and moment == "always" and not _seen.has(index)): continue
		var read := _read(rule)
		var holds = _holds(read, rule)
		if holds == null:
			_finish("invalid", {"kind": "lab", "message": "Cannot compare %s with %s" % [State.plain(read[1]), rule.value]})
		elif rule.when == "once": 
			if holds: _seen[index] = true
		elif not holds: _finish("failed", _broken_rule(index, rule, read))
		if not _result.is_empty(): return


static func _broken_rule(index: int, rule: Dictionary, read: Array) -> Dictionary:
	return {"kind": "expect", "rule": index, "message": rule.text, "found": State.plain(read[1]) if read[0] else "missing"}


# true, false, or null when the two values cannot be compared.
static func _holds(read: Array, rule: Dictionary):
	if rule.op == "exists": return read[0]
	if rule.op == "missing": return not read[0]
	if not read[0]: return false
	var actual = read[1]
	var wanted = _like(actual, rule.value)
	var numbers: bool = typeof(actual) in [TYPE_INT, TYPE_FLOAT] and typeof(wanted) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]
	match rule.op:
		"==", "!=":
			var equal: bool = false
			if numbers: equal = is_equal_approx(actual, wanted)
			elif typeof(actual) == typeof(wanted): equal = actual.is_equal_approx(wanted) if typeof(actual) in [TYPE_VECTOR2, TYPE_VECTOR3, TYPE_COLOR] else actual == wanted
			return equal == (rule.op == "==")
	if not numbers: return null
	match rule.op:
		">": return actual > wanted
		">=": return actual >= wanted
		"<": return actual < wanted
		"<=": return actual <= wanted
	return null


# Requests carry vectors and colors as lists or text.
static func _like(actual, value):
	if value is Array:
		if actual is Vector2 and value.size() == 2: return Vector2(value[0], value[1])
		if actual is Vector2i and value.size() == 2: return Vector2i(value[0], value[1])
		if actual is Vector3 and value.size() == 3: return Vector3(value[0], value[1], value[2])
		if actual is Color and value.size() in [3, 4]: return Color(value[0], value[1], value[2], value[3] if value.size() == 4 else 1.0)
	if actual is Color and value is String: return Color.from_string(value, actual)
	if actual is int and value is float and value == floorf(value): return int(value)
	if (actual is StringName or actual is NodePath) and value is String: return type_convert(value, typeof(actual))
	return value


func _measure() -> void:
	for name in _job.measure:
		var rule: Dictionary = _job.measure[name]
		var read := _read(rule)
		if not read[0]: continue
		var value = read[1]
		if value is Vector2 or value is Vector3: value = value.length()
		if value is bool: value = int(value)
		if rule.how == "last" or not _measures.has(name): _measures[name] = value
		elif rule.how == "max": _measures[name] = maxf(_measures[name], value)
		elif rule.how == "min": _measures[name] = minf(_measures[name], value)


# --- Comparing two versions -----------------------------------------------------

# Write every value that changed, or compare them with those of the other version.
func _follow() -> void:
	var ours := _state.changes(root)
	if not _job.compare:
		_trace.store_var(ours)
		return
	var theirs: Dictionary = _trace.get_var() if _trace.get_position() < _trace.get_length() else {}
	_theirs.merge(theirs, true)
	for key in theirs: _compare(key)
	for key in ours:
		if not theirs.has(key): _compare(key)
	if _differences.size() >= KEPT_DIFFERENCES: _finish("passed", {})


func _compare(key: String) -> void:
	if _different.has(key): return
	var theirs = _theirs.get(key)
	var ours = _state.values.get(key)
	if typeof(theirs) == typeof(ours) and theirs == ours: return
	# What exists on one side only is one difference, not one for each value in it.
	if theirs == null or ours == null:
		var holder := key.substr(0, maxi(key.rfind("."), key.rfind(":"))) if ":" in key else ""
		if not holder.is_empty() and (_theirs.get(holder) == null or _state.values.get(holder) == null): return
	_different[key] = true
	if _differences.size() >= KEPT_DIFFERENCES: return
	var parts := key.split(":", true, 1)
	var shown := [theirs, ours]
	if theirs is String and ours is String: shown = _where_they_differ(theirs, ours)
	_differences.append({"frame": _frame, "node": parts[0], "property": parts[1] if parts.size() > 1 else "", "before": shown[0], "after": shown[1]})


# Two long texts are shown around the first place where they differ.
static func _where_they_differ(left: String, right: String) -> Array:
	if maxi(left.length(), right.length()) <= SHOWN_TEXT: return [left, right]
	var first := 0
	while first < mini(left.length(), right.length()) and left[first] == right[first]: first += 1
	var from := maxi(0, first - SHOWN_TEXT / 3)
	return [left, right].map(func(text): return ("…" if from > 0 else "") + text.substr(from, SHOWN_TEXT) + ("…" if text.length() > from + SHOWN_TEXT else ""))


# --- Settings of the other version ----------------------------------------------

static func _apply_settings(settings: Dictionary) -> void:
	if settings.is_empty(): return
	for name in settings:
		var value = settings[name]
		if value == null and ProjectSettings.property_can_revert(name): value = ProjectSettings.property_get_revert(name)
		ProjectSettings.set_setting(name, value)
	InputMap.load_from_project_settings()
	Engine.physics_ticks_per_second = ProjectSettings.get_setting("physics/common/physics_ticks_per_second")
