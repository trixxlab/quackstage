extends "res://addons/dcc_mcp_godot/check_base.gd"
# Finds what is written in the project but cannot work: files, nodes, methods,
# input actions, groups and animations that do not exist. An assistant that
# writes from memory makes exactly these mistakes, and Godot only reports most
# of them once the game reaches the line.

const TEXT_RESOURCES := ["tscn", "tres"]
const MIN_COPIED_LINES := 10
const ACTIONS := "(?:is_action_pressed|is_action_just_pressed|is_action_just_released|is_action_released|get_action_strength|get_action_raw_strength|is_action|action_press|action_release|get_axis|get_vector)"

var _known := {}
var _lower := {}
var _folders := {}
# path -> {"text", "starts"}
var _sources := {}
var _literal := RegEx.create_from_string("\"((?:res|uid)://[^\"\\n]+)\"")
var _made_names := {}
var _animations := {}
var _groups := {}
var _reported := {}


func run() -> void:
	for path: String in job.files:
		_known[path] = true
		_lower[path.to_lower()] = path
		var folder := path.get_base_dir()
		while folder.length() > 6 and not _folders.has(folder):
			_folders[folder] = true
			folder = folder.get_base_dir()
	for path in files_of(["gd"]):
		var source := text_of(path)
		var code := without_comments(source)
		_sources[path] = {"text": code, "starts": line_starts(source), "texts": texts_in(code)}
	_check_scripts()
	for path in _sources: _check_references(path, _sources[path].text, _sources[path].starts)
	for path in files_of(TEXT_RESOURCES):
		var source := text_of(path)
		_check_references(path, source, line_starts(source))
	_check_settings()
	for name in _matches("\\.name\\s*=\\s*&?\"([^\"]+)\""): _made_names[name] = true
	_check_scenes()
	_check_actions()
	_check_groups()
	_check_animations()
	_check_copies()
	facts.scripts = _sources.size()


func _matches(pattern: String) -> Dictionary:
	var found := {}
	var expression := RegEx.create_from_string(pattern)
	for path in _sources:
		for item in expression.search_all(_sources[path].text): found[item.get_string(1)] = true
	return found


# --- Scripts that do not compile ------------------------------------------------

func _check_scripts() -> void:
	if log_capture != null: log_capture.drain()
	for path in _sources:
		if out_of_time(): return
		var script = ResourceLoader.load(path)
		if log_capture == null and (script == null or not script.can_instantiate()): add("script_error", path, 0, ["it cannot be loaded"])
	if log_capture == null: return
	var consequences := []
	for entry in log_capture.drain().entries:
		if entry.level != "script_error" or not str(entry.get("file", "")).begins_with("res://"): continue
		var text := str(entry.message).trim_prefix("Parse Error: ").trim_prefix("Compile Error: ")
		# One broken script makes every script that uses it fail too.
		if "depended scripts" in text or text.begins_with("Could not resolve") or text.begins_with("Could not preload"): consequences.append([entry, text])
		# Godot often explains the same mistake twice.
		elif not findings.any(func(finding): return finding.file == entry.file and finding.line == int(entry.get("line", 0))): add("script_error", entry.file, int(entry.get("line", 0)), [text])
	if findings.is_empty():
		for item in consequences: _add_once("script_error", item[0].file, int(item[0].get("line", 0)), [item[1]])


func _add_once(id: String, file: String, line: int, values: Array, node := "", severity := "") -> void:
	var key := [id, file, line, values, node]
	if _reported.has(key): return
	_reported[key] = true
	add(id, file, line, values, node, severity)


# --- Files that do not exist ----------------------------------------------------

