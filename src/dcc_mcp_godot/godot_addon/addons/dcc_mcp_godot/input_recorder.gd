extends RefCounted
## Records the input the game window receives, from the player or from the
## adapter, as the plain events that the simulate and replay actions accept.

const LIMIT := 2000
const RETURNED := 100
const TOOL_MARK := &"dcc_mcp_tool"

var active := false
var events: Array[Dictionary] = []
var _held := {}
var _ignored := {}
var _dropped := 0
var _window: Window
var _tools_only := false


func start(window: Window, tools_only := false) -> void:
	stop()
	events = []
	_held = {}
	_ignored = {}
	_dropped = 0
	_window = window
	_tools_only = tools_only
	_window.window_input.connect(_on_input)
	active = true


## Close whatever is still held, so that a replay always ends released.
func stop() -> void:
	if not active: return
	active = false
	if is_instance_valid(_window): _window.window_input.disconnect(_on_input)
	for release in _held.values():
		release["frame"] = Engine.get_process_frames()
		events.append(release)
	_held = {}


func report() -> Dictionary:
	var span := 0 if events.is_empty() else int(events.back().frame) - int(events.front().frame)
	var result := {
		"recording": active,
		"events": events.slice(0, RETURNED).duplicate(true),
		"count": events.size(),
		"duration_frames": span,
		"truncated": events.size() > RETURNED,
	}
	if result.truncated: result["note"] = "Only the first %d events are listed. replay_recording without events plays the whole recording." % RETURNED
	if _dropped > 0: result["dropped"] = _dropped
	if not _ignored.is_empty(): result["ignored"] = _ignored.duplicate()
	return result


func _on_input(event: InputEvent) -> void:
	if _tools_only and not event.has_meta(TOOL_MARK): return
	var item := describe(event)
	if item.is_empty():
		_ignored[event.get_class()] = int(_ignored.get(event.get_class(), 0)) + 1
		return
	item["frame"] = Engine.get_process_frames()
	var id := _held_id(item)
	if not id.is_empty():
		if item.params.pressed:
			var release := item.duplicate(true)
			release.params.pressed = false
			release.params.erase("echo")
			_held[id] = release
		elif not _held.erase(id):
			# Pressed before the recording started: nothing to release on replay.
			return
	if events.size() >= LIMIT:
		_dropped += 1
		return
	events.append(item)


static func _held_id(item: Dictionary) -> String:
	match item.type:
		"key": return "key:%d:%d" % [item.params.keycode, item.params.physical_keycode]
		"mouse_click": return "mouse:%d" % item.params.button
		"action": return "action:%s" % item.params.action
	return ""


static func describe(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var key := {
			"keycode": event.keycode,
			"physical_keycode": event.physical_keycode,
			"pressed": event.pressed,
		}
		if event.unicode != 0: key["unicode"] = event.unicode
		if event.echo: key["echo"] = true
		_describe_modifiers(event, key)
		return {"type": "key", "params": key}
	if event is InputEventMouseButton:
		var click := {
			"position": [event.position.x, event.position.y],
			"button": event.button_index,
			"pressed": event.pressed,
		}
		if event.double_click: click["double_click"] = true
		_describe_modifiers(event, click)
		return {"type": "mouse_click", "params": click}
	if event is InputEventMouseMotion:
		var move := {
			"position": [event.position.x, event.position.y],
			"relative": [event.relative.x, event.relative.y],
		}
		if event.button_mask != 0: move["button_mask"] = event.button_mask
		return {"type": "mouse_move", "params": move}
	if event is InputEventAction:
		return {"type": "action", "params": {"action": str(event.action), "pressed": event.pressed, "strength": event.strength}}
	return {}


static func _describe_modifiers(event: InputEventWithModifiers, params: Dictionary) -> void:
	for name in ["shift_pressed", "ctrl_pressed", "alt_pressed", "meta_pressed"]:
		if event.get(name): params[name] = true


## The input event of a described item, or null when it cannot be sent.
static func build(item: Dictionary) -> InputEvent:
	var params: Dictionary = item.get("params", item)
	match str(item.get("type", "action")):
		"key":
			var key := InputEventKey.new()
			key.keycode = int(params.get("keycode", 0)) as Key
			key.physical_keycode = int(params.get("physical_keycode", 0)) as Key
			key.pressed = bool(params.get("pressed", true))
			key.echo = bool(params.get("echo", false))
			key.unicode = int(params.get("unicode", 0))
			_set_modifiers(key, params)
			return key
		"mouse_click":
			var click := InputEventMouseButton.new()
			click.position = _position(params.get("position"))
			click.global_position = click.position
			click.button_index = int(params.get("button", MOUSE_BUTTON_LEFT)) as MouseButton
			click.pressed = bool(params.get("pressed", true))
			click.double_click = bool(params.get("double_click", false))
			_set_modifiers(click, params)
			return click
		"mouse_move":
			var move := InputEventMouseMotion.new()
			move.position = _position(params.get("position"))
			move.global_position = move.position
			move.relative = _position(params.get("relative"))
			move.screen_relative = move.relative
			move.button_mask = int(params.get("button_mask", 0)) as MouseButtonMask
			return move
		"action":
			var action := InputEventAction.new()
			action.action = StringName(str(params.get("action", "")))
			if not InputMap.has_action(action.action): return null
			action.pressed = bool(params.get("pressed", true))
			action.strength = float(params.get("strength", 1.0)) if action.pressed else 0.0
			return action
	return null


static func _position(value) -> Vector2:
	return Vector2(value[0], value[1]) if value is Array and value.size() >= 2 else Vector2.ZERO


static func _set_modifiers(event: InputEventWithModifiers, params: Dictionary) -> void:
	for name in ["shift_pressed", "ctrl_pressed", "alt_pressed", "meta_pressed"]: event.set(name, bool(params.get(name, false)))
