@tool
extends RefCounted
# The Labo: experiments on the game, played out of sight at many times its speed.
#
#   play        does the game hold for these inputs, these rules, these seeds?
#   find_cause  which change broke it, down to the lines
#   compare     what one version does differently from another, frame by frame
#   variants    which of these settings or edits works best
#   guard       plays again after each change of the AI and says when it breaks
#
# Nothing here writes to the project. Older versions come from the checkpoints
# and are laid over the files in the memory of the hidden game (lab_player.gd).

signal changed
signal guard_switched(on: bool)
# The guard saw the changes of the AI break the game.
signal broken

const Runner = preload("res://addons/dcc_mcp_godot/lab_runner.gd")
const Diff = preload("res://addons/dcc_mcp_godot/lab_diff.gd")
const Scenario = preload("res://addons/dcc_mcp_godot/lab_scenario.gd")
const Checkpoints = preload("res://addons/dcc_mcp_godot/studio_checkpoints.gd")
const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const Checkup = preload("res://addons/dcc_mcp_godot/checkup.gd")

const TOOLS := {
	"lab_play": "play",
	"lab_find_cause": "find_cause",
	"lab_compare": "compare",
	"lab_try_variants": "variants",
	"lab_tune": "tune",
	"check_project": "project",
	"check_world": "world",
	"check_interface": "interface",
	"repair_model": "repair",
}
const OTHER_TOOLS := ["lab_result", "lab_cancel", "list_checkpoints"]
const DEFAULT_WAIT_S := 30
const MAX_WAIT_S := 45
# Reading every value of the game at each frame takes time.
const COMPARE_SECONDS := 10
const MAX_VARIANTS := 24
const MAX_GAMES := 160
const MAX_FAILURES := 8
const MAX_EVENTS_SHOWN := 40
const MAX_LINES_SHOWN := 40
const KEPT_JOBS := 12
const GUARD_PAUSE_MS := 2500
const MARGIN_FRAMES := 120
const TEXT_FILES := ["gd", "tscn", "tres", "cfg", "json", "txt", "csv", "gdshader", "gdshaderinc", "godot", "md", "xml", "yaml", "yml", "ini"]
const SETTINGS_FILE := "res://project.godot"
const IMPORT_MS := 180000
const QUIET_FRAMES := 3
const MAX_TOUCHED := 20
const KEPT_PLAYS := 20

# The running experiment, or the last one.
var job := {}
var guard_enabled := false
# The checkpoint made before the first change of the AI in this session.
var session_point := ""
# {"status": "" | "running" | "passed" | "failed", "time", "result"}
var guard := {"status": ""}
# What was asked when the game last failed, to look for the cause of that.
var failing_params := {}
# The games and the last checks that went to their end, with the files they were
# made with. The receipt compares those files with the ones of today.
var plays: Array[Dictionary] = []
var checks := {}

var _plugin
var _checkpoints: Checkpoints
var _runner := Runner.new()

var _jobs := {}
var _sequence := 0
var _waits: Array[Dictionary] = []
var _guard_due_ms := 0
var _guard_params := {}


func _init(plugin, checkpoints: Checkpoints) -> void:
	_plugin = plugin
	_checkpoints = checkpoints


static func handles(name: String) -> bool:
	return TOOLS.has(name) or name in OTHER_TOOLS


func is_busy() -> bool:
	return job.get("status") == "running"


func shutdown() -> void:
	cancel()
	_runner.shutdown()


# --- Requests of the AI ---------------------------------------------------------

func request(id, name: String, params: Dictionary) -> void:
	# The adapter must get the answer before it gives up.
	var limit_s: float = minf(MAX_WAIT_S, _plugin._studio.request_timeout_ms / 1000.0 - 5)
	var wait_ms := int(clampf(float(params.get("wait_s", DEFAULT_WAIT_S)), 0, maxf(0, limit_s)) * 1000)
	match name:
		"list_checkpoints":
			_reply(id, {"checkpoints": _describe_points()})
		"lab_cancel":
			var was_busy := is_busy()
			cancel()
			_reply(id, {"cancelled": was_busy})
		"lab_result":
			var wanted: Dictionary = _jobs.get(str(params.get("job", job.get("id", ""))), {})
			if wanted.is_empty(): _reply(id, {"__error__": "No such experiment. Start one with lab_play."})
			elif wanted.status == "running": _waits.append({"id": id, "job": wanted, "deadline_ms": Time.get_ticks_msec() + wait_ms})
			else: _reply(id, _describe(wanted))
		_:
			var started := start(TOOLS[name], params)
			if started.has("error"): _reply(id, {"__error__": started.error})
			else: _waits.append({"id": id, "job": started, "deadline_ms": Time.get_ticks_msec() + wait_ms})


