@tool
extends RefCounted
# The receipt: what has been played and looked at, and whether the project is
# still the one that was. The AI reads it before it says that its work is done.
#
#   played    hidden games of the Labo. They draw nothing
#   pictures  of the running game. They say nothing about what the Labo would find
#
# Each proof only holds for the files it was made with. They are compared with the
# files of today, so it does not matter who changed them: a tool, the person, or a
# program outside of Godot. When this cannot be known, the answer is "changed".

const Checkpoints = preload("res://addons/dcc_mcp_godot/studio_checkpoints.gd")
const Runner = preload("res://addons/dcc_mcp_godot/lab_runner.gd")
const Lab = preload("res://addons/dcc_mcp_godot/lab.gd")
const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")

const Evidence = preload("res://addons/dcc_mcp_godot/visual_evidence.gd")
signal history_changed
var history: Array = []
const TOOL := "work_receipt"
const PICTURE_ACTIONS := ["get_game_screenshot", "capture_frames"]
const ERROR_LEVELS := ["error", "script_error", "shader_error"]
# Notes, and what Godot derives from other files.
const IGNORED := ["md", "uid", "import"]
const KEPT_RUNS := 20
const MAX_CAUGHT := 8
const MAX_FILES_SHOWN := 10
const MAX_FILES_SAID := 3
const MAX_HASHED_BYTES := 4194304

var _plugin
var _lab: Lab
var _checkpoints: Checkpoints
# The games started from the editor, and the one of each debugger session.
var _runs: Array[Dictionary] = []
var _running := {}
var _pictures := {}
var _requests := []
var _tasks: Array[Dictionary] = []


func _init(plugin, lab: Lab, checkpoints: Checkpoints) -> void:
	_plugin = plugin
	_lab = lab
	_checkpoints = checkpoints
	var path := _history_path()
	if path.is_empty() or not FileAccess.file_exists(path): return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 32768: return
	var decoder := JSON.new()
	if decoder.parse(file.get_as_text()) != OK or not decoder.data is Array: return
	for item in decoder.data.slice(-KEPT_RUNS):
		if not item is Dictionary or not item.get("blocked") is bool: continue
		if not item.get("at") is String or item.at.length() != 19: continue
		if not (item.get("games") is float and item.get("pictures") is float): continue
		history.append({"at": item.at, "blocked": item.blocked, "games": int(item.games), "pictures": int(item.pictures)})


static func _history_path() -> String:
	var root := DirAccess.open("res://")
	if root == null or root.is_link(".godot"): return ""
	var cache := DirAccess.open("res://.godot")
	if cache == null or cache.is_link("dcc_mcp_godot"): return ""
	if not cache.dir_exists("dcc_mcp_godot") and cache.make_dir("dcc_mcp_godot") != OK: return ""
	var base := DirAccess.open("res://.godot/dcc_mcp_godot")
	if base == null or base.is_link("receipts.json") or base.is_link("receipts.json.tmp"): return ""
	return "res://.godot/dcc_mcp_godot/receipts.json"


func _remember(value: Dictionary) -> void:
	# A historical count can never satisfy a current receipt.
	history.append({"at": Time.get_datetime_string_from_system(), "blocked": not value.visual_gate.passed,
		"games": value.played.get("games", 0), "pictures": value.pictures.get("count", 0)})
	if history.size() > KEPT_RUNS: history.pop_front()
	history_changed.emit()
	value.history_saved = false
	var path := _history_path()
	if path.is_empty(): return
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(history))
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		value.history_saved = DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) == OK


func shutdown() -> void:
	for task in _tasks: WorkerThreadPool.wait_for_task_completion(task.id)
	_tasks.clear()
	_requests.clear()


func request(id) -> void:
	_requests.append(id)


# The adapter went away: nobody waits for the answers.
func forget_requests() -> void:
	_requests.clear()


func process() -> void:
	for task in _tasks.duplicate():
		if not WorkerThreadPool.is_task_completed(task.id): continue
		WorkerThreadPool.wait_for_task_completion(task.id)
		_tasks.erase(task)
		task.then.call()
	# The files of a game that has just started are read first.
	if not _requests.is_empty() and _tasks.is_empty(): _compare()


# Reading a large project takes about a second: the editor must stay responsive.
func _in_thread(work: Callable, then: Callable) -> void:
	_tasks.append({"id": WorkerThreadPool.add_task(work), "then": then})


# --- The running game -----------------------------------------------------------

