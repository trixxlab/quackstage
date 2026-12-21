extends RefCounted
## One bounded, explicit collection per runtime peer. No scene scans per frame.
const Stats = preload("res://addons/dcc_mcp_godot/director_metrics.gd")
const Inventory = preload("res://addons/dcc_mcp_godot/director_inventory.gd")
const LIMIT := 1200
const MARK_LIMIT := 64
const PAGE := 120
const COLUMNS := ["frame", "elapsed_ms", "frame_ms", "process_ms", "physics_ms",
	"draw_calls", "primitives", "active_2d", "active_3d", "nodes", "static_bytes"]
const KEYS := {
	"begin": ["fps", "samples", "warmup", "label"], "mark": ["label"],
	"stop": [], "status": [], "report": ["offset", "limit"], "export": [],
	"inventory": ["root", "nodes", "examples", "budget_ms"]
}
var active := false
var _state := "idle"
var _last_us := -1
var _start_us := 0
var _scene := 0
var _warmup := 0
var _remaining := 0
var _cap := 0
var _target := 60.0
var _written := ""
var _dropped := 0
var _gaps := 0
var _series: Array[Array] = []
var _markers: Array[Dictionary] = []

static func _bad(message: String) -> Dictionary:
	return {"__error__": "Director: " + message}

static func _integer(value: Variant, lower: int, upper: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) and value >= lower and value <= upper and value == int(value)

static func _label(value: Variant) -> bool:
	if not value is String or value.length() > 64 or value.strip_edges().is_empty():
		return false
	for i in value.length():
		if value.unicode_at(i) < 32 or value.unicode_at(i) == 127:
			return false
	return true

func request(payload: Variant, scene: Node) -> Dictionary:
	if not payload is Dictionary or not payload.get("op") is String or not KEYS.has(payload.op):
		return _bad("unknown operation")
	var op: String = payload.op
	for key in payload:
		if key != "op" and key not in KEYS[op]:
			return _bad("unexpected parameter")
	match op:
		"begin":
			if active:
				return _bad("stop the active session first")
			if not _integer(payload.get("samples", 600), 1, LIMIT) or not _integer(payload.get("warmup", 0), 0, 300):
				return _bad("samples must be 1..1200 and warmup 0..300")
			var fps: Variant = payload.get("fps", 60)
			if typeof(fps) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(fps)) or fps < 1 or fps > 360:
				return _bad("fps must be 1..360")
			if not _label(payload.get("label", "begin")):
				return _bad("expected a short plain label")
			_cap = int(payload.get("samples", 600))
			_target = float(fps)
			_warmup = int(payload.get("warmup", 0))
			_remaining = _warmup
			_last_us = -1
			_written = ""
			_dropped = 0
			_gaps = 0
			_scene = 0
			_series.clear()
			_markers.clear()
			active = true
			_state = "recording"
			_mark(payload.get("label", "begin"), "start")
			return status()
		"mark":
			if not active or not _label(payload.get("label")):
				return _bad("expected an active session and a short plain label")
			if not _mark(payload.label, "user"):
				return _bad("marker capacity reached")
			return status()
		"stop":
			if not active:
				return _bad("no active session")
			active = false
			_state = "stopped"
			return status()
		"report":
			if _state == "idle":
				return _bad("no session")
			if not _integer(payload.get("offset", 0), 0, _series.size()) or not _integer(payload.get("limit", PAGE), 1, PAGE):
				return _bad("invalid series offset or page size")
			return _report(int(payload.get("offset", 0)), int(payload.get("limit", PAGE)))
		"export":
			return _save()
		"inventory":
			if not _integer(payload.get("nodes", 512), 1, 2048) or not _integer(payload.get("examples", 8), 0, 24) or not _integer(payload.get("budget_ms", 8), 1, 20):
				return _bad("nodes must be 1..2048, examples 0..24, budget_ms 1..20")
			var path: Variant = payload.get("root", ".")
			if not scene or not path is String or path.length() > 256 or path.is_empty():
				return _bad("expected a scene and a relative root")
			if path != ".":
				# Only descendants of the active scene. Never probe autoloads or properties.
				if ":" in path or "\\" in path:
					return _bad("expected a relative node path")
				for step in path.split("/"):
					if step in ["", ".", ".."] or step.begins_with("%"):
						return _bad("expected a relative node path")
				var child := scene.get_node_or_null(NodePath(path))
				if child == null or not scene.is_ancestor_of(child):
					return _bad("root not found in current scene")
				scene = child
			return Inventory.new().scan(scene, int(payload.get("nodes",512)), int(payload.get("examples",8)), int(payload.get("budget_ms",8)))
	return status()