func _reply(id, result: Dictionary) -> void:
	if result.has("__error__"): _plugin._send_json({"type": "response", "id": id, "error": {"code": -32000, "message": result.__error__}})
	else: _plugin._send_json({"type": "response", "id": id, "result": result})


func _describe(wanted: Dictionary) -> Dictionary:
	var value := {"job": wanted.id, "status": wanted.status, "games_played": wanted.games, "seconds": snappedf((wanted.get("ended_ms", Time.get_ticks_msec()) - wanted.started_ms) / 1000.0, 0.1)}
	if wanted.status == "running": value.note = "Still playing. Call lab_result with this job to wait for the end."
	value.merge(wanted.result)
	if guard_enabled and wanted.kind != "guard": value.guard = guard.status
	return value


func _describe_points() -> Array:
	var points := []
	for point in _checkpoints.points: points.append(_describe_point(point))
	points.reverse()
	return points


static func _describe_point(point: Dictionary) -> Dictionary:
	var value := {"id": point.id, "time": Time.get_datetime_string_from_unix_time(int(point.time)) + "Z", "label": point.label, "files_changed": point.changed}
	if not point.get("actions", []).is_empty(): value.actions = point.actions
	return value


# The adapter went away: nobody waits for the answers.
func forget_waits() -> void:
	_waits.clear()


# The user pressed Stop.
func stop(code: int, message: String) -> void:
	for wait in _waits: _plugin._send_json({"type": "response", "id": wait.id, "error": {"code": code, "message": message}})
	_waits.clear()
	if is_busy() and not job.by_user: cancel()


func process() -> void:
	_runner.process()
	var now := Time.get_ticks_msec()
	for wait in _waits.duplicate():
		if wait.job.status == "running" and now < wait.deadline_ms: continue
		_waits.erase(wait)
		_reply(wait.id, _describe(wait.job))
	if _guard_due_ms > 0 and now > _guard_due_ms and not is_busy() and not _checkpoints.busy:
		_guard_due_ms = 0
		start("guard", _guard_params)


# --- Experiments ----------------------------------------------------------------

func start(kind: String, params: Dictionary, by_user := false) -> Dictionary:
	if is_busy():
		if job.kind != "guard": return {"error": "The Labo is already playing %s. Wait with lab_result, or stop it with lab_cancel." % job.id}
		cancel()
	if not Runner.is_supported(): return {"error": "The Labo needs Windows or Linux: elsewhere it cannot keep the saves of the player apart"}
	if kind == "compare" and not params.has("seconds"): params = params.merged({"seconds": COMPARE_SECONDS})
	var scenario := Checkup.parse(kind, params) if kind in Checkup.KINDS else Scenario.parse(params)
	if scenario.has("error"): return scenario
	if kind == "variants":
		var variants := Scenario.parse_variants(params, MAX_VARIANTS)
		if variants.has("error"): return variants
		scenario.merge(variants, true)
	_sequence += 1
	job = {"id": "lab-%d" % _sequence, "kind": kind, "status": "running", "step": kind, "games": 0, "started_ms": Time.get_ticks_msec(), "started": int(Time.get_unix_time_from_system()), "scenario": scenario, "result": {}, "params": params, "by_user": by_user or kind == "guard", "folders": []}
	_jobs[job.id] = job
	if _jobs.size() > KEPT_JOBS: _jobs.erase(_jobs.keys()[0])
	if kind == "guard": guard = {"status": "running", "time": Time.get_time_string_from_system()}
	_work(job)
	changed.emit()
	return job


func cancel() -> void:
	if not is_busy(): return
	var stopped := job
	stopped.status = "cancelled"
	stopped.ended_ms = Time.get_ticks_msec()
	if stopped.kind == "guard": guard.status = ""
	_runner.cancel_all()
	changed.emit()


func _work(current: Dictionary) -> void:
	var result := {}
	match current.kind:
		"play": result = await _play_scenario(current)
		"guard": result = await _guard(current)
		"find_cause": result = await _find_cause(current)
		"compare": result = await _compare(current)
		"variants": result = await _try_variants(current)
		_: result = await Checkup.new(self).run(current)
	for folder in current.folders: _runner.remove_folder(folder)
	if current.status != "running": return
	var moved := _file_changed_since(current) if not result.has("problem") else ""
	if result.has("saved"): project_changed()
	if not moved.is_empty(): result.moved = "%s changed while the Labo was playing. Play again to be sure." % moved
	current.result = result
	current.status = "failed" if result.has("problem") else "done"
	current.ended_ms = Time.get_ticks_msec()
	_keep_proof(current)
	if current.kind in ["play", "guard"] and result.has("verdict"): failing_params = {} if result.verdict in ["passed", "findings"] else current.params
	changed.emit()
	if current.kind == "guard" and guard.status == "failed": broken.emit()