func _check_references(file: String, text: String, starts: PackedInt32Array) -> void:
	var is_script := file.get_extension() == "gd"
	var guarded := {}
	for item in RegEx.create_from_string("exists\\(\\s*\"(res://[^\"]+)\"").search_all(text): guarded[item.get_string(1)] = true
	for item in _literal.search_all(text):
		var path := item.get_string(1)
		var line := line_at(starts, item.get_start())
		# A tool of the developer that looks outside of the project.
		if path.begins_with("uid://") or path.begins_with("res://.."): continue
		if not is_script:
			var header := text.substr(starts[line - 1], item.get_start() - starts[line - 1])
			var uid := RegEx.create_from_string("uid=\"(uid://\\w+)\"").search(header)
			# Godot follows the identifier first: the path may be an old one.
			if uid != null and ResourceUID.has_id(ResourceUID.text_to_id(uid.get_string(1))) and FileAccess.file_exists(ResourceUID.get_id_path(ResourceUID.text_to_id(uid.get_string(1)))): continue
		var after := text.substr(item.get_end(), 24).strip_edges(true, false)
		if "%" in path or "{" in path or "*" in path or (is_script and (after.begins_with("%") or after.begins_with("+") or after.begins_with(".format") or after.begins_with(".path_join"))): continue
		var before := text.substr(maxi(0, item.get_start() - 48), mini(48, item.get_start())).strip_edges(false, true)
		if is_script and (("open(" in before.right(12) and "WRITE" in after) or ("ResourceSaver.save(" in before)):
			_add_once("writes_in_project", file, line, [path])
			continue
		if is_script and before.ends_with("DirAccess.open(") and _changes_names(path): _add_once("lists_project", file, line, [path])
		var clean := path.get_slice("::", 0).trim_suffix("/")
		if clean.length() <= 6 or _known.has(clean) or _folders.has(clean) or guarded.has(path): continue
		if clean.begins_with("res://addons/dcc_mcp_godot") or clean.begins_with("res://.godot"): continue
		if _lower.has(clean.to_lower()): _add_once("wrong_case", file, line, [path, _lower[clean.to_lower()]])
		elif FileAccess.file_exists(clean) or DirAccess.dir_exists_absolute(clean): continue
		else:
			var is_load: bool = not is_script or before.ends_with("load(") or before.ends_with("change_scene_to_file(")
			if is_load or not clean.get_extension().is_empty(): _add_once("missing_file", file, line, [path], "", "error" if is_load else "warning")


func _check_settings() -> void:
	for property in ProjectSettings.get_property_list():
		var name := str(property.name)
		if not (name.begins_with("autoload/") or name in ["application/run/main_scene", "application/config/icon", "application/boot_splash/image", "gui/theme/custom", "gui/theme/custom_font", "audio/buses/default_bus_layout"]): continue
		var path := str(ProjectSettings.get_setting(name)).trim_prefix("*")
		if name == "audio/buses/default_bus_layout" and path == "res://default_bus_layout.tres": continue
		if path.begins_with("uid://"): path = ResourceUID.get_id_path(ResourceUID.text_to_id(path)) if ResourceUID.has_id(ResourceUID.text_to_id(path)) else path
		if path.is_empty() or _known.has(path) or path.begins_with("res://addons/"): continue
		if _lower.has(path.to_lower()): _add_once("wrong_case", "res://project.godot", 0, [path, _lower[path.to_lower()]])
		else: _add_once("missing_file", "res://project.godot", 0, [path], name)


# --- Scenes ---------------------------------------------------------------------

func _check_scenes() -> void:
	var checked := 0
	var node_paths := RegEx.create_from_string("(?<![\\w\\)\\]\"'])(?:\\$(?:\"([^\"\\n]+)\"|(%?\\w+(?:/%?\\w+)*))|%([A-Za-z_]\\w*)|(?<!\\.)\\bget_node\\(\\s*\\^?\"([^\"\\n]+)\"\\s*\\))")
	for path in files_of(["tscn"]):
		if out_of_time(): break
		var packed := ResourceLoader.load(path) as PackedScene
		if packed == null: continue
		var scene := packed.instantiate()
		if scene == null: continue
		checked += 1
		# A script that does not compile has no methods: that is one problem, not ten.
		var source := text_of(path)
		if not findings.any(func(finding): return finding.id == "script_error" and finding.file in source): _check_connections(path, packed.get_state(), scene)
		_read_names(scene)
		for node in _with_scripts(scene, scene): _check_node_paths(path, scene, node, node_paths)
		scene.free()
	facts.scenes = checked
	# What only happens because no scene is really running is of no interest.
	if log_capture != null: log_capture.drain()


