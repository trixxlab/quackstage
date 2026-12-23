@tool
extends RefCounted
## Creates the log capture when the running engine supports it (Godot 4.5+).

const LOG_ERROR_ARGUMENTS := [
	TYPE_STRING, TYPE_STRING, TYPE_INT, TYPE_STRING, TYPE_STRING, TYPE_BOOL, TYPE_INT, TYPE_ARRAY,
]


## Return an installed capture, or null on engines without a matching Logger.
## GDScript checks virtual overrides while parsing, so log_capture.gd must not be
## loaded unless the engine's signature is the one it implements.
static func start():
	if not ClassDB.class_exists("Logger"): return null
	for method in ClassDB.class_get_method_list("Logger", true):
		if str(method.get("name", "")) != "_log_error": continue
		var types: Array = method.get("args", []).map(func(argument): return int(argument.get("type", 0)))
		if types != LOG_ERROR_ARGUMENTS: return null
	var script = load("res://addons/dcc_mcp_godot/log_capture.gd")
	if not script is Script or not script.can_instantiate(): return null
	var capture = script.new()
	# OS.add_logger() is missing from the 4.4 API, so do not name it directly.
	OS.call("add_logger", capture)
	return capture


static func stop(capture) -> void:
	if capture != null: OS.call("remove_logger", capture)


## Two entries describe the same event when everything but time and count match.
static func same_entry(left: Dictionary, right: Dictionary) -> bool:
	for key in ["message", "level", "source", "file", "line"]:
		if left.get(key) != right.get(key): return false
	return true