func _keep_proof(current: Dictionary) -> void:
	if current.has("played"):
		plays.append(current.played.merged({"files": current.disk}))
		if plays.size() > KEPT_PLAYS: plays.pop_front()
	if current.status == "done" and current.result.has("warnings"):
		var check: String = "code" if current.kind == "guard" else (", ".join(current.scenario.areas) if current.kind == "project" else current.kind)
		checks[check] = {"check": check, "errors": current.result.errors, "warnings": current.result.warnings, "files": current.disk}


# The hidden games read the files on disk: were they still the same at the end?
static func _file_changed_since(current: Dictionary) -> String:
	for path: String in current.get("disk", {}):
		var entry: Dictionary = current.disk[path]
		if entry.has("unsaved") or _is_generated(path): continue
		var time := FileAccess.get_modified_time(path)
		# An identical checkpoint keeps the file times of an earlier day.
		if time != int(entry.time) and (time == 0 or time >= current.started): return path
	return ""


func _step(current: Dictionary, step: String) -> void:
	current.step = step
	changed.emit()


# Play games for an experiment. Once it is cancelled, or has played too many,
# every game answers "cancelled" and the experiment runs to its end at once.
func _games(current: Dictionary, plays: Array, enough := Callable()) -> Array:
	if current.status != "running" or current.games + plays.size() > current.get("max_games", MAX_GAMES):
		current.exhausted = true
		return plays.map(func(_play): return {"status": "cancelled"})
	current.games += plays.size()
	var results: Array = await _runner.play(plays, enough)
	changed.emit()
	return results


static func _failed(result: Dictionary) -> bool:
	return result.status == "failed"


# The same failure can move by a few lines from one version to the next.
static func _same_failure(result: Dictionary, failure: Dictionary) -> bool:
	if result.status != "failed": return false
	for key in ["kind", "rule", "message", "file", "function"]:
		if key == "message" and failure.kind == "crash": continue
		if result.failure.get(key) != failure.get(key): return false
	return true


# --- play -----------------------------------------------------------------------

func _play_scenario(current: Dictionary) -> Dictionary:
	var scenario: Dictionary = current.scenario
	var version := await _present(current)
	if version.has("problem"): return version
	var plays := _plays(scenario, version)
	var results := await _games(current, plays)
	var value := _summary(scenario, plays, results)
	if value.has("verdict") and current.status == "running":
		current.played = {"scene": scenario.scene, "games": value.of, "passed": value.passed, "seconds": value.seconds_played, "failures": value.get("failures", [])}
		var notes := []
		if value.has("note"): notes.append(value.note)
		if scenario.allow_errors: notes.append("Script errors were ignored.")
		if not scenario.set.is_empty(): notes.append("Some properties were changed for the test.")
		if not notes.is_empty(): current.played.note = " ".join(notes)
	if value.get("verdict") == "passed": value.look = Checkup.LOOK
	var first := results.find_custom(_failed)
	if first >= 0 and scenario.shrink and not plays[first].events.is_empty():
		_step(current, "shrink")
		var play := await _shrink_inputs(current, plays[first], results[first].failure)
		value.smallest_inputs = _events_shown(play.events)
	return value


func _plays(scenario: Dictionary, version: Dictionary) -> Array:
	return scenario.seeds.map(func(number): return _play_of(scenario, version, number))


func _play_of(scenario: Dictionary, version: Dictionary, number: int) -> Dictionary:
	return {
		"seed": number, "packs": version.packs, "settings": version.settings,
		"scene": scenario.scene, "arguments": scenario.arguments, "frames": scenario.frames, "events": Scenario.events_for(scenario, number),
		"set": scenario.set, "expect": scenario.expect, "measure": scenario.measure,
		"allow_errors": scenario.allow_errors, "may_quit": scenario.may_quit, "trace": "", "compare": false,
	}


func _summary(scenario: Dictionary, plays: Array, results: Array) -> Dictionary:
	var passed := 0
	var failures := []
	for index in results.size():
		var result: Dictionary = results[index]
		if result.status == "passed": passed += 1
		if not result.has("failure") or result.status == "passed": continue
		if result.status in ["invalid", "error"]: return {"problem": result.failure.message}
		var known := failures.find_custom(func(other): return _same_failure(result, other))
		if known >= 0:
			failures[known].games += 1
			failures[known].seeds.append(plays[index].seed)
		elif failures.size() < MAX_FAILURES: failures.append(result.failure.merged({"games": 1, "seeds": [plays[index].seed]}))
	var value := {"verdict": "passed" if failures.is_empty() else "failed", "passed": passed, "of": results.size(), "seconds_played": snappedf(results.reduce(func(sum, result): return sum + float(result.get("time", 0)), 0.0), 0.1)}
	if not failures.is_empty(): value.failures = failures
	if not scenario.measure.is_empty(): value.measures = _average(results)
	var touched := _touched(scenario, results)
	if not touched.is_empty(): value.bot = touched
	if results.any(func(result): return result.get("errors_watched") == false): value.note = "This Godot cannot report script errors to the Labo (4.5 or newer is needed): only the rules were checked."
	return value


