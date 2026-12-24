@tool
extends RefCounted
# Explores a level in hidden games (check_world.gd) and puts the answers
# together: one world when the level never changes, many when it is generated.

const Scenario = preload("res://addons/dcc_mcp_godot/lab_scenario.gd")

const SCRIPT := "res://addons/dcc_mcp_godot/check_world.gd"
const WARM_UP_S := 1.5
const MAX_WORLDS := 100
# Worlds explored when the level turns out to be generated.
const USUAL_WORLDS := 8
const WORK_MS := 25000
const MAX_EXAMPLES := 5
# Two versions of the same problem may be this many steps apart.
const SAME_PLACE := 4.0
const FALLS := "position\\.y\\s*[<>]"


static func parse(params: Dictionary) -> Dictionary:
	var scenario := Scenario.parse({"seconds": params.get("seconds", WARM_UP_S), "games": 1, "arguments": params.get("arguments", []), "events": params.get("events", []), "set": params.get("set", [])}.merged({"scene": params.scene} if params.has("scene") else {}))
	if scenario.has("error"): return scenario
	var worlds := int(params.get("worlds", 0))
	if worlds < 0 or worlds > MAX_WORLDS: return {"error": "worlds must be between 1 and %d" % MAX_WORLDS}
	var value := {
		"scene": scenario.scene, "arguments": scenario.arguments, "frames": scenario.frames, "events": scenario.events, "set": scenario.set, "worlds": worlds, "player": str(params.get("player", "")),
		"speed": float(params.get("speed", 0)), "jump_height": float(params.get("jump_height", -1)), "step": float(params.get("step", 0)), "since": str(params.get("since", "")), "seed_into": {},
	}
	for name in ["targets", "starts", "ignore"]:
		value[name] = params.get(name, [])
		if not value[name] is Array or not value[name].all(func(item): return item is String): return {"error": "%s must be a list of node paths or groups" % name}
	if params.has("seed_into"):
		if not params.seed_into is Dictionary or not params.seed_into.has_all(["node", "property"]): return {"error": "seed_into needs node and property"}
		value.seed_into = params.seed_into
	return value


static func run(checkup, current: Dictionary) -> Dictionary:
	var lab = checkup._lab
	var wanted: Dictionary = current.scenario
	var version: Dictionary = await lab._present(current)
	if version.has("problem"): return version
	var older: Dictionary = checkup._older_version(current, wanted.since)
	if older.has("problem"): return older
	var folder: String = lab._runner.new_folder()
	if folder.is_empty(): return {"problem": "The temporary folder cannot be written"}
	var falls := _handles_falls(current.disk)
	var job_of := func(number: int, files: Dictionary, map: bool) -> Dictionary: return _job(wanted, files, number, falls, folder.path_join("world-%d.png" % number) if map else "")
	var seeds: Array = [1] if wanted.worlds == 1 else [1, 2]
	var results: Array = await lab._games(current, seeds.map(func(number): return job_of.call(number, version, true)))
	var broken := results.filter(func(result): return result.status != "passed")
	if current.status != "running": return {}
	if broken.size() == results.size(): return {"problem": "The level could not be explored: %s" % broken[0].get("failure", {}).get("message", broken[0].status)}
	results = results.filter(func(result): return result.status == "passed")
	var changes: bool = results.size() > 1 and results[0].facts.print != results[1].facts.print
	if not changes: results = results.slice(0, 1)
	var count: int = 1 if not changes else (wanted.worlds if wanted.worlds > 0 else USUAL_WORLDS)
	if count > 2:
		lab._step(current, "worlds")
		seeds = range(1, count + 1)
		var more: Array = await lab._games(current, range(3, count + 1).map(func(number): return job_of.call(number, version, true)))
		broken.append_array(more.filter(func(result): return result.status != "passed"))
		results.append_array(more.filter(func(result): return result.status == "passed"))
	if current.status != "running": return {}
	var findings: Array = _together(results) if changes else results[0].findings
	if not older.is_empty():
		var before: Array = await lab._games(current, seeds.slice(0, mini(count, 4)).map(func(number): return job_of.call(number, older, false)))
		if current.status != "running": return {}
		if before.all(func(result): return result.status == "passed"): _mark_new(findings, before, results[0].facts.get("step", 1.0))
	var facts: Dictionary = results[0].facts
	var value: Dictionary = checkup.describe(current, findings)
	value.merge({"scene": wanted.scene, "worlds": results.size(), "changes_each_time": changes})
	for name in ["player", "reached_m2", "reached", "targets_reached", "targets", "targets_missing", "player_problem"]:
		if facts.has(name): value[name] = facts[name]
	if facts.get("no_player", false) and findings.is_empty(): value.verdict = "not_explored"
	if facts.get("no_player", false): value.note = "No player was found, so nothing was explored: only the objects were checked. Give `player`, the path of a CharacterBody3D or CharacterBody2D."
	elif not facts.player.guessed.is_empty(): value.note = "Not found in the script of the player, and guessed: %s. Give the real values to be sure." % ", ".join(facts.player.guessed)
	if results.any(func(result): return result.facts.has("unfinished")): value.unfinished = "The level is large: a part of it was not explored. Give a larger `step`, or `starts` in other places."
	if wanted.worlds > 1 and not changes: value.same_world = "Every seed gives the same level. If it is generated, give `seed_into`."
	if not broken.is_empty(): value.not_checked = "%d worlds could not be explored: %s" % [broken.size(), broken[0].get("failure", {}).get("message", broken[0].status)]
	if older.has("point"): value.compared_with = lab._describe_point(older.point)
	# Show the world with the most problems.
	var worst: Dictionary = results.reduce(func(best, result): return result if result.findings.size() > best.findings.size() else best)
	if worst.facts.has("map"): value.map = worst.facts.map
	return value