func status() -> Dictionary:
	return {"state": _state, "count": _series.size(), "capacity": _cap, "target_fps": _target,
		"warmup": _warmup, "warmup_left": _remaining, "markers": _markers.size(),
		"markers_dropped": _dropped, "clock_discontinuities": _gaps}

func _mark(label: String, kind: String) -> bool:
	if _markers.size() >= MARK_LIMIT:
		_dropped += 1
		return false
	_markers.append({"label": label, "kind": kind, "offset": _series.size()})
	return true

func sample(now_us: int, frame: int, scene_id: int) -> void:
	if not active:
		return
	if _last_us < 0:
		_start_us = now_us
		_last_us = now_us
		_scene = scene_id
		return
	if now_us <= _last_us:
		_gaps += 1
		return
	var dt := (now_us - _last_us) * .001
	_last_us = now_us
	if _scene != scene_id:
		_scene = scene_id
		_mark("scene changed", "scene")
	if _remaining:
		_remaining -= 1
		_start_us = now_us
		return
	_series.append([frame, (now_us - _start_us) * .001, dt,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		int(Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS)),
		int(Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS)),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		int(Performance.get_monitor(Performance.MEMORY_STATIC))])
	if _series.size() == _cap:
		active = false
		_state = "complete"

func _report(offset: int, page_size: int) -> Dictionary:
	var ms: Array[float] = []
	for row in _series:
		ms.append(row[2])
	var stats := Stats.summarize(ms, _target)
	var spikes: Array[Dictionary] = []
	var segments: Array[Dictionary] = []
	for i in _markers.size():
		var marker := _markers[i]
		var first: int = marker.offset
		var last: int = _markers[i+1].offset if i+1 < _markers.size() else _series.size()
		if first < last:
			var local := Stats.summarize(ms.slice(first,last), _target)
			segments.append({"marker": i, "from": first, "until": last, "fps": local.fps,
				"p95_ms": local.p95_ms, "over_budget": local.over_budget, "worst_ms": local.max_ms})
		for k in range(first, last):
			if ms[k] >= stats.stutter_threshold_ms:
				spikes.append({"index": k, "marker": i, "frame": _series[k][0], "ms": ms[k]})
	spikes.sort_custom(func(a, b): return a.ms > b.ms if a.ms != b.ms else a.index < b.index)
	var end := mini(offset + page_size, _series.size())
	return {"schema": "director.session.v1", "engine": Engine.get_version_info().string,
		"display": DisplayServer.get_name(), "renderer": RenderingServer.get_current_rendering_method(),
		"status": status(), "summary": stats, "markers": _markers.duplicate(true), "segments": segments,
		"worst_stutters": spikes.slice(0,16), "columns": COLUMNS.duplicate(), "offset": offset,
		"next": end if end < _series.size() else -1, "rows": _series.slice(offset, end, 1, true)}

func _save() -> Dictionary:
	# A second opt-in is required for local files. No caller-supplied path.
	if ProjectSettings.get_setting("dcc_mcp/director/allow_export", false) != true:
		return _bad("local export disabled")
	if active or _series.is_empty():
		return _bad("finish a non-empty session first")
	if not _written.is_empty():
		return {"file": _written, "count": _series.size()}
	var path := "user://director-%s-%s.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	if FileAccess.file_exists(path):
		return _bad("export already exists")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if not file:
		return _bad("unable to open export")
	file.store_string(JSON.stringify(_report(0, LIMIT)))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		return _bad("export write failed")
	_written = path
	return {"file": path, "count": _series.size()}