# "It held" means little when the bot stayed on the title screen: say what it
# clicked, the most used buttons first.
static func _touched(scenario: Dictionary, results: Array) -> Dictionary:
	if scenario.events != null: return {}
	var buttons := {}
	var clicks := 0
	for result in results:
		clicks += int(result.get("clicks", 0))
		for name in result.get("touched", {}): buttons[name] = buttons.get(name, 0) + result.touched[name]
	if clicks == 0: return {}
	var names := buttons.keys()
	names.sort_custom(func(left, right): return buttons[left] > buttons[right])
	var shown := {}
	for name in names.slice(0, MAX_TOUCHED): shown[name] = buttons[name]
	var value := {"clicks": clicks, "buttons": shown}
	if names.size() > MAX_TOUCHED: value.more_buttons = names.size() - MAX_TOUCHED
	if names.is_empty(): value.note = "The bot met no button. Check with `measure` that the game had really started, or give `arguments`, `set` or `events` that start it."
	return value


static func _average(results: Array) -> Dictionary:
	var sums := {}
	for result in results:
		for name in result.get("measures", {}):
			var value = result.measures[name]
			if not (value is int or value is float): sums[name] = value
			elif not sums.has(name) or sums[name] is Array: sums[name] = sums.get(name, []) + [float(value)]
	for name in sums:
		if sums[name] is Array: sums[name] = snappedf(sums[name].reduce(func(sum, item): return sum + item) / sums[name].size(), 0.001)
	return sums


# Remove inputs as long as the game still fails the same way.
func _shrink_inputs(current: Dictionary, play: Dictionary, failure: Dictionary) -> Dictionary:
	# What was pressed after the failure cannot have caused it.
	play = play.merged({"events": play.events.filter(func(event): return event.frame <= failure.frame), "frames": mini(play.frames, int(failure.frame) + MARGIN_FRAMES)}, true)
	var units := Scenario.pairs(play.events)
	var without := func(kept: Array) -> Dictionary:
		var copy := play.duplicate()
		copy.events = Scenario.join(units, kept)
		return copy
	var alone: Array = await _games(current, [without.call([])])
	if _same_failure(alone[0], failure): return without.call([])
	var kept: Array = await Diff.smallest(units.size(), func(candidates: Array) -> int:
		var results := await _games(current, candidates.map(without), _same_failure.bind(failure))
		return results.find_custom(_same_failure.bind(failure)))
	return without.call(kept)


static func _events_shown(events: Array) -> Array:
	return events.slice(0, MAX_EVENTS_SHOWN).map(func(event): return {"type": event.type, "params": event.params, "frame": event.frame})


# --- Versions of the project ----------------------------------------------------

# Record the project as it is now, unsaved scenes included.
func _present(current: Dictionary) -> Dictionary:
	if not await _imported(): return {"problem": "Godot is still importing the project: try again when it is done"}
	while _checkpoints.busy: await _checkpoints.finished
	_checkpoints.begin(Text.get_text("checkpoint_lab"), "lab")
	var result: Dictionary = await _checkpoints.finished
	if result.has("error"): return {"problem": "The project could not be recorded: %s" % result.error}
	current.disk = _checkpoints.files_of(_checkpoints.points.back())
	return _version(current, current.disk)


# A game started during an import finds models and sounds that do not exist yet,
# and fails for a reason that is not in the project.
func _imported() -> bool:
	var files := EditorInterface.get_resource_filesystem()
	var tree := Engine.get_main_loop() as SceneTree
	var stop := Time.get_ticks_msec() + IMPORT_MS
	var quiet := 0
	while quiet < QUIET_FRAMES:
		if Time.get_ticks_msec() > stop: return false
		await tree.process_frame
		quiet = 0 if files.is_scanning() or (files.has_method("is_importing") and files.call("is_importing")) else quiet + 1
	return true