func game_started(session_id: int) -> void:
	var run := {"started_ms": Time.get_ticks_msec(), "ended_ms": 0, "files": {}, "pictures": 0, "caught": [], "errors": 0}
	var known: Dictionary = _runs.back().files if not _runs.is_empty() else {}
	_running[session_id] = run
	_runs.append(run)
	if _runs.size() > KEPT_RUNS: _runs.pop_front()
	var now := int(Time.get_unix_time_from_system())
	var read := {}
	_in_thread(func() -> void: read.files = _read_files(known, now), func() -> void: run.files = read.files)


func game_ended(session_id: int) -> void:
	if _running.has(session_id): _running[session_id].ended_ms = Time.get_ticks_msec()
	_running.erase(session_id)


func game_logged(session_id: int, entries: Array) -> void:
	var run: Dictionary = _running.get(session_id, {})
	if run.is_empty(): return
	for entry in entries:
		if not entry is Dictionary or entry.get("level") not in ERROR_LEVELS: continue
		run.errors += int(entry.get("count", 1))
		_add_caught(run.caught, entry)


func picture_taken(session_id: int, result: Dictionary) -> void:
	var paths: Array = result.get("paths", [result.get("path", "")])
	for path in paths: _pictures[path] = true
	var run: Dictionary = _running.get(session_id, {})
	if run.is_empty() or paths.is_empty(): return
	run.pictures += paths.size()
	run.last_picture = str(paths.back())
	run.pictured = Time.get_time_string_from_system()
	var last: Dictionary = result.frames.back() if result.has("frames") else result
	run.pixel_sha256 = str(last.get("pixel_sha256", ""))
	run.one_color = bool(last.get("one_color", false))


# --- Files (thread) -------------------------------------------------------------

func _list() -> Array:
	var found := []
	_checkpoints._list_files("res://", {"named": []}, {"error": ""}, found)
	return found.filter(func(item): return item[0].get_extension() not in IGNORED)


func _read_files(known: Dictionary, started: int) -> Dictionary:
	var files := {}
	for item in _list():
		var path: String = item[0]
		var time := int(FileAccess.get_modified_time(path))
		# Written while the game was starting: it may have read the older content.
		if time > started and time <= started + 60: continue
		var entry: Dictionary = known.get(path, {})
		if entry.is_empty() or entry.has("recent") or entry.size != item[1] or entry.time != time:
			entry = {"sha": "", "size": item[1], "time": time}
			var recent := absi(started - time) <= Checkpoints.RECENT_SECONDS
			if recent: entry.recent = true
			if (recent or path.get_extension() in Lab.TEXT_FILES) and item[1] <= MAX_HASHED_BYTES: entry.sha = Checkpoints.hash_of(FileAccess.get_file_as_bytes(path))
		files[path] = entry
	return files


# The project as it is now, read once and compared with each proof.
class Today extends RefCounted:
	var files := {}
	var scenes := {}
	var pictures := {}
	var checkpoints: Checkpoints
	var _known := []

	# The files that are not today what they were then.
	func changed_since(then: Dictionary) -> Array:
		for item in _known:
			if is_same(item[0], then): return item[1]
		var changed := []
		for path: String in files:
			if not pictures.has(path) and not _is_same(path, then.get(path, {})): changed.append(path)
		for path: String in then:
			if not files.has(path) and not pictures.has(path) and path.get_extension() not in IGNORED: changed.append(path)
		changed.sort()
		_known.append([then, changed])
		return changed

	func _is_same(path: String, entry: Dictionary) -> bool:
		if entry.is_empty(): return false
		var on_disk := not entry.has("unsaved") and _is_same_file(path, entry)
		if not entry.has("unsaved") and not scenes.has(path): return on_disk
		# The scene was not saved then, or is not saved now.
		if path.get_extension() != "tscn" or not (on_disk or entry.has("unsaved")): return false
		var before := checkpoints.content(entry) if entry.has("unsaved") else FileAccess.get_file_as_bytes(path)
		var now: PackedByteArray = scenes[path] if scenes.has(path) else FileAccess.get_file_as_bytes(path)
		return not before.is_empty() and not now.is_empty() and (before == now or without_ids(before) == without_ids(now))

	func _is_same_file(path: String, entry: Dictionary) -> bool:
		var file: Dictionary = files[path]
		if int(entry.size) != file.size: return false
		var same_time: bool = int(entry.time) == file.time
		if str(entry.sha).is_empty() or (same_time and not entry.has("recent")): return same_time
		if not file.has("sha"): file.sha = Checkpoints.hash_of(FileAccess.get_file_as_bytes(path))
		return entry.sha == file.sha

	# A scene gets other identifiers each time it is written under another name.
	static func without_ids(bytes: PackedByteArray) -> String:
		var section := RegEx.create_from_string("^\\[(gd_scene|ext_resource|sub_resource)\\b")
		var attribute := RegEx.create_from_string("\\b(id|path|type)=\"([^\"]*)\"")
		var use := RegEx.create_from_string("\\b(Ext|Sub)Resource\\(\"([^\"]*)\"\\)")
		var node_id := RegEx.create_from_string(" unique_id=\\d+")
		var names := {}
		var outside := []
		var lines := PackedStringArray()
		for line in bytes.get_string_from_utf8().split("\n"):
			var kind := section.search(line) if line.begins_with("[") else null
			if kind == null:
				if line.begins_with("[node "): line = node_id.sub(line, "")
				if "Resource(\"" in line:
					for found in use.search_all(line): line = line.replace(found.get_string(), "<%s>" % names.get(found.get_string(1) + found.get_string(2), ""))
				lines.append(line)
				continue
			var values := {}
			for found in attribute.search_all(line): values[found.get_string(1)] = found.get_string(2)
			match kind.get_string(1):
				"ext_resource":
					names["Ext" + values.get("id", "")] = values.get("path", "")
					outside.append("%s %s" % [values.get("type", ""), values.get("path", "")])
				"sub_resource":
					names["Sub" + values.get("id", "")] = "%s %d" % [values.get("type", ""), names.size()]
					lines.append("[%s]" % names["Sub" + values.get("id", "")])
		outside.sort()
		return "\n".join(outside) + "\n" + "\n".join(lines)


