@tool
extends RefCounted
# The checks: what is wrong in the project, in its worlds and on its screens.
#
#   project    code, 3D models, animations, and what a release needs
#   world      walks everywhere a player can go (check_world.gd)
#   interface  shows the menus on many screens (check_interface.gd)
#   repair     mends a 3D model with a hidden Blender (check_repair.gd)
#   tune       looks for the settings that reach a goal (lab_tune.gd)
#
# They run as experiments of the Labo: same hidden processes, same answers. The
# older version is checked too, so that new problems stand out from old ones.

const Scenario = preload("res://addons/dcc_mcp_godot/lab_scenario.gd")
const Texts = preload("res://addons/dcc_mcp_godot/check_text.gd")
const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const Repair = preload("res://addons/dcc_mcp_godot/check_repair.gd")
const Worlds = preload("res://addons/dcc_mcp_godot/check_worlds.gd")
const Screens = preload("res://addons/dcc_mcp_godot/check_screens.gd")
const Tune = preload("res://addons/dcc_mcp_godot/lab_tune.gd")

const KINDS := ["project", "world", "interface", "repair", "tune"]
const WORKER := "res://addons/dcc_mcp_godot/check_worker.gd"
const AREAS := ["code", "models", "animations", "release"]
# Areas read from text alone. The others use the imported files of today.
const VERSIONED := ["code", "release"]
const WORK_MS := 60000
const MAX_SHOWN := 60
const MAX_SHOWN_EACH := 10
const MAX_MODELS_SHOWN := 40
const RELEASE_SECONDS := 10
const RELEASE_GAMES := 2
# Said with every good result. An AI that loads the tools without reading their guide
# would call a black screen finished: here it cannot miss it.
const LOOK := "Nothing was drawn, so this does not say how the game looks. Before you say that a visible change works: play_scene, get_game_screenshot, then open the picture. Ask for work_receipt before you call the work done."

var _lab


func _init(lab) -> void:
	_lab = lab


static func parse(kind: String, params: Dictionary) -> Dictionary:
	match kind:
		"project": return _parse_project(params)
		"repair": return Repair.parse(params)
		"world": return Worlds.parse(params)
		"interface": return Screens.parse(params)
		"tune": return Tune.parse(params)
	return {"error": "This check does not exist"}


func run(current: Dictionary) -> Dictionary:
	match current.kind:
		"project": return await _check_project(current)
		"repair": return await Repair.run(_lab, current)
		"world": return await Worlds.run(self, current)
		"interface": return await Screens.run(self, current)
		"tune": return await Tune.run(_lab, current)
	return {"problem": "This check does not exist"}


# --- project --------------------------------------------------------------------

static func _parse_project(params: Dictionary) -> Dictionary:
	var areas = params.get("areas", ["code", "models", "animations"])
	if not areas is Array or areas.is_empty(): return {"error": "areas must be a list of %s" % ", ".join(AREAS)}
	for area in areas:
		if area not in AREAS: return {"error": "areas must be a list of %s" % ", ".join(AREAS)}
	# A release is only ready when everything else is.
	if "release" in areas: areas = AREAS
	var paths = params.get("paths", [])
	if not paths is Array or not paths.all(func(path): return path is String and path.begins_with("res://")): return {"error": "paths must be a list of res:// files or folders"}
	var budget = params.get("budget", {})
	if not budget is Dictionary: return {"error": "budget must be an object"}
	for name in budget:
		if name not in ["triangles", "texture", "materials"] or not (budget[name] is float or budget[name] is int): return {"error": "budget takes numbers for triangles, texture and materials"}
	return {"areas": areas, "paths": paths, "budget": budget, "addons": bool(params.get("addons", false)), "since": str(params.get("since", ""))}