# What a hidden game needs to play these files instead of those on disk:
# {"packs", "settings"} or {"problem"}.
func _version(current: Dictionary, files: Dictionary) -> Dictionary:
	var contents := {}
	var settings := {}
	var disk: Dictionary = current.disk
	for path: String in files:
		if disk.has(path) and not disk[path].has("unsaved") and Checkpoints.same_content(disk[path], files[path]): continue
		if _is_generated(path) or files.has(path + ".import"): continue
		if not _is_kept(files[path]): return {"problem": "The older content of %s was too large to keep" % path}
		if path.get_extension() == "cs": return {"problem": "C# code would have to be built again: %s" % path}
		var bytes := _bytes(files[path])
		if path == SETTINGS_FILE: settings = _settings_of(bytes)
		else: contents[path] = bytes
	for path: String in disk:
		if not files.has(path) and not _is_generated(path): contents[path] = null
	var classes := {}
	for item in ProjectSettings.get_global_class_list(): classes[str(item["class"])] = item.path
	for path: String in contents:
		if path.get_extension() != "gd" or contents[path] == null: continue
		var name := _class_of(contents[path].get_string_from_utf8())
		if not name.is_empty() and classes.get(name) != path: return {"problem": "The class %s no longer exists in the project" % name}
	if contents.is_empty(): return {"packs": [], "settings": settings}
	var folder := _runner.new_folder()
	if folder.is_empty(): return {"problem": "The temporary folder cannot be written"}
	current.folders.append(folder)
	var pack := _runner.make_pack(folder, contents)
	return {"problem": "The other version could not be prepared"} if pack.is_empty() else {"packs": [pack], "settings": settings}


# Files Godot derives from others. The hidden game uses those of today.
static func _is_generated(path: String) -> bool:
	return path.get_extension() in ["uid", "import"]


static func _is_kept(entry: Dictionary) -> bool:
	return entry.has("bytes") or entry.has("pack")


func _bytes(entry: Dictionary) -> PackedByteArray:
	return entry.bytes if entry.has("bytes") else _checkpoints.content(entry)


static func _settings_of(bytes: PackedByteArray) -> Dictionary:
	var now := ConfigFile.new()
	now.load(SETTINGS_FILE)
	var then := ConfigFile.new()
	then.parse(bytes.get_string_from_utf8())
	var changes := Checkpoints.setting_changes(now, then)
	for name: String in changes.keys():
		if name.begins_with("editor_plugins/") or name == "autoload/DccMcpRuntimePeer": changes.erase(name)
	return changes


static func _class_of(source: String) -> String:
	var found := RegEx.create_from_string("(?m)^\\s*(?:@\\w+\\s+)*class_name\\s+(\\w+)").search(source)
	return found.get_string(1) if found != null else ""


# Play the same game on several versions. A version that cannot be played gives
# the status "unknown".
func _versions(current: Dictionary, play: Dictionary, versions: Array, enough := Callable()) -> Array:
	var plays := []
	var results := []
	for files in versions:
		var version := _version(current, files)
		if version.has("problem"):
			results.append({"status": "unknown", "failure": {"kind": "lab", "message": version.problem}})
			continue
		results.append({})
		plays.append(play.merged({"packs": version.packs, "settings": version.settings}, true))
	var played := await _games(current, plays, enough)
	for index in results.size():
		if results[index].is_empty(): results[index] = played.pop_front()
	return results


# --- find_cause -----------------------------------------------------------------

func _find_cause(current: Dictionary) -> Dictionary:
	var scenario: Dictionary = current.scenario
	var version := await _present(current)
	if version.has("problem"): return version
	var plays := _plays(scenario, version)
	var results := await _games(current, plays, _failed)
	var first := results.find_custom(_failed)
	if first < 0:
		var problem := results.find_custom(func(result): return result.status in ["invalid", "error"])
		if problem >= 0: return {"problem": results[problem].failure.message}
		return {"verdict": "not_failing", "of": results.size(), "note": "The game holds with this scenario. Add a rule in `expect`, other inputs or more seeds."}
	var play: Dictionary = plays[first]
	var failure: Dictionary = results[first].failure
	var again := await _games(current, [play, play])
	if not again.all(_same_failure.bind(failure)): return {"verdict": "unstable", "failure": failure, "replays": again.map(func(result): return result.get("failure", {}).get("message", result.status)), "note": "The same inputs do not always fail. Something in the game does not depend on the seed: randomize(), the real clock, threads or the network."}
	if scenario.shrink and not play.events.is_empty():
		_step(current, "shrink")
		play = await _shrink_inputs(current, play, failure)
	# Leave older versions some time, but not the whole game.
	play = play.merged({"frames": mini(plays[first].frames, int(failure.frame) * 2 + MARGIN_FRAMES)}, true)
	var value := {"failure": failure, "seed": play.seed, "inputs": _events_shown(play.events)}
	_step(current, "search")
	var points := _checkpoints.points.duplicate()
	var span := await _search_points(current, points, play, failure)
	if span.x < 0:
		value.verdict = "always_failing" if span.y == 0 else "unknown_origin"
		value.note = "It already fails in the oldest checkpoint." if span.y == 0 else "No checkpoint could be played without this failure."
		return value
	_step(current, "narrow")
	var good: Dictionary = _checkpoints.files_of(points[span.x])
	var bad: Dictionary = _checkpoints.files_of(points[span.y])
	var changes := _changes_between(good, bad)
	var guilty := await _narrow(current, changes, good, bad, play, failure)
	value.verdict = "found"
	value.broken_by = guilty.map(_describe_change.bind(good, bad))
	value.last_good = _describe_point(points[span.x])
	value.first_bad = _describe_point(points[span.y])
	value.innocent_changes = changes.size() - guilty.size()
	_step(current, "confirm")
	value.merge(await _confirm(current, guilty, good, bad, play))
	if current.has("exhausted"): value.note = "Stopped after %d games: the list of changes may not be the smallest one." % MAX_GAMES
	return value