static func _job(wanted: Dictionary, version: Dictionary, number: int, falls: bool, map: String) -> Dictionary:
	var early := []
	if not wanted.seed_into.is_empty(): early.append({"node": str(wanted.seed_into.node), "property": str(wanted.seed_into.property), "value": number})
	return {
		"script": SCRIPT, "scene": wanted.scene, "seed": number, "packs": version.packs, "settings": version.settings, "frames": wanted.frames,
		"arguments": wanted.arguments, "events": wanted.events, "early": early, "set": wanted.set, "expect": [], "measure": {}, "allow_errors": true, "may_quit": false, "trace": "", "compare": false,
		"player": wanted.player, "speed": wanted.speed, "jump_height": wanted.jump_height, "step": wanted.step, "targets": wanted.targets, "starts": wanted.starts, "ignore": wanted.ignore,
		"falls_handled": falls, "map": map, "work_ms": WORK_MS, "limit_ms": WORK_MS + 30000 + wanted.frames * 35,
	}


# Does any script watch how low something is?
static func _handles_falls(files: Dictionary) -> bool:
	var pattern := RegEx.create_from_string(FALLS)
	for path: String in files:
		if path.get_extension() == "gd" and not path.begins_with("res://addons/") and pattern.search(FileAccess.get_file_as_string(path)) != null: return true
	return false


# Names and places differ from one generated world to the next: count each kind.
static func _together(results: Array) -> Array:
	var kinds := {}
	for index in results.size():
		for finding in results[index].findings:
			if not kinds.has(finding.id): kinds[finding.id] = finding.merged({"count": {}, "examples": []})
			var kind: Dictionary = kinds[finding.id]
			kind.count[index] = true
			if kind.examples.size() < MAX_EXAMPLES: kind.examples.append({"seed": index + 1, "node": finding.node, "place": finding.get("place")})
	for id in kinds:
		kinds[id].worlds = "%d/%d" % [kinds[id].count.size(), results.size()]
		kinds[id].erase("count")
	return kinds.values()


static func _mark_new(findings: Array, before: Array, step: float) -> void:
	var known := []
	for result in before: known.append_array(result.findings)
	for finding in findings:
		finding.new = not known.any(func(other):
			if other.id != finding.id or other.node != finding.node: return false
			if finding.has("worlds") or not finding.node.is_empty() or not finding.has("place"): return true
			var gap := 0.0
			for axis in finding.place.size(): gap = maxf(gap, absf(finding.place[axis] - other.place[axis]))
			return gap < step * SAME_PLACE)
