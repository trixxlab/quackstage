@tool
extends Logger
## Bounded copy of what Godot logs: errors, warnings and prints, each with its
## script line and call stack. Load it through log_support.gd only; Logger does
## not exist before Godot 4.5.
##
## Loggers can be called from any thread, so every access is locked. Nothing
## here may log, or it would call itself.

const Support = preload("res://addons/dcc_mcp_godot/log_support.gd")
const LIMIT := 200
const MESSAGE_LIMIT := 2000
const STACK_LIMIT := 16
const LEVELS := ["error", "warning", "script_error", "shader_error"]

var muted := false
var _mutex := Mutex.new()
var _entries: Array[Dictionary] = []
var _dropped := 0


func _log_error(
	function: String,
	file: String,
	line: int,
	code: String,
	rationale: String,
	_editor_notify: bool,
	error_type: int,
	script_backtraces: Array
) -> void:
	if muted: return
	var stack: Array[Dictionary] = []
	for backtrace in script_backtraces:
		for index in mini(backtrace.get_frame_count(), STACK_LIMIT - stack.size()):
			stack.append({
				"function": backtrace.get_frame_function(index),
				"file": backtrace.get_frame_file(index),
				"line": backtrace.get_frame_line(index),
			})
	var entry := {
		"level": LEVELS[error_type] if error_type >= 0 and error_type < LEVELS.size() else "error",
		"message": (rationale if not rationale.is_empty() else code).left(MESSAGE_LIMIT),
		"file": file,
		"line": line,
		"function": function,
	}
	if not stack.is_empty():
		# push_error() is reported from the engine's C++ file. The caller needs
		# the script line that led there. A parse error already has its own line,
		# and its stack only shows who loaded the script.
		if entry.level != "script_error": entry.merge(stack[0], true)
		if entry.file == stack[0].file: entry["stack"] = stack
	_append(entry)


func _log_message(message: String, error: bool) -> void:
	if muted: return
	var text := message.strip_edges(false, true).left(MESSAGE_LIMIT)
	if not text.is_empty(): _append({"level": "error" if error else "info", "message": text})


func _append(entry: Dictionary) -> void:
	entry["time"] = Time.get_datetime_string_from_system()
	entry["count"] = 1
	_mutex.lock()
	if not _entries.is_empty() and Support.same_entry(_entries.back(), entry):
		_entries.back().count += 1
	else:
		_entries.append(entry)
		if _entries.size() > LIMIT:
			_entries.pop_front()
			_dropped += 1
	_mutex.unlock()


## Return and forget what was captured: {"entries": [...], "dropped": n}.
func drain() -> Dictionary:
	_mutex.lock()
	var result := {"entries": _entries, "dropped": _dropped}
	_entries = []
	_dropped = 0
	_mutex.unlock()
	return result


func has_entries() -> bool:
	return not _entries.is_empty()