# Returns (last checkpoint that holds, first one that fails after it), with
# x = -1 when none holds. Several checkpoints are played at the same time.
func _search_points(current: Dictionary, points: Array, play: Dictionary, failure: Dictionary) -> Vector2i:
	var verdicts := {points.size() - 1: "fails"}
	var good := -1
	var bad := points.size() - 1
	while current.status == "running":
		var open := range(good + 1, bad).filter(func(index): return not verdicts.has(index))
		if open.is_empty(): break
		var chosen := {}
		if good < 0: chosen[open[0]] = true
		var count := mini(_runner.slots, open.size())
		@warning_ignore("integer_division")
		for part in count: chosen[open[open.size() * (part + 1) / (count + 1)]] = true
		var indices := chosen.keys()
		var results := await _versions(current, play, indices.map(func(index): return _checkpoints.files_of(points[index])))
		for index in indices.size():
			var result: Dictionary = results[index]
			verdicts[indices[index]] = "holds" if result.status == "passed" else ("fails" if _same_failure(result, failure) else "unknown")
		# The failure that matters is the one that is still there.
		for index in points.size():
			if verdicts.get(index) == "holds": good = index
		for index in range(points.size() - 1, good, -1):
			if verdicts.get(index) == "fails": bad = index
	return Vector2i(good, bad)


# Every separate change from one version to the next: lines in text files, whole
# files otherwise.
func _changes_between(good: Dictionary, bad: Dictionary) -> Array:
	var changes := []
	var paths := good.keys()
	for path in bad:
		if not good.has(path): paths.append(path)
	paths.sort()
	for path: String in paths:
		if _is_generated(path) or Checkpoints.same_content(good.get(path, {}), bad.get(path, {})): continue
		if good.has(path) and bad.has(path) and path.get_extension() in TEXT_FILES and _is_kept(good[path]) and _is_kept(bad[path]):
			for change in Diff.changes(_lines(good[path]), _lines(bad[path])): changes.append({"file": path, "lines": change})
		else: changes.append({"file": path})
	return changes


# Windows line endings are left out: tools that rewrite a file often change them.
func _lines(entry: Dictionary) -> PackedStringArray:
	return _bytes(entry).get_string_from_utf8().replace("\r\n", "\n").split("\n")


# The files of `good` with only some of the changes that lead to `bad`.
func _mix(good: Dictionary, bad: Dictionary, chosen: Array) -> Dictionary:
	var files := good.duplicate()
	var edits := {}
	for change in chosen:
		if change.has("lines"): edits.get_or_add(change.file, []).append(change.lines)
		elif bad.has(change.file): files[change.file] = bad[change.file]
		else: files.erase(change.file)
	for path in edits: files[path] = _text_entry("\n".join(Diff.apply(_lines(good[path]), edits[path])))
	return files


static func _text_entry(text: String) -> Dictionary:
	var bytes := text.to_utf8_buffer()
	return {"bytes": bytes, "sha": Checkpoints.hash_of(bytes), "size": bytes.size(), "time": 0}


func _narrow(current: Dictionary, changes: Array, good: Dictionary, bad: Dictionary, play: Dictionary, failure: Dictionary) -> Array:
	var smallest := func(groups: Array) -> Array:
		var flatten := func(kept: Array) -> Array:
			var chosen := []
			for index in kept: chosen.append_array(groups[index])
			return chosen
		var kept: Array = await Diff.smallest(groups.size(), func(candidates: Array) -> int:
			var versions := candidates.map(func(candidate): return _mix(good, bad, flatten.call(candidate)))
			var results := await _versions(current, play, versions, _same_failure.bind(failure))
			return results.find_custom(_same_failure.bind(failure)))
		return flatten.call(kept)
	# Whole files first: most of them have nothing to do with it.
	var by_file := {}
	for change in changes: by_file.get_or_add(change.file, []).append(change)
	var left: Array = await smallest.call(by_file.values())
	return await smallest.call(left.map(func(change): return [change]))