func _check_project(current: Dictionary) -> Dictionary:
	var wanted: Dictionary = current.scenario
	var version: Dictionary = await _lab._present(current)
	if version.has("problem"): return version
	var older := _older_version(current, wanted.since)
	if older.has("problem"): return older
	var jobs := []
	for area in wanted.areas: jobs.append(_job(current, area, version, current.disk))
	if not older.is_empty():
		for area in wanted.areas:
			if area in VERSIONED: jobs.append(_job(current, area, older, older.files))
	var plays := []
	if "release" in wanted.areas and not str(ProjectSettings.get_setting("application/run/main_scene", "")).is_empty():
		var scenario := Scenario.parse({"seconds": RELEASE_SECONDS, "games": RELEASE_GAMES})
		if not scenario.has("error"): plays = _lab._plays(scenario, version)
	var results: Array = await _lab._games(current, jobs + plays)
	if current.status != "running": return {}
	var findings := []
	var before := {}
	var facts := {}
	var problems := []
	for index in jobs.size():
		var result: Dictionary = results[index]
		if result.status != "passed":
			problems.append("%s: %s" % [jobs[index].area, result.get("failure", {}).get("message", result.status)])
			continue
		if index < wanted.areas.size():
			findings.append_array(result.findings)
			facts.merge(result.facts)
		else:
			for finding in result.findings: before[_key(finding)] = before.get(_key(finding), 0) + 1
	for index in range(jobs.size(), results.size()):
		if results[index].status == "failed": findings.append(_broken_game(results[index].failure))
	if "release" in wanted.areas: findings.append_array(_check_export(current, facts))
	findings = _without_repeats(findings)
	if not older.is_empty(): _mark_new(findings, before, current.disk, older)
	var value := describe(current, findings)
	if "release" in wanted.areas: value.verdict = "no_go" if value.errors > 0 else ("go_with_reserves" if value.warnings > 0 else "go")
	if older.has("point"): value.compared_with = _lab._describe_point(older.point)
	if facts.has("models"): value.merge(_models(facts))
	if not facts.get("walk_speeds", []).is_empty(): value.walk_speeds = facts.walk_speeds.slice(0, MAX_MODELS_SHOWN)
	if not facts.get("unused", []).is_empty() and "release" in wanted.areas: value.unused = facts.unused
	if facts.has("unfinished"): problems.append("The project is large: some files were not read. Give `paths` to check a part of it.")
	if not problems.is_empty(): value.not_checked = problems
	return value


# For the guard: a game that runs may still hold a line that will break later.
# Only what is wrong since the assistant started, or nothing.
func new_code_errors(current: Dictionary) -> Dictionary:
	if _older_version(current, "").is_empty(): return {}
	var scenario: Dictionary = current.scenario
	current.scenario = _parse_project({"areas": ["code"]})
	var value := await _check_project(current)
	current.scenario = scenario
	if not value.has("findings"): return {}
	var fresh: Array = current.findings.filter(func(finding): return finding.new and finding.level == "error")
	current.findings = []
	return {} if fresh.is_empty() else describe(current, fresh)


func _job(current: Dictionary, area: String, version: Dictionary, files: Dictionary) -> Dictionary:
	var wanted: Dictionary = current.scenario
	return {
		"script": WORKER, "area": area, "files": PackedStringArray(files.keys()), "paths": wanted.paths, "budget": wanted.budget, "addons": wanted.addons,
		"packs": version.packs, "settings": version.settings, "work_ms": WORK_MS, "limit_ms": WORK_MS + 30000,
		"seed": 1, "frames": 0, "compare": false, "may_quit": false,
	}


# The version the assistant started from, unless another one is asked for.
func _older_version(current: Dictionary, since: String) -> Dictionary:
	if since == "none": return {}
	var points: Array = _lab._checkpoints.points
	var id: String = _lab.session_point if since.is_empty() else since
	var index := points.find_custom(func(point): return point.id == id)
	if index < 0: return {} if since.is_empty() else {"problem": "No checkpoint has this id. list_checkpoints gives them."}
	if index == points.size() - 1: return {}
	var files: Dictionary = _lab._checkpoints.files_of(points[index])
	var version: Dictionary = _lab._version(current, files)
	if version.has("problem"): return {} if since.is_empty() else version
	return version.merged({"files": files, "point": points[index]})


# Lines move: a finding is recognised without its line.
static func _key(finding: Dictionary) -> Array:
	return [finding.id, finding.file, finding.node, finding.values.slice(0, 1)]


func _mark_new(findings: Array, before: Dictionary, now: Dictionary, older: Dictionary) -> void:
	for finding in findings:
		var area_is_text: bool = finding.id in ["does_not_run", "no_template"] or not finding.id in MODEL_CHECKS
		if area_is_text:
			var key := _key(finding)
			finding.new = before.get(key, 0) <= 0
			before[key] = before.get(key, 0) - 1
		else: finding.new = not older.files.has(finding.file) or not _lab.Checkpoints.same_content(older.files[finding.file], now.get(finding.file, {}))


const MODEL_CHECKS := ["import_pending", "not_imported", "many_triangles", "big_texture", "many_materials", "holes", "inside_out", "crumbs", "no_uv", "no_normals", "fake_alpha", "far_pivot", "odd_size", "uneven_scale", "no_lod", "odd_detail", "odd_texture", "broken_track", "empty_animation", "loop_jump", "no_loop", "sliding_feet", "walk_speed", "tree_animation"]


static func _broken_game(failure: Dictionary) -> Dictionary:
	return {"id": "does_not_run", "file": failure.get("file", ""), "line": failure.get("line", 0), "node": "", "values": [failure.message]}


static func _without_repeats(findings: Array) -> Array:
	var seen := {}
	return findings.filter(func(finding):
		var key := [finding.id, finding.file, finding.line, finding.node, finding.values]
		if seen.has(key): return false
		seen[key] = true
		return true)


