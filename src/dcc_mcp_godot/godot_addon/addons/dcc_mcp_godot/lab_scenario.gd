@tool
extends RefCounted
# Checks what the caller asks the Labo to play, and invents inputs when none are
# given. The same seed always gives the same inputs.

const Recorder = preload("res://addons/dcc_mcp_godot/input_recorder.gd")

const FPS := 60
const MAX_SECONDS := 120.0
const DEFAULT_SECONDS := 20.0
const MAX_SEEDS := 16
const DEFAULT_SEEDS := 4
const MAX_EVENTS := 1000
const MAX_RULES := 20
const MAX_ARGUMENTS := 20
const MAX_ARGUMENT_LENGTH := 200
const OPERATORS := ["==", "!=", ">", ">=", "<", "<=", "exists", "missing"]
const MOMENTS := ["always", "once", "end"]
const EVENT_TYPES := ["key", "mouse_click", "mouse_move", "action"]
const OWN_FOLDER := "res://addons/dcc_mcp_godot/"


static func parse(params: Dictionary) -> Dictionary:
	var scene := str(params.get("scene", ProjectSettings.get_setting("application/run/main_scene", "")))
	if scene.begins_with("uid://"): scene = ResourceUID.get_id_path(ResourceUID.text_to_id(scene)) if ResourceUID.has_id(ResourceUID.text_to_id(scene)) else ""
	if scene.is_empty(): return _error("The project has no main scene: give `scene`")
	if not scene.begins_with("res://") or scene.get_extension() not in ["tscn", "scn"]: return _error("scene must be a .tscn or .scn file of the project")
	var seconds := float(params.get("seconds", DEFAULT_SECONDS))
	if seconds <= 0 or seconds > MAX_SECONDS: return _error("seconds must be between 0 and %d" % MAX_SECONDS)
	var seeds := []
	if params.has("seeds"):
		if not params.seeds is Array or params.seeds.is_empty(): return _error("seeds must be a list of numbers")
		for number in params.seeds: seeds.append(int(number))
	else: seeds = range(1, int(params.get("games", DEFAULT_SEEDS)) + 1)
	if seeds.is_empty() or seeds.size() > MAX_SEEDS: return _error("Between 1 and %d games can be played" % MAX_SEEDS)
	var value := {
		"scene": scene, "frames": ceili(seconds * FPS), "seeds": seeds,
		"allow_errors": bool(params.get("allow_errors", false)), "may_quit": bool(params.get("may_quit", false)),
		"shrink": bool(params.get("shrink", true)), "score": {},
	}
	for step in [_parse_arguments(params), _parse_events(params), _parse_bot(params), _parse_changes(params.get("set", []), "set"), _parse_rules(params), _parse_measures(params)]:
		if step.has("error"): return step
		value.merge(step)
	return value


# What the game reads with OS.get_cmdline_user_args(), such as a way to skip its menus.
static func _parse_arguments(params: Dictionary) -> Dictionary:
	var given = params.get("arguments", [])
	if not given is Array or given.size() > MAX_ARGUMENTS: return _error("arguments must be a list of at most %d texts" % MAX_ARGUMENTS)
	for item in given:
		if not item is String or item.is_empty() or item.length() > MAX_ARGUMENT_LENGTH: return _error("arguments must be texts of 1 to %d characters" % MAX_ARGUMENT_LENGTH)
		if item.begins_with("--dcc-lab"): return _error("--dcc-lab is reserved for the Labo")
	return {"arguments": given.duplicate()}


static func _error(text: String) -> Dictionary:
	return {"error": text}


static func _subject(item, label: String) -> Dictionary:
	if not item is Dictionary: return _error("%s must be an object" % label)
	if item.has("group"): return {"group": str(item.group)}
	if not item.has("node"): return _error("%s needs a node path (\".\" is the root of the scene, /root/Name an autoload) or a group" % label)
	var subject := {"node": str(item.node)}
	if not str(item.get("property", "")).is_empty(): subject.property = str(item.property)
	return subject