func _check_connections(path: String, state: SceneState, scene: Node) -> void:
	for index in state.get_connection_count():
		var target := scene.get_node_or_null(state.get_connection_target(index))
		var source := scene.get_node_or_null(state.get_connection_source(index))
		var method := str(state.get_connection_method(index))
		if target == null or source == null: continue
		# A C# script that is not built has no methods at all.
		var script = target.get_script()
		if script != null and script.resource_path.get_extension() != "gd": continue

		if not target.has_method(method): add("missing_method", path, 0, [method, str(state.get_connection_signal(index))], str(scene.get_path_to(target)))
		elif source.get_script() == null and not source.has_signal(state.get_connection_signal(index)): add("missing_signal", path, 0, [str(state.get_connection_signal(index)), source.get_class()], str(scene.get_path_to(source)))


func _read_names(node: Node) -> void:
	for group in node.get_groups(): _groups[str(group)] = true
	if node is AnimationMixer:
		for name in node.get_animation_list(): _animations[str(name)] = true
	elif (node is AnimatedSprite2D or node is AnimatedSprite3D) and node.sprite_frames != null:
		for name in node.sprite_frames.get_animation_names(): _animations[str(name)] = true
	for child in node.get_children(true): _read_names(child)


# Nodes of this very scene: those of an instance belong to their own scene.
func _with_scripts(node: Node, scene: Node) -> Array:
	var found := []
	if node.get_script() != null and (node == scene or node.owner == scene): found.append(node)
	for child in node.get_children(): found.append_array(_with_scripts(child, scene))
	return found


func _check_node_paths(scene_path: String, scene: Node, node: Node, expression: RegEx) -> void:
	var script: Script = node.get_script()
	while script != null:
		var source: Dictionary = _sources.get(script.resource_path, {})
		if not source.is_empty():
			for item in expression.search_all(source.text):
				var wanted := ""
				for index in [1, 2, 4]:
					if not item.get_string(index).is_empty(): wanted = item.get_string(index)
				if not item.get_string(3).is_empty(): wanted = "%" + item.get_string(3)
				if is_in_text(source.texts, item.get_start()): continue
				if wanted.is_empty() or wanted.begins_with("/") or wanted.begins_with("..") or node.has_node(wanted): continue
				if Array(wanted.split("/")).any(func(part): return _made_names.has(part)): continue
				if ("has_node(\"%s\"" % wanted) in source.text or ("get_node_or_null(\"%s\"" % wanted) in source.text: continue
				var line := line_at(source.starts, item.get_start())
				var start: int = source.starts[line - 1]
				var at_start: bool = "@onready" in source.text.substr(start, item.get_start() - start)
				_add_once("missing_node", script.resource_path, line, [wanted, scene_path], str(scene.get_path_to(node)), "error" if at_start else "warning")
		script = script.get_base_script()


# --- Names used by the code -----------------------------------------------------

func _check_actions() -> void:
	var made := _matches("add_action\\(\\s*&?\"([^\"]+)\"")
	var unsure := not _matches("(add_action\\(\\s*[^&\"\\s])").is_empty()
	var call := RegEx.create_from_string("\\b" + ACTIONS + "\\(([^()\\n]*)\\)")
	var text := RegEx.create_from_string("\"([^\"]+)\"")
	for path in _sources:
		for item in call.search_all(_sources[path].text):
			for name in text.search_all(item.get_string(1)):
				var action := name.get_string(1)
				if InputMap.has_action(action) or made.has(action): continue
				_add_once("unknown_action", path, line_at(_sources[path].starts, item.get_start()), [action, _closest(action, InputMap.get_actions())], "", "warning" if unsure else "error")