func _describe_change(change: Dictionary, good: Dictionary, bad: Dictionary) -> Dictionary:
	if not change.has("lines"): return {"file": change.file, "change": "removed" if not bad.has(change.file) else ("changed" if good.has(change.file) else "added")}
	var value := {"file": change.file, "line": change.lines.after_start + 1, "removed": _short_text(change.lines.removed), "added": _short_text(change.lines.added)}
	var lines := _lines(bad[change.file])
	if change.file.get_extension() in ["tscn", "tres"]:
		for index in range(mini(change.lines.after_start, lines.size() - 1), -1, -1):
			if lines[index].begins_with("["):
				value.section = lines[index]
				break
	return value


static func _short_text(lines: PackedStringArray) -> String:
	if lines.size() <= MAX_LINES_SHOWN: return "\n".join(lines)
	return "%s\n[… %d more lines]" % ["\n".join(lines.slice(0, MAX_LINES_SHOWN)), lines.size() - MAX_LINES_SHOWN]


# The counter-test: take only the guilty change out of the present project.
func _confirm(current: Dictionary, guilty: Array, good: Dictionary, bad: Dictionary, play: Dictionary) -> Dictionary:
	var files: Dictionary = current.disk.duplicate()
	for change in guilty:
		var path: String = change.file
		if not change.has("lines"):
			if not good.has(path): return {"confirmed": false, "confirmation": "This file was added, so it cannot simply be taken out."}
			files[path] = good[path]
			continue
		if not files.has(path): return {"confirmed": false, "confirmation": "%s is gone since." % path}
		var text := "\n" + "\n".join(_lines(files[path])) + "\n"
		var before := _around(change.lines, _lines(bad[path]), change.lines.added)
		var after := _around(change.lines, _lines(bad[path]), change.lines.removed)
		if text.count(before) != 1: return {"confirmed": false, "confirmation": "These lines of %s have changed since." % path}
		text = text.replace(before, after)
		files[path] = _text_entry(text.substr(1, text.length() - 2))
	var results := await _versions(current, play, [files])
	if results[0].status == "passed": return {"confirmed": true, "confirmation": "Without this change alone, today's project no longer fails."}
	if results[0].has("failure"): return {"confirmed": false, "confirmation": "Without this change, today's project fails differently: %s" % results[0].failure.message}
	return {"confirmed": false, "confirmation": "Not checked."}


# Lines with their neighbours, so that they are found at the right place.
static func _around(change: Dictionary, lines: PackedStringArray, middle: PackedStringArray) -> String:
	var from: int = change.after_start
	var to: int = from + change.added.size()
	var block := lines.slice(maxi(0, from - 2), from) + middle + lines.slice(to, to + 2)
	return "\n" + "\n".join(block) + "\n"


# --- compare --------------------------------------------------------------------

func _compare(current: Dictionary) -> Dictionary:
	var scenario: Dictionary = current.scenario
	var version := await _present(current)
	if version.has("problem"): return version
	var points := _checkpoints.points
	var wanted := str(current.params.get("checkpoint", ""))
	var index := points.size() - 2 if wanted.is_empty() else points.find_custom(func(point): return point.id == wanted)
	if index < 0: return {"problem": "There is no older checkpoint to compare with" if wanted.is_empty() else "No checkpoint has this id. list_checkpoints gives them."}
	var older := _version(current, _checkpoints.files_of(points[index]))
	if older.has("problem"): return older
	var folder := _runner.new_folder()
	current.folders.append(folder)
	var number: int = scenario.seeds[0]
	# Going on after an error shows what it leads to.
	var before := _play_of(scenario, older, number).merged({"trace": folder.path_join("trace.bin"), "allow_errors": true, "may_quit": true, "expect": []}, true)
	var first: Dictionary = (await _games(current, [before]))[0]
	if first.status != "passed": return {"problem": "The older version cannot be played: %s" % first.get("failure", {}).get("message", first.status)}
	var again := before.merged({"compare": true}, true)
	var after := again.merged({"packs": version.packs, "settings": version.settings}, true)
	var results := await _games(current, [again, after])
	if results.any(func(result): return result.status != "passed"): return {"problem": "The present version cannot be played: %s" % results[1].get("failure", {}).get("message", results[1].status)}
	# What differs between two games of the same version proves nothing.
	var noise := {}
	for item in results[0].differences: noise[[item.node, item.property]] = true
	var differences: Array = results[1].differences.filter(func(item): return not noise.has([item.node, item.property]))
	var at_start := differences.filter(func(item): return item.frame <= 1)
	var later := differences.filter(func(item): return item.frame > 1)
	for item in differences: item.time = snappedf(item.frame / float(Runner.FPS), 0.01)
	var value := {
		"verdict": "same" if differences.is_empty() else "different",
		"compared_with": _describe_point(points[index]),
		"seed": number,
		"seconds_played": first.time,
		"different_from_the_start": at_start,
		"consequences": later,
	}
	if not noise.is_empty():
		value.random = noise.keys().slice(0, MAX_FAILURES).map(func(item): return "%s.%s" % item)
		value.note = "%d values were left out: they also differ between two games of the same version." % noise.size()
	if not scenario.measure.is_empty(): value.measures = {"before": first.measures, "after": results[1].measures}
	for side in [["errors_before", first], ["errors_after", results[1]]]:
		if not side[1].errors.is_empty(): value[side[0]] = side[1].errors
	return value


