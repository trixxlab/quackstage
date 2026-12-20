extends RefCounted
## Opt-in developer instrumentation, independent of the project and its time scale.
const LIMIT := 120
const MAX_DELAY := 900
var _history := PackedInt64Array()
var _index := 0
var _count := 0
var _previous := -1
var _pending: Array[Dictionary] = []
var _cursor := 0
var _start := 0
var _owner := 0
var _pressed := 0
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
	var sum := 0.
	var slow := 0
	for i in n:
		var ms := float(_history[posmod(_index - n + i, LIMIT)]) / 1000.
		history.append(ms)
		sum += ms
		slow += int(ms > 1000. / 30.)
	var report := {"count":n, "frame_ms":history, "over_33ms":slow}
	if n > 0:
		var ordered := history.duplicate()
		ordered.sort()
		report.merge({"mean_ms":sum / n, "fps":1000. * n / sum,
			"p95_ms":ordered[ceili(.95 * n) - 1], "p99_ms":ordered[ceili(.99 * n) - 1]})
	return report

func schedule(events: Array, frame: int, owner: int) -> Dictionary:
	if not _pending.is_empty(): return {"error":"Replay in progress"}
	if events.is_empty() or events.size() > 100 or not owner: return {"error":"Expected 1..100 events in a scene"}
	var first := -1
	var last := -1
	var pressed := 0
	var validated: Array[Dictionary] = []
	for row in events:
		if not row is Dictionary or not row.get("params") is Dictionary: return {"error":"Invalid event"}
		var when: Variant = row.get("frame")
		if typeof(when) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(when)) or when < 0 or when > 9007199254740991 or when != int(when) or when < last:
			return {"error":"Expected ordered, finite frame numbers"}
		last = int(when)
		if first < 0: first = last
		if last - first > MAX_DELAY: return {"error":"Recording too long"}
		var kind: String = str(row.get("type",""))
		var p: Dictionary = row.params
		var point: Variant = p.get("position")
		if not point is Array or point.size() != 2: return {"error":"Expected a 2D mouse position"}
		for axis in point:
			if typeof(axis) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(axis)): return {"error":"Invalid position"}
		var item := {"type":kind, "position":point.duplicate(), "offset":last - first}
		if kind == "mouse_click":
			var button: Variant = p.get("button", 1)
			if typeof(button) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(button)) or button < 1 or button > 3 or button != int(button) or not p.get("pressed",true) is bool: return {"error":"Invalid mouse button"}
			item.button = int(button)
			item.pressed = p.get("pressed",true)
			if (item.pressed and pressed != 0) or (not item.pressed and pressed != item.button): return {"error":"Unbalanced buttons"}
			pressed = item.button if item.pressed else 0
		elif kind != "mouse_move": return {"error":"Timed replay accepts absolute mouse events only"}
		validated.append(item)
	if pressed: return {"error":"Missing release"}
	_pending = validated
	_cursor = 0
	_start = frame + 1
	_owner = owner
	_offsets.clear()
	_state = "scheduled"
	return status()

func advance(frame: int, owner: int, emit: Callable) -> void:
	if _pending.is_empty(): return
	if owner != _owner:
		_pending.clear()
		_state = "scene_changed"
		# Release outside the viewport so a scene change never leaves a button held.
		if _pressed != 0:
			emit.call({"type":"mouse_click", "position":[-1,-1], "button":_pressed, "pressed":false})
			_pressed = 0
		return
	var elapsed := frame - _start
	if elapsed < 0: return
	_state = "playing"
	while _cursor < _pending.size() and _pending[_cursor].offset <= elapsed:
		var item: Dictionary = _pending[_cursor]
		if item.type == "mouse_click": _pressed = item.button if item.pressed else 0
		_cursor += 1
		_offsets.append(elapsed)
		emit.call(item.duplicate(true))
	if _cursor == _pending.size():
		_state = "completed"
		_pending.clear()

func status() -> Dictionary:
	return {"state":_state, "dispatched":_cursor, "offsets":_offsets.duplicate(), "samples":_count}