static func _parse_rules(params: Dictionary) -> Dictionary:
	var rules := []
	var given = params.get("expect", [])
	if not given is Array or given.size() > MAX_RULES: return _error("expect must be a list of at most %d rules" % MAX_RULES)
	for index in given.size():
		var label := "expect[%d]" % index
		var rule := _subject(given[index], label)
		if rule.has("error"): return rule
		var item: Dictionary = given[index]
		rule.op = str(item.get("op", "==" if item.has("value") else "exists"))
		rule.when = str(item.get("when", "always"))
		if rule.op not in OPERATORS: return _error("%s: op must be one of %s" % [label, ", ".join(OPERATORS)])
		if rule.when not in MOMENTS: return _error("%s: when must be one of %s" % [label, ", ".join(MOMENTS)])
		if rule.op not in ["exists", "missing"] and not item.has("value"): return _error("%s needs a value" % label)
		if rule.op not in ["exists", "missing"] and rule.has("node") and not rule.has("property"): return _error("%s needs a property" % label)
		rule.value = item.get("value")
		rule.after = roundi(float(item.get("after", 0)) * FPS)
		var subject: String = "count(%s)" % rule.group if rule.has("group") else rule.node + ("." + rule.property if rule.has("property") else "")
		rule.text = "%s %s%s (%s)" % [subject, rule.op, "" if rule.value == null else " " + str(rule.value), rule.when]
		rules.append(rule)
	return {"expect": rules}


static func _parse_measures(params: Dictionary) -> Dictionary:
	var measures := {}
	var given = params.get("measure", {})
	if not given is Dictionary or given.size() > MAX_RULES: return _error("measure must be an object of at most %d entries" % MAX_RULES)
	for name in given:
		var rule := _subject(given[name], "measure.%s" % name)
		if rule.has("error"): return rule
		if rule.has("node") and not rule.has("property"): return _error("measure.%s needs a property" % name)
		rule.how = str(given[name].get("how", "last"))
		if rule.how not in ["last", "max", "min", "mean", "first"]: return _error("measure.%s: how must be last, first, max, min or mean" % name)
		measures[str(name)] = rule
	return {"measure": measures}


static func _parse_changes(given, label: String) -> Dictionary:
	if not given is Array or given.size() > MAX_RULES: return _error("%s must be a list of at most %d changes" % [label, MAX_RULES])
	var changes := []
	for item in given:
		if not item is Dictionary or not item.has_all(["node", "property", "value"]): return _error("Each change of %s needs node, property and value" % label)
		changes.append({"node": str(item.node), "property": str(item.property), "value": item.value})
	return {"set": changes}


static func parse_variants(params: Dictionary, limit: int) -> Dictionary:
	var given = params.get("variants", [])
	if not given is Array or given.is_empty() or given.size() > limit: return _error("variants must be a list of 1 to %d variants" % limit)
	var variants := []
	for index in given.size():
		var item = given[index]
		if not item is Dictionary: return _error("variants[%d] must be an object" % index)
		var changes := _parse_changes(item.get("set", []), "variants[%d].set" % index)
		if changes.has("error"): return changes
		var edits = item.get("edits", [])
		if not edits is Array or (edits.is_empty() and changes.set.is_empty()): return _error("variants[%d] needs `set` or `edits`" % index)
		for edit in edits:
			if not edit is Dictionary or not (edit.has("source") or edit.has_all(["search", "replace"])): return _error("Each edit needs path, and either source or search and replace")
			var path := str(edit.get("path", ""))
			if not path.begins_with("res://") or path != path.simplify_path() or path.begins_with(OWN_FOLDER): return _error("%s cannot be edited in a variant" % path)
		variants.append({"name": str(item.get("name", "variant %d" % (index + 1))), "set": changes.set, "edits": edits})
	var score := {}
	if params.has("score"):
		if not params.score is Dictionary or not params.get("measure", {}).has(params.score.get("measure")): return _error("score.measure must be the name of one of the measures")
		score = {"measure": params.score.measure, "goal": str(params.score.get("goal", "near" if params.score.has("value") else "max"))}
		if score.goal not in ["max", "min", "near"]: return _error("score.goal must be max, min or near")
		if score.goal == "near":
			if not (params.score.get("value") is float or params.score.get("value") is int): return _error("score.goal near needs a number in score.value")
			score.value = params.score.value
	return {"variants": variants, "score": score}


# --- Inputs ---------------------------------------------------------------------

static func _parse_events(params: Dictionary) -> Dictionary:
	if not params.has("events"): return {"events": null}
	if not params.events is Array or params.events.size() > MAX_EVENTS: return _error("events must be a list of at most %d inputs" % MAX_EVENTS)
	var events := []
	var frame := 1
	for index in params.events.size():
		var item = params.events[index]
		var type := str(item.get("type", "action")) if item is Dictionary else ""
		if type not in EVENT_TYPES: return _error("events[%d]: type must be one of %s" % [index, ", ".join(EVENT_TYPES)])
		if item.has("frame"): frame = int(item.frame)
		elif item.has("time"): frame = roundi(float(item.time) * FPS)
		else: frame += maxi(2, int(item.get("delay_frames", 0)) + ceili(float(item.get("delay_ms", 0)) * FPS / 1000.0))
		var values: Dictionary = item.get("params", item).duplicate()
		for key in ["type", "frame", "time", "delay_ms", "delay_frames"]: values.erase(key)
		events.append({"type": type, "params": values, "frame": frame, "order": index})
	_sort(events)
	return {"events": events}


