@tool
extends RefCounted
# Shows the interfaces of the game on many screens, in hidden games
# (check_screen.gd), and puts the answers together.

const Scenario = preload("res://addons/dcc_mcp_godot/lab_scenario.gd")

const SCRIPT := "res://addons/dcc_mcp_godot/check_screen.gd"
const PLAY_S := 2.0
const MAX_SCENES := 12
const MAX_SIZES := 12
const LIMIT_MS := 60000
const DESKTOP := [["1920×1080", 1920, 1080], ["2560×1080", 2560, 1080], ["1280×800", 1280, 800], ["1024×768", 1024, 768]]
# With the number of pixels for one point of the size a finger sees.
const PHONES := [["phone 2400×1080", 2400, 1080, 2.6], ["tablet 2048×1536", 2048, 1536, 2.0]]


static func parse(params: Dictionary) -> Dictionary:
	var scenario := Scenario.parse({"seconds": params.get("seconds", PLAY_S), "games": 1, "arguments": params.get("arguments", []), "events": params.get("events", []), "set": params.get("set", [])}.merged({"scene": params.scene} if params.has("scene") else {}))
	if scenario.has("error"): return scenario
	var scenes = params.get("scenes", [])
	if not scenes is Array or not scenes.all(func(path): return path is String and path.begins_with("res://") and path.get_extension() in ["tscn", "scn"]): return {"error": "scenes must be a list of .tscn files of the project"}
	var sizes = params.get("sizes", [])
	if not sizes is Array or sizes.size() > MAX_SIZES or not sizes.all(func(size): return size is Array and size.size() == 2 and size[0] >= 100 and size[1] >= 100 and size[0] <= 8192 and size[1] <= 8192): return {"error": "sizes must be a list of at most %d [width, height]" % MAX_SIZES}
	var languages = params.get("languages", [])
	if not languages is Array: return {"error": "languages must be a list"}
	return {
		"scene": scenario.scene, "arguments": scenario.arguments, "scenes": scenes, "alone": params.has("scene") or not scenes.is_empty(), "frames": scenario.frames, "events": scenario.events, "set": scenario.set,
		"window": bool(params.get("window", false)), "sizes": sizes, "languages": languages, "long_texts": bool(params.get("long_texts", true)), "since": str(params.get("since", "")),
	}


static func run(checkup, current: Dictionary) -> Dictionary:
	var lab = checkup._lab
	var wanted: Dictionary = current.scenario
	var version: Dictionary = await lab._present(current)
	if version.has("problem"): return version
	var older: Dictionary = checkup._older_version(current, wanted.since)
	if older.has("problem"): return older
	var folder: String = lab._runner.new_folder()
	if folder.is_empty(): return {"problem": "The temporary folder cannot be written"}
	var scenes: Array = wanted.scenes.duplicate() if not wanted.scenes.is_empty() else [wanted.scene]
	var left_out := 0
	if not wanted.alone:
		for path in _menus(current.disk):
			if path in scenes: continue
			if scenes.size() < MAX_SCENES: scenes.append(path)
			else: left_out += 1
	var looks := _looks(wanted, current.disk)
	var jobs := []
	for index in scenes.size(): jobs.append(_job(wanted, version, scenes[index], looks, folder.path_join("screen-%d.png" % (index + 1))))
	var known := 0
	if not older.is_empty():
		for path in scenes:
			if older.files.has(path): jobs.append(_job(wanted, older, path, looks, ""))
	var results: Array = await lab._games(current, jobs)
	if current.status != "running": return {}
	var findings := []
	var before := {}
	var seen := {}
	var shown := []
	var problems := []
	var broken := []
	var skipped := []
	for index in results.size():
		var result: Dictionary = results[index]
		if result.status != "passed":
			if index < scenes.size(): problems.append("%s: %s" % [scenes[index], result.get("failure", {}).get("message", result.status)])
			continue
		for finding in result.findings:
			var key := [finding.id, finding.file, finding.node]
			if index >= scenes.size(): before[key] = true
			elif not seen.has(key):
				seen[key] = true
				findings.append(finding)
		if index >= scenes.size(): known += 1
		else:
			if not result.errors.is_empty(): broken.append("%s: %s" % [scenes[index], result.errors[0].message])
			skipped = result.facts.get("skipped", skipped)
			shown.append({"scene": scenes[index], "controls": result.facts.controls, "problems": result.findings.size()}.merged({"sketch": result.facts.map, "sketch_of": result.facts.map_look} if result.facts.has("map") else {}))
	if shown.is_empty(): return {"problem": "No interface could be shown: %s" % problems[0]}
	if known > 0:
		for finding in findings: finding.new = not before.has([finding.id, finding.file, finding.node])
	var value: Dictionary = checkup.describe(current, findings)
	value.scenes = shown
	value.screens = looks.map(func(look): return look.name)
	var worst: Dictionary = shown.reduce(func(best, item): return item if item.problems > best.problems else best)
	if worst.has("sketch"): value.map = worst.sketch
	if shown.any(func(item): return item.controls == 0):
		value.empty = true
		if findings.is_empty(): value.verdict = "nothing_shown"
		value.note = "No interface was on the screen after %.1f s. Give `events` to reach a menu, or `scenes`." % (wanted.frames / 60.0)
		if not wanted.window and _looks_for_a_screen(current.disk): value.note = "The game builds no interface when it runs without a screen. Ask again with `window`: a window opens out of sight, and takes the keyboard for a few seconds."
	if not broken.is_empty(): value.script_errors = broken
	if not skipped.is_empty(): value.skipped = "The system refused these sizes: %s" % ", ".join(skipped)
	if not problems.is_empty(): value.not_checked = problems
	if left_out > 0: value.left_out = "%d more scenes hold an interface: give them in `scenes`." % left_out
	if older.has("point") and known > 0: value.compared_with = lab._describe_point(older.point)
	return value