func _check_groups() -> void:
	if not _matches("(add_to_group\\(\\s*[^&\"\\s])").is_empty(): return
	var known := _matches("add_to_group\\(\\s*&?\"([^\"]+)\"")
	known.merge(_groups)
	for property in ProjectSettings.get_property_list():
		if str(property.name).begins_with("global_group/"): known[str(property.name).trim_prefix("global_group/")] = true
	var call := RegEx.create_from_string("\\b(?:get_nodes_in_group|get_first_node_in_group|get_node_count_in_group|is_in_group|call_group|notify_group|set_group)\\(\\s*&?\"([^\"]+)\"")
	for path in _sources:
		for item in call.search_all(_sources[path].text):
			if not known.has(item.get_string(1)): _add_once("unknown_group", path, line_at(_sources[path].starts, item.get_start()), [item.get_string(1), _closest(item.get_string(1), known.keys())])


func _check_animations() -> void:
	if _animations.is_empty() or not _matches("(add_animation(?:_library)?\\()").is_empty(): return
	# Only receivers that are plainly animations: many games have a sound
	# manager with a play() of its own.
	var call := RegEx.create_from_string("(?i)\\$?\\w*(?:anim|sprite)\\w*\\.(?:play|play_backwards|queue)\\(\\s*&?\"([^\"]+)\"")
	for path in _sources:
		for item in call.search_all(_sources[path].text):
			if not _animations.has(item.get_string(1)): _add_once("unknown_animation", path, line_at(_sources[path].starts, item.get_start()), [item.get_string(1), _closest(item.get_string(1), _animations.keys())])


static func _closest(name: String, known: Array) -> String:
	var best := ""
	@warning_ignore("integer_division")
	var least := 1 + name.length() / 4
	for other in known:
		var gap := _typing_errors(name.to_lower(), str(other).to_lower())
		if gap <= least and (best.is_empty() or gap < least):
			least = gap
			best = str(other)
	return best


# Letters to add, remove or change to turn one word into the other.
static func _typing_errors(left: String, right: String) -> int:
	if absi(left.length() - right.length()) > 4: return 99
	var row := range(right.length() + 1)
	for i in left.length():
		var next := [i + 1]
		for j in right.length(): next.append(mini(mini(row[j + 1], next[j]) + 1, row[j] + int(left[i] != right[j])))
		row = next
	return row[-1]


# --- The same function written twice --------------------------------------------

func _check_copies() -> void:
	var seen := {}
	for path in _sources:
		var lines: PackedStringArray = _sources[path].text.split("\n")
		var index := 0
		while index < lines.size():
			var line := lines[index]
			index += 1
			if not (line.begins_with("func ") or line.begins_with("static func ")): continue
			var start := index
			var body := PackedStringArray()
			while index < lines.size() and (lines[index].is_empty() or lines[index][0] in ["\t", " "]):
				if not lines[index].strip_edges().is_empty(): body.append(lines[index].strip_edges())
				index += 1
			if body.size() < MIN_COPIED_LINES: continue
			var key := "\n".join(body).md5_text()
			var name := line.trim_prefix("static ").trim_prefix("func ").get_slice("(", 0)
			if seen.has(key) and seen[key][0] != path: add("copied_code", path, start, [name, "%s:%d" % seen[key], body.size()])
			elif not seen.has(key): seen[key] = [path, start]


# Scenes, resources, scripts and imported files get other names in an exported
# game. A folder of texts does not change.
func _changes_names(folder: String) -> bool:
	var start := folder.trim_suffix("/") + "/"
	return _known.keys().any(func(path): return path.begins_with(start) and (path.get_extension() in ["tscn", "tres", "scn", "res", "gd"] or FileAccess.file_exists(path + ".import")))