# What only the editor knows: its templates and the kinds of files it exports.
func _check_export(current: Dictionary, facts: Dictionary) -> Array:
	var found := []
	var add := func(id: String, file: String, values := [], extra := {}) -> void: found.append({"id": id, "file": file, "line": 0, "node": "", "values": values}.merged(extra))
	var version := Engine.get_version_info()
	var number := "%d.%d%s" % [version.major, version.minor, ".%d" % version.patch if version.patch > 0 else ""]
	var folder := EditorInterface.get_editor_paths().get_data_dir().path_join("export_templates/%s.%s" % [number, version.status])
	if not DirAccess.dir_exists_absolute(folder) and not DirAccess.dir_exists_absolute(folder + ".mono"): add.call("no_template", "")
	var files := EditorInterface.get_resource_filesystem()
	var literal := RegEx.create_from_string("open\\(\\s*\"(res://[^\"%{}]+)\"\\s*,\\s*FileAccess\\.READ\\b|get_file_as_(?:string|bytes)\\(\\s*\"(res://[^\"%{}]+)\"")
	for path: String in current.disk:
		if path.get_extension() != "gd" or path.begins_with("res://addons/"): continue
		for item in literal.search_all(FileAccess.get_file_as_string(path)):
			var used := item.get_string(1) + item.get_string(2)
			# The editor exports the files it knows as resources, and only those.
			if not current.disk.has(used) or files.get_file_type(used) not in ["", "TextFile"]: continue
			for preset in facts.get("presets", []):
				if not _matches(used, preset.include): add.call("not_exported", used, [preset.name], {"advice": used.get_extension()})
	return found


static func _matches(path: String, filters: String) -> bool:
	for filter in filters.split(",", false):
		var pattern := filter.strip_edges()
		if path.matchn(pattern) or path.trim_prefix("res://").matchn(pattern): return true
	return false


static func _models(facts: Dictionary) -> Dictionary:
	var models: Array = facts.models
	models.sort_custom(func(left, right): return left.triangles > right.triangles)
	return {
		"budget": facts.budget,
		"models_ready": models.filter(func(item): return item.ready).size(),
		"models_checked": models.size(),
		"models": models.slice(0, MAX_MODELS_SHOWN).map(describe_model),
	}


static func describe_model(value: Dictionary) -> Dictionary:
	var size: Vector3 = value.size
	return {"file": value.get("file", ""), "ready": value.get("ready", false), "triangles": value.triangles, "surfaces": value.surfaces, "texture": value.texture_side, "bones": value.bones, "size_m": [snappedf(size.x, 0.001), snappedf(size.y, 0.001), snappedf(size.z, 0.001)], "holes": value.holes, "pieces": value.pieces}


# --- Findings -------------------------------------------------------------------

# Sort the findings, keep them for the panel, and write them for the AI.
func describe(current: Dictionary, findings: Array) -> Dictionary:
	var counts := {"error": 0, "warning": 0, "info": 0}
	var fresh := 0
	for finding in findings:
		finding.level = Texts.level_of(finding)
		counts[finding.level] += 1
		if finding.get("new", false): fresh += 1
	var order := range(findings.size())
	# What has just been broken comes first.
	var rank := func(finding: Dictionary) -> int: return Texts.LEVELS.find(finding.level) + (0 if finding.get("new", false) and finding.level != "info" else 10)
	order.sort_custom(func(left, right):
		var gap: int = rank.call(findings[left]) - rank.call(findings[right])
		return left < right if gap == 0 else gap < 0)
	var sorted := order.map(func(index): return findings[index])
	current.findings = sorted
	var shown := []
	var each := {}
	for finding in sorted:
		each[finding.id] = each.get(finding.id, 0) + 1
		if each[finding.id] <= MAX_SHOWN_EACH and shown.size() < MAX_SHOWN: shown.append(_write(finding))
	var value := {"verdict": "clean" if findings.is_empty() else "findings", "errors": counts.error, "warnings": counts.warning, "notes": counts.info, "findings": shown}
	if findings.any(func(finding): return finding.has("new")): value.new = fresh
	if findings.is_empty(): value.look = LOOK
	var hidden := {}
	for id in each:
		var visible := shown.filter(func(item): return item.check == id).size()
		if each[id] > visible: hidden[id] = each[id] - visible
	if not hidden.is_empty(): value.more = hidden
	return value


static func _write(finding: Dictionary) -> Dictionary:
	var value := {"check": finding.id, "severity": finding.level, "problem": Texts.problem(finding), "fix": Texts.advice(finding)}
	if not str(finding.file).is_empty(): value.file = finding.file
	if finding.line > 0: value.line = finding.line
	if not str(finding.node).is_empty(): value.node = finding.node
	if finding.has("new"): value.new = finding.new
	for key in ["on", "screens", "worlds", "place", "examples"]:
		if finding.has(key): value[key] = finding[key]
	return value