# --- variants -------------------------------------------------------------------

func _try_variants(current: Dictionary) -> Dictionary:
	var scenario: Dictionary = current.scenario
	var version := await _present(current)
	if version.has("problem"): return version
	var variants: Array = [{"name": Text.get_text("lab_current"), "set": [], "edits": []}] + scenario.variants
	var plays := []
	for variant in variants:
		var used := version
		if not variant.edits.is_empty():
			var files: Dictionary = current.disk.duplicate()
			for edit in variant.edits:
				var text = edit.get("source")
				if text == null:
					if not files.has(edit.path): return {"problem": "%s does not exist" % edit.path}
					var present := "\n".join(_lines(files[edit.path]))
					if present.count(edit.search) != 1: return {"problem": "Variant \"%s\": the text to replace appears %d times in %s, not once" % [variant.name, present.count(edit.search), edit.path]}
					text = present.replace(edit.search, edit.replace)
				files[edit.path] = _text_entry(text)
			used = _version(current, files)
			if used.has("problem"): return {"problem": "Variant \"%s\": %s" % [variant.name, used.problem]}
		for number in scenario.seeds:
			var play := _play_of(scenario, used, number)
			play.set = scenario.set + variant.set
			plays.append(play)
	var results := await _games(current, plays)
	if current.status != "running": return {}
	if current.has("exhausted"): return {"problem": "Too many games: %d variants with %d seeds each. The limit is %d games." % [variants.size(), scenario.seeds.size(), MAX_GAMES]}
	var count: int = scenario.seeds.size()
	var ranking := []
	for index in variants.size():
		var mine := results.slice(index * count, (index + 1) * count)
		var summary := _summary(scenario, plays.slice(index * count, (index + 1) * count), mine)
		if summary.has("problem"): return {"problem": "Variant \"%s\": %s" % [variants[index].name, summary.problem]}
		var item := {"variant": variants[index].name, "passed": summary.passed, "of": count}
		if summary.has("measures"): item.measures = summary.measures
		if summary.has("failures"): item.failure = summary.failures[0].message
		if index == 0: item.current = true
		ranking.append(item)
	var goal: Dictionary = scenario.score
	var distance := func(item: Dictionary) -> float:
		var value = item.get("measures", {}).get(goal.measure) if not goal.is_empty() else 0.0
		if not (value is float or value is int): return INF
		return value if goal.get("goal", "min") == "min" else (-value if goal.goal == "max" else absf(value - goal.value))
	# Keep the order of the request between equals: sorting alone would not.
	var order := range(ranking.size())
	order.sort_custom(func(left, right):
		if ranking[left].passed != ranking[right].passed: return ranking[left].passed > ranking[right].passed
		var gap: float = distance.call(ranking[left]) - distance.call(ranking[right])
		return left < right if is_zero_approx(gap) or is_nan(gap) else gap < 0)
	return {"verdict": "ranked", "best": ranking[order[0]].variant, "ranking": order.map(func(index): return ranking[index]), "note": "Nothing was changed in the project."}


# --- guard ----------------------------------------------------------------------

func set_guard(enabled: bool) -> void:
	guard_enabled = enabled
	guard_switched.emit(enabled)
	if not enabled and is_busy() and job.kind == "guard": cancel()
	guard = {"status": ""}
	_guard_due_ms = 1 if enabled else 0
	changed.emit()


# The project has just changed. Wait for the end of the burst, then play.
func project_changed() -> void:
	if guard_enabled: _guard_due_ms = Time.get_ticks_msec() + GUARD_PAUSE_MS


func _guard(current: Dictionary) -> Dictionary:
	var value := await _play_scenario(current)
	if current.status != "running": return value
	if value.get("verdict") == "failed" and _checkpoints.points.size() > 1:
		_step(current, "find_cause")
		var cause := await _find_cause(current)
		if current.status != "running": return value
		if cause.get("verdict") in ["found", "always_failing", "unstable"]: value = cause
	if value.get("verdict") == "passed":
		_step(current, "project")
		var broken_lines: Dictionary = await Checkup.new(self).new_code_errors(current)
		if current.status != "running": return value
		if not broken_lines.is_empty(): value = broken_lines
	guard.status = "" if value.has("problem") else ("passed" if value.verdict == "passed" else "failed")
	guard.result = value
	return value