static func _job(wanted: Dictionary, version: Dictionary, scene: String, looks: Array, map: String) -> Dictionary:
	var main: bool = scene == wanted.scene
	return {
		"script": SCRIPT, "scene": scene, "seed": 1, "packs": version.packs, "settings": version.settings, "frames": wanted.frames,
		"arguments": wanted.arguments, "events": wanted.events if main else [], "set": wanted.set if main else [], "expect": [], "measure": {}, "allow_errors": true, "may_quit": false, "trace": "", "compare": false,
		"window": wanted.window, "looks": looks, "languages": wanted.languages, "long_texts": wanted.long_texts, "pad_level": "warning" if _plays_with_pad() else "info", "map": map,
		"limit_ms": LIMIT_MS + wanted.frames * 35,
	}


static func _looks(wanted: Dictionary, files: Dictionary) -> Array:
	var width := int(ProjectSettings.get_setting("display/window/size/viewport_width"))
	var height := int(ProjectSettings.get_setting("display/window/size/viewport_height"))
	var looks := [{"name": "%d×%d" % [width, height], "size": [width, height], "first": true}]
	if not wanted.sizes.is_empty():
		for size in wanted.sizes: looks.append({"name": "%d×%d" % size, "size": size})
		return looks
	var phones := _is_for_phones(files)
	if not phones or _has_preset(files, ["Windows", "Linux", "macOS", "Web"]):
		for look in DESKTOP:
			if look[0] != looks[0].name: looks.append({"name": look[0], "size": [look[1], look[2]]})
	if phones:
		# 1 and 3 are upright, 5 turns between them, 6 turns every way.
		var turned := int(ProjectSettings.get_setting("display/window/handheld/orientation", 0))
		for look in PHONES:
			if turned not in [1, 3, 5]: looks.append({"name": look[0], "size": [look[1], look[2]], "density": look[3]})
			if turned in [1, 3, 5, 6]: looks.append({"name": look[0] + " upright", "size": [look[2], look[1]], "density": look[3]})
	return looks


static func _is_for_phones(files: Dictionary) -> bool:
	return _has_preset(files, ["Android", "iOS"]) or int(ProjectSettings.get_setting("display/window/handheld/orientation", 0)) != 0


static func _has_preset(files: Dictionary, platforms: Array) -> bool:
	if not files.has("res://export_presets.cfg"): return false
	var text := FileAccess.get_file_as_string("res://export_presets.cfg")
	return platforms.any(func(platform): return "platform=\"%s" % platform in text)


static func _looks_for_a_screen(files: Dictionary) -> bool:
	return files.keys().any(func(path): return path.get_extension() == "gd" and not path.begins_with("res://addons/") and "\"headless\"" in FileAccess.get_file_as_string(path))


# Does the game listen to a gamepad, beyond what Godot does by itself?
static func _plays_with_pad() -> bool:
	for property in ProjectSettings.get_property_list():
		if not str(property.name).begins_with("input/") or str(property.name).begins_with("input/ui_"): continue
		var setting = ProjectSettings.get_setting(property.name)
		if setting is Dictionary and setting.get("events", []).any(func(event): return event is InputEventJoypadButton or event is InputEventJoypadMotion): return true
	return false


# Scenes that fill the screen with an interface.
static func _menus(files: Dictionary) -> Array:
	var root := RegEx.create_from_string("\\[node name=\"[^\"]*\" type=\"(\\w+)\"[^\\]\\n]*\\]([^\\[]*)")
	var found := []
	for path: String in files:
		if path.get_extension() != "tscn" or path.begins_with("res://addons/"): continue
		var first := root.search(FileAccess.get_file_as_string(path))
		if first == null or "parent=" in first.get_string().get_slice("]", 0): continue
		var type := first.get_string(1)
		if type == "CanvasLayer" or (ClassDB.is_parent_class(type, "Control") and "anchors_preset = 15" in first.get_string(2)): found.append(path)
	found.sort()
	return found