# --- The answer -----------------------------------------------------------------

func _compare() -> void:
	var ids := _requests
	_requests = []
	var today := Today.new()
	today.checkpoints = _checkpoints
	today.pictures = _pictures.duplicate()
	today.scenes = _checkpoints.read_unsaved_scenes().get("contents", {})
	for path in Checkpoints.unsaved_scenes(): today.scenes[path] = today.scenes.get(path, PackedByteArray())
	var proofs := {"plays": _lab.plays.duplicate(), "checks": _lab.checks.values(), "runs": _runs.map(func(run): return run.duplicate())}
	var then := {}
	for kind in proofs: then[kind] = proofs[kind].map(func(proof): return proof.files)
	var read := {}
	_in_thread(func() -> void:
		for item in _list(): today.files[item[0]] = {"size": item[1], "time": int(FileAccess.get_modified_time(item[0]))}
		for kind in then: read[kind] = then[kind].map(today.changed_since)
		for index in range(proofs.runs.size() - 1, -1, -1):
			var run: Dictionary = proofs.runs[index]
			if run.pictures > 0 and read.runs[index].is_empty():
				run.integrity = Evidence.verify(run.last_picture, run.get("pixel_sha256", ""))
				break
	, func() -> void:
		var value := _describe(proofs, read)
		var reasons := Evidence.blockers(value)
		value.visual_gate = {"passed": reasons.is_empty(), "blockers": reasons}
		if not history.is_empty(): value.previous_receipt = history.back().duplicate()
		_remember(value)
		for id in ids: _plugin._send_json({"type": "response", "id": id, "result": value}))


func _describe(proofs: Dictionary, changes: Dictionary) -> Dictionary:
	var fresh := func(kind: String) -> Array: return range(proofs[kind].size()).filter(func(index): return changes[kind][index].is_empty()).map(func(index): return proofs[kind][index])
	var played := _describe_plays(fresh.call("plays"), changes.plays)
	var pictures := _describe_pictures(fresh.call("runs"), proofs.runs, changes.runs)
	var proof := "none"
	if played.has("games"): proof = "played_and_pictured" if pictures.has("count") else "played"
	elif pictures.has("count"): proof = "pictured"
	var value := {"proof": proof, "say": [played.say, pictures.say], "tell_user": _advice(played, pictures), "played": played, "pictures": pictures}
	var checks: Array = fresh.call("checks")
	if not checks.is_empty(): value.checks = checks.map(func(item): return {"check": item.check, "errors": item.errors, "warnings": item.warnings})
	played.erase("say")
	pictures.erase("say")
	return value


static func _advice(played: Dictionary, pictures: Dictionary) -> String:
	if not played.has("games") and not pictures.has("count"):
		if pictures.has("game_ran_s"): return "This version was started, but nobody looked at it. Take a picture now (get_game_screenshot) and open it, or tell the user in plain words that you did not look."
		return "Nobody has run this version. Run it now (lab_play, then play_scene and get_game_screenshot), or tell the user in plain words that you changed the files and did not run the game."
	var text := "Give both lines to the user, in their language, with what you call done."
	if pictures.has("count"): return text + " Then say what you saw in the last picture. If you did not open it, say that instead."
	return text + " Nobody has seen this version on a screen: say so if the change is visible, or take a picture now."