static func _parse_bot(params: Dictionary) -> Dictionary:
	var bot = params.get("bot", {})
	if not bot is Dictionary: return _error("bot must be an object")
	var inputs := []
	var known := _project_actions()
	var names = bot.get("actions", known.keys())
	if not names is Array: return _error("bot.actions must be a list of action names")
	for name in names:
		if known.has(name): inputs.append(known[name])
		elif InputMap.has_action(name): inputs.append({"type": "action", "params": {"action": str(name)}})
		else: return _error("The project has no input action named %s" % name)
	if inputs.is_empty():
		for key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SPACE, KEY_ENTER]: inputs.append({"type": "key", "params": {"keycode": key, "physical_keycode": key}})
	if bool(bot.get("mouse", known.is_empty())): inputs.append({"type": "mouse_click", "params": {"button": MOUSE_BUTTON_LEFT}})
	return {"bot": inputs}


# One real input per action of the project, as a player would send it.
static func _project_actions() -> Dictionary:
	var actions := {}
	for property in ProjectSettings.get_property_list():
		var name := str(property.name)
		if not name.begins_with("input/") or name.begins_with("input/ui_") or name.begins_with("input/spatial_editor"): continue
		var action := name.trim_prefix("input/")
		var input := {"type": "action", "params": {"action": action}}
		var setting = ProjectSettings.get_setting(name)
		for event in setting.get("events", []) if setting is Dictionary else []:
			if event is InputEventKey:
				var key := Recorder.describe(event)
				# Games that read keys directly look at the first one only.
				if key.params.keycode == 0: key.params.keycode = key.params.physical_keycode
				input = key
				break
			if event is InputEventMouseButton:
				input = {"type": "mouse_click", "params": {"button": event.button_index}}
				break
		actions[action] = input
	return actions


static func events_for(scenario: Dictionary, number: int) -> Array:
	if scenario.events != null: return scenario.events
	var random := RandomNumberGenerator.new()
	random.seed = number
	var width := float(ProjectSettings.get_setting("display/window/size/viewport_width"))
	var height := float(ProjectSettings.get_setting("display/window/size/viewport_height"))
	var events := []
	var free_at := {}
	var frame := 10
	while frame < scenario.frames and events.size() < MAX_EVENTS:
		var index := random.randi_range(0, scenario.bot.size() - 1)
		var held := random.randi_range(2, 45)
		var place := [roundf(random.randf() * width), roundf(random.randf() * height)]
		var aim := random.randf()
		if frame > int(free_at.get(index, 0)):
			free_at[index] = frame + held
			for pressed in [true, false]:
				var input: Dictionary = scenario.bot[index].duplicate(true)
				input.params.pressed = pressed
				if input.type == "mouse_click": input.params.position = place
				# Half of the clicks look for a button, which only the game can place.
				if input.type == "mouse_click" and aim < 0.5: input.aim = aim * 2.0
				input.frame = frame if pressed else frame + held
				input.order = events.size()
				events.append(input)
		frame += random.randi_range(3, 30)
	_sort(events)
	return events


static func _sort(events: Array) -> void:
	events.sort_custom(func(left, right): return left.order < right.order if left.frame == right.frame else left.frame < right.frame)


# Group each press with its release: removing one without the other would leave
# a key held for the rest of the game.
static func pairs(events: Array) -> Array:
	var units := []
	var open := {}
	for event in events:
		var params: Dictionary = event.params
		var id := "%s:%s:%s:%s" % [event.type, params.get("keycode", params.get("physical_keycode", "")), params.get("button", ""), params.get("action", "")]
		if event.type == "mouse_move": units.append([event])
		elif bool(params.get("pressed", true)):
			open[id] = units.size()
			units.append([event])
		elif open.has(id):
			units[open[id]].append(event)
			open.erase(id)
		else: units.append([event])
	return units


static func join(units: Array, kept: Array) -> Array:
	var events := []
	for index in kept: events.append_array(units[index])
	_sort(events)
	return events
