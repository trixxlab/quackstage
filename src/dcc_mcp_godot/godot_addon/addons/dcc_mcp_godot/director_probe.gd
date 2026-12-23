extends RefCounted
## Opt-in developer instrumentation, independent of the project and its time scale.
const LIMIT := 120
const MAX_DELAY := 900
const MAX_EVENTS := 2000
const MODIFIERS := ["shift_pressed", "ctrl_pressed", "alt_pressed", "meta_pressed"]
var _history := PackedInt64Array()
var _index := 0
var _count := 0
var _previous := -1
var _pending: Array[Dictionary] = []
var _cursor := 0
var _start := 0
var _owner := 0
var _held := {}
var _state := "idle"
var _offsets: Array[int] = []

func _init() -> void:
	_history.resize(LIMIT)

func sample(now_usec: int) -> void:
	if _previous >= 0 and now_usec > _previous:
		_history[_index] = now_usec - _previous
		_index = (_index + 1) % LIMIT
		_count = mini(LIMIT, _count + 1)
	_previous = now_usec

func window(requested: int) -> Dictionary:
	var n := mini(_count, clampi(requested, 1, LIMIT))
	var history: Array[float] = []
	for i in n:
		history.append(float(_history[posmod(_index - n + i, LIMIT)]) / 1000.0)
	var report := preload("res://addons/dcc_mcp_godot/director_metrics.gd").summarize(history)
	report.frame_ms = history
	return report

func schedule(events: Array, frame: int, owner: int) -> Dictionary:
	if not _pending.is_empty(): return {"error":"Replay in progress"}
	if events.is_empty() or events.size() > MAX_EVENTS or not owner: return {"error":"Expected 1..%d events in a scene" % MAX_EVENTS}
	var first := -1
	var last := -1
	var buttons := {}
	var validated: Array[Dictionary] = []
	for row in events:
		if not row is Dictionary or not row.get("params") is Dictionary: return {"error":"Invalid event"}
		var when: Variant = row.get("frame")
		if not _is_whole(when) or when < 0 or when > 9007199254740991 or when < last:
			return {"error":"Expected ordered, finite frame numbers"}
		last = int(when)
		if first < 0: first = last
		if last - first > MAX_DELAY: return {"error":"Recording too long"}
		var kind: String = str(row.get("type",""))
		var item := _event(kind, row.params)
		if item.has("error"): return item
		if kind == "mouse_click":
			# A recording is balanced. A lone press or release means events are missing.
			if item.pressed == buttons.has(item.button): return {"error":"Unbalanced buttons"}
			if item.pressed: buttons[item.button] = true
			else: buttons.erase(item.button)
		item.type = kind
		item.offset = last - first
		validated.append(item)
	if not buttons.is_empty(): return {"error":"Missing release"}
	_pending = validated
	_cursor = 0
	_start = frame + 1
	_owner = owner
	_offsets.clear()
	_state = "scheduled"
	return status()

func _event(kind: String, p: Dictionary) -> Dictionary:
	if not p.get("pressed",true) is bool: return {"error":"Expected pressed to be true or false"}
	var item := {}
	match kind:
		"key":
			for name in ["keycode", "physical_keycode", "unicode"]:
				var code: Variant = p.get(name, 0)
				if not _is_whole(code) or code < 0: return {"error":"Invalid %s" % name}
				item[name] = int(code)
			if item.keycode == 0 and item.physical_keycode == 0 and item.unicode == 0: return {"error":"Expected a keycode"}
			item.echo = bool(p.get("echo", false))
		"action":
			if not InputMap.has_action(StringName(str(p.get("action", "")))): return {"error":"Input action not found: %s" % p.get("action", "")}
			var strength: Variant = p.get("strength", 1.0)
			if not _is_number(strength): return {"error":"Invalid strength"}
			item.action = str(p.action)
			item.strength = float(strength)
		"mouse_click", "mouse_move":
			if not _is_point(p.get("position")): return {"error":"Expected a 2D mouse position"}
			item.position = p.position.duplicate()
			if kind == "mouse_click":
				var button: Variant = p.get("button", 1)
				if not _is_whole(button) or button < 1 or button > 9: return {"error":"Invalid mouse button"}
				item.button = int(button)
				item.double_click = bool(p.get("double_click", false))
			else:
				# Mouse-look reads the motion, not the position.
				if not _is_point(p.get("relative", [0, 0])): return {"error":"Expected a 2D relative motion"}
				if not _is_whole(p.get("button_mask", 0)): return {"error":"Invalid button mask"}
				item.relative = p.get("relative", [0, 0]).duplicate()
				item.button_mask = int(p.get("button_mask", 0))
				return item
		_: return {"error":"Timed replay accepts key, action, mouse_click and mouse_move events"}
	item.pressed = p.get("pressed", true)
	if kind != "action":
		for name in MODIFIERS:
			if p.get(name, false): item[name] = true
	return item

func _is_number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))

func _is_whole(value: Variant) -> bool:
	return _is_number(value) and value == int(value)

func _is_point(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _is_number(value[0]) and _is_number(value[1])

func advance(frame: int, owner: int, emit: Callable) -> void:
	if _pending.is_empty(): return
	if owner != _owner:
		_pending.clear()
		_state = "scene_changed"
		_release_held(emit)
		return
	var elapsed := frame - _start
	if elapsed < 0: return
	_state = "playing"
	while _cursor < _pending.size() and _pending[_cursor].offset <= elapsed:
		var item: Dictionary = _pending[_cursor]
		_track(item)
		_cursor += 1
		_offsets.append(elapsed)
		emit.call(item.duplicate(true))
	if _cursor == _pending.size():
		_state = "completed"
		_pending.clear()
		_release_held(emit)

func cancel(emit: Callable) -> void:
	if _pending.is_empty(): return
	_pending.clear()
	_state = "cancelled"
	_release_held(emit)

func _track(item: Dictionary) -> void:
	if not item.has("pressed"): return
	var id := "%s:%s" % [item.type, item.get("button", item.get("action", [item.get("keycode"), item.get("physical_keycode")]))]
	if item.pressed: _held[id] = item
	else: _held.erase(id)

# Never leave an input held: a stuck key would drive the rest of the session.
func _release_held(emit: Callable) -> void:
	for item in _held.values():
		var release: Dictionary = item.duplicate(true)
		release.pressed = false
		# Release outside the viewport so that nothing under the pointer is clicked.
		if release.type == "mouse_click": release.position = [-1,-1]
		emit.call(release)
	_held.clear()

func status() -> Dictionary:
	return {"state":_state, "dispatched":_cursor, "offsets":_offsets.duplicate(), "samples":_count}