func _describe_plays(plays: Array, changes: Array) -> Dictionary:
	if plays.is_empty():
		if not changes.is_empty(): return _outdated("Not played since the last change.", changes.back())
		if not Runner.is_supported(): return {"say": "Not played: hidden games need Windows or Linux."}
		return {"say": "Not played: no hidden game has run since the editor opened."}
	var value := {"games": 0, "failed": 0, "seconds_played": 0.0, "scenes": [], "caught": []}
	for play in plays:
		value.games += play.games
		value.failed += play.games - play.passed
		value.seconds_played = snappedf(value.seconds_played + play.seconds, 0.1)
		if play.scene not in value.scenes: value.scenes.append(play.scene)
		for failure in play.failures: _add_caught(value.caught, failure)
		if play.has("note"): value.note = play.note
	value.say = "Played out of sight: %s of %s, %s s of play in all. " % [_count(value.games, "game"), ", ".join(value.scenes), str(value.seconds_played).trim_suffix(".0")]
	value.say += "Nothing broke." if value.failed == 0 else "%d failed: %s" % [value.failed, _first(value.caught)]
	if value.has("note"): value.say += " " + value.note
	return value


func _describe_pictures(fresh: Array, runs: Array, changes: Array) -> Dictionary:
	var pictured := fresh.filter(func(run): return run.pictures > 0)
	var value := {"game_ran_s": 0.0, "errors": 0, "caught": []}
	for run in fresh:
		value.game_ran_s = snappedf(value.game_ran_s + ((run.ended_ms if run.ended_ms > 0 else Time.get_ticks_msec()) - run.started_ms) / 1000.0, 0.1)
		value.errors += run.errors
		for error in run.caught: _add_caught(value.caught, error)
	if fresh.is_empty():
		for index in range(runs.size() - 1, -1, -1):
			if runs[index].pictures > 0: return _outdated("Not looked at since the last change.", changes[index])
		return {"say": "Not looked at: no picture of the running game was taken since the editor opened."}
	var ran := "The game ran for %s s" % str(value.game_ran_s).trim_suffix(".0")
	if pictured.is_empty(): value.say = "Not looked at: no picture of this version was taken. %s" % ran
	else:
		var last: Dictionary = pictured.back()
		value.count = pictured.reduce(func(sum, run): return sum + run.pictures, 0)
		value.integrity = last.get("integrity", "unverified")
		value.last = last.last_picture
		value.taken_at = last.pictured
		value.say = "%s of the running game, the last one at %s in %s. " % [_count(value.count, "picture"), value.taken_at, value.last]
		if last.one_color:
			value.one_color = true
			value.say += "It is a single color: there is nothing to see in it. "
		value.say += ran
	if value.errors > 0: value.say += " and logged %s: %s" % [_count(value.errors, "error"), _first(value.caught)]
	else: value.say += " and logged no error." if _plugin._commands.capabilities().captures_log() else "."
	return value


static func _outdated(text: String, changed: Array) -> Dictionary:
	var said := ", ".join(changed.slice(0, MAX_FILES_SAID))
	if changed.size() > MAX_FILES_SAID: said += " and %d more" % (changed.size() - MAX_FILES_SAID)
	return {"say": "%s Different now: %s." % [text, said], "changed_since": changed.slice(0, MAX_FILES_SHOWN), "files_changed": changed.size()}


static func _add_caught(list: Array, problem: Dictionary) -> void:
	var item := {"message": str(problem.get("message", ""))}
	if not str(problem.get("file", "")).is_empty(): item.merge({"file": problem.file, "line": int(problem.get("line", 0))})
	if item not in list and list.size() < MAX_CAUGHT: list.append(item)


static func _first(caught: Array) -> String:
	if caught.is_empty(): return "no message."
	var item: Dictionary = caught[0]
	return item.message.trim_suffix(".") + (" (%s:%d)." % [item.file, item.line] if item.has("file") else ".")


static func _count(number: int, name: String) -> String:
	return "%d %s%s" % [number, name, "" if number == 1 else "s"]


# One line for the person, in the activity of Director Studio.
static func summary(value: Dictionary) -> String:
	var played: Dictionary = value.get("played", {})
	var pictures: Dictionary = value.get("pictures", {})
	var left: String = Text.get_text("receipt_not_played")
	if played.has("games"): left = Text.get_text("receipt_played") % played.games if played.failed == 0 else Text.get_text("receipt_failed") % [played.failed, played.games]
	return "%s · %s" % [left, Text.get_text("receipt_pictures") % pictures.count if pictures.has("count") else Text.get_text("receipt_not_seen")]
