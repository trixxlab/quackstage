@tool
extends RefCounted
# Adds ready-made pieces to a project: bricks, music, sound effects.
#
# A brick is copied into res://bricks/<name>/ and belongs to the project from then
# on: it does not need the addon, and anybody may change it. A receipt says what
# was copied, so that a brick can be updated or removed without touching what a
# person has changed since.
#
# Making sound takes seconds: it happens in threads, and the answer is sent when
# the files are written.

signal changed
signal progress(text: String)

const List = preload("res://addons/dcc_mcp_godot/brick_list.gd")
const Synth = preload("res://addons/dcc_mcp_godot/sound_synth.gd")
const Composer = preload("res://addons/dcc_mcp_godot/music_composer.gd")
const Maker = preload("res://addons/dcc_mcp_godot/music_maker.gd")
const Styles = preload("res://addons/dcc_mcp_godot/music_styles.gd")
const Library = preload("res://addons/dcc_mcp_godot/sound_library.gd")
const Codec = preload("res://addons/dcc_mcp_godot/property_codec.gd")

const TOOLS := ["list_bricks", "add_brick", "remove_brick", "compose_music", "make_sounds"]
const SOURCE := "res://addons/dcc_mcp_godot/bricks/"
const HOME := "res://bricks/"
const RECEIPT := "res://bricks/bricks.cfg"
const MUSIC := "res://music/"
const SOUNDS := "res://sounds/"
const VARIATIONS := 3
const VOWELS := ["a", "e", "i", "o", "u"]

var _plugin
var _queue: Array[Dictionary] = []
var _current := {}
var _stopping := false


func _init(plugin) -> void:
	_plugin = plugin


static func handles(name: String) -> bool:
	return name in TOOLS


func is_busy() -> bool:
	return not _current.is_empty()


func shutdown() -> void:
	_stopping = true
	if _current.has("group"): WorkerThreadPool.wait_for_group_task_completion(_current.group)
	if _current.has("task"): WorkerThreadPool.wait_for_task_completion(_current.task)
	_current = {}
	_queue.clear()


# `answered` receives the result, or {"__error__": …}. One thing is made at a time.
func request(id, name: String, params: Dictionary) -> void:
	run(name, params, func(result: Dictionary) -> void:
		if result.has("__error__"): _plugin._send_json({"type": "response", "id": id, "error": {"code": -32000, "message": result.__error__}})
		else: _plugin._send_json({"type": "response", "id": id, "result": result}))


func run(name: String, params: Dictionary, answered: Callable) -> void:
	if name == "list_bricks":
		answered.call(list(params))
		return
	_queue.append({"name": name, "params": params, "answered": answered})
	_next()


func process() -> void:
	if _current.is_empty(): return
	if _current.has("group"):
		if not WorkerThreadPool.is_group_task_completed(_current.group): return
		WorkerThreadPool.wait_for_group_task_completion(_current.group)
		_current.erase("group")
	elif _current.has("task"):
		if not WorkerThreadPool.is_task_completed(_current.task): return
		WorkerThreadPool.wait_for_task_completion(_current.task)
		_current.erase("task")
	else: return
	var then: Callable = _current.then
	then.call()


func _next() -> void:
	if not _current.is_empty() or _queue.is_empty() or _stopping: return
	_current = _queue.pop_front()
	match _current.name:
		"add_brick": _add(_current.params)
		"remove_brick": _finish(_remove(_current.params))
		"compose_music", "listen": _compose(_current.params)
		"make_sounds": _make_sounds(_current.params)


func _finish(result: Dictionary) -> void:
	var answered: Callable = _current.answered
	_current = {}
	progress.emit("")
	if answered.is_valid(): answered.call(result)
	changed.emit()
	_next()


func _fail(text: String) -> void:
	_finish({"__error__": text})


# --- Listing --------------------------------------------------------------------

func list(_params: Dictionary) -> Dictionary:
	var bricks := []
	for name in List.BRICKS:
		var brick: Dictionary = List.BRICKS[name]
		var state := installed(name)
		var entry := {"brick": name, "about": brick.about[0], "added": not state.is_empty(), "how": brick.how, "settings": _settings_of(name)}
		if brick.has("autoload"): entry.autoload = brick.autoload
		if brick.has("better"): entry.better_with = brick.better
		if not state.is_empty(): entry.changed_by_hand = _changed_files(state)
		bricks.append(entry)
	return {"bricks": bricks, "music_styles": Styles.STYLES.keys(), "sounds": Library.SOUNDS, "music": _musics()}


# What the receipt says about a brick: {} when it is not in the project.
func installed(name: String) -> Dictionary:
	var receipt := ConfigFile.new()
	if receipt.load(RECEIPT) != OK or not receipt.has_section(name): return {}
	return {"files": receipt.get_value(name, "files", {}), "inputs": receipt.get_value(name, "inputs", [])}


func _musics() -> Array:
	var found := []
	for name in DirAccess.get_directories_at(MUSIC) if DirAccess.dir_exists_absolute(MUSIC) else PackedStringArray():
		if FileAccess.file_exists("%s%s/%s.tres" % [MUSIC, name, name]): found.append("%s%s/%s.tres" % [MUSIC, name, name])
	return found


# The exported properties of a brick, with their usual value and what they accept.
func _settings_of(name: String) -> Dictionary:
	var path := SOURCE + "%s/%s.gd" % [name, name]
	var settings := {}
	if not List.BRICKS[name].has("autoload"): return settings
	var expression := RegEx.create_from_string("(?m)^@export([a-z_]*)(?:\\((.*?)\\))? var (\\w+)(?:: [\\w\\[\\]]+)? :?= (.+?)(?:: set.*)?$")
	for found in expression.search_all(FileAccess.get_file_as_string(path)):
		var text := found.get_string(4)
		var limits := found.get_string(2).replace("\"", "")
		settings[found.get_string(3)] = text if limits.is_empty() else "%s (%s)" % [text, limits]
	return settings


# --- Adding ---------------------------------------------------------------------

func _add(params: Dictionary) -> void:
	var name := str(params.get("brick", ""))
	if not List.BRICKS.has(name): return _fail("brick must be one of %s" % ", ".join(List.BRICKS.keys()))
	var options = params.get("settings", {})
	if not options is Dictionary: return _fail("settings must be an object such as {\"look\": \"cartoon\"}")
	var names: Array = List.BRICKS[name].get("needs", []).filter(func(other): return installed(other).is_empty())
	names.append(name)
	# Everything that could refuse is looked at before the first file is written.
	for one in names:
		var autoload: String = List.BRICKS[one].get("autoload", "")
		var setting := "autoload/" + autoload
		if not autoload.is_empty() and ProjectSettings.has_setting(setting) and not str(ProjectSettings.get_setting(setting)).ends_with(_scene_path(one)):
			return _fail("This project already has an autoload named %s (%s). The brick needs that name: rename the other one first." % [autoload, ProjectSettings.get_setting(setting)])
	if not options.is_empty() and not List.BRICKS[name].has("autoload"): return _fail("The brick %s has no settings: they are on its scenes. %s" % [name, List.BRICKS[name].how[1] if List.BRICKS[name].how.size() > 1 else ""])
	for option in options:
		if not _settings_of(name).has(option): return _fail("The brick %s has no setting named %s. It has: %s" % [name, option, ", ".join(_settings_of(name).keys())])
	_current.names = names
	_current.options = options
	_current.kept = []
	_current.written = []
	_current.files = {}
	for one in names:
		var files := {}
		for file in DirAccess.get_files_at(SOURCE + one):
			var error := _copy(SOURCE + one + "/" + file, HOME + one + "/" + file, installed(one).get("files", {}), files, bool(params.get("overwrite", false)))
			if not error.is_empty(): return _fail(error)
		_current.files[one] = files
	# The sounds, in threads.
	var wanted := []
	for one in names:
		for sound in List.BRICKS[one].get("sounds", []): wanted.append([one, sound, HOME + one + "/sounds/" + sound + ".res"])
		if List.BRICKS[one].get("syllables", false):
			for vowel in VOWELS:
				for start in ["", "b", "m"]: wanted.append([one, "syllable:" + start + ":" + vowel, HOME + one + "/sounds/" + start + vowel + ".res"])
	# Those a person has put there instead of ours stay.
	_current.wanted = wanted.filter(func(item): return params.get("overwrite", false) or not FileAccess.file_exists(item[2]))
	for item in wanted:
		if item not in _current.wanted: _current.files[item[0]][item[2]] = installed(item[0]).get("files", {}).get(item[2], FileAccess.get_sha256(item[2]))
	_current.then = _add_sounds
	if _current.wanted.is_empty(): _add_sounds()
	else: _make(_current.wanted.map(func(item): return item[1]), VARIATIONS, 1)


# `now` receives the digest of what we wrote, so that a change can be seen later.
func _copy(from: String, to: String, before: Dictionary, now: Dictionary, overwrite: bool) -> String:
	if FileAccess.file_exists(to) and not overwrite:
		var here := FileAccess.get_sha256(to)
		if here != before.get(to, "") and here != FileAccess.get_sha256(from):
			_current.kept.append(to)
			now[to] = before.get(to, "")
			return ""
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	var file := FileAccess.open(to, FileAccess.WRITE)
	if file == null: return "Cannot write %s: %s" % [to, error_string(FileAccess.get_open_error())]
	file.store_buffer(FileAccess.get_file_as_bytes(from))
	file.close()
	now[to] = FileAccess.get_sha256(to)
	_current.written.append(to)
	return ""


# Each sound in its own thread; the engine's objects are made afterwards.
func _make(names: Array, variations: int, number: int) -> void:
	var made := []
	made.resize(names.size())
	_current.made = made
	progress.emit("sounds")
	_current.group = WorkerThreadPool.add_group_task(func(index: int) -> void:
		if _stopping: return
		made[index] = Library.stream(names[index], variations, number), names.size(), maxi(1, OS.get_processor_count() - 2), false, "Making sounds")


func _add_sounds() -> void:
	for index in _current.wanted.size():
		var item: Array = _current.wanted[index]
		DirAccess.make_dir_recursive_absolute(item[2].get_base_dir())
		var error := ResourceSaver.save(_current.made[index], item[2], ResourceSaver.FLAG_COMPRESS)
		if error != OK: return _fail("Cannot write %s: %s" % [item[2], error_string(error)])
		_current.files[item[0]][item[2]] = FileAccess.get_sha256(item[2])
		_current.written.append(item[2])
	var receipt := ConfigFile.new()
	receipt.load(RECEIPT)
	var notes := []
	for one in _current.names:
		var brick: Dictionary = List.BRICKS[one]
		var inputs: Array = installed(one).get("inputs", [])
		if brick.get("inputs", false):
			for action in List.INPUTS:
				if ProjectSettings.has_setting("input/" + action): continue
				ProjectSettings.set_setting("input/" + action, List.input_setting(action))
				inputs.append(action)
			if not inputs.is_empty(): notes.append("Actions added to the project: %s" % ", ".join(inputs))
		if brick.has("autoload"):
			var error := _write_scene(one, _current.options if one == _current.params.brick else {})
			if not error.is_empty(): return _fail(error)
		receipt.set_value(one, "files", _current.files[one])
		receipt.set_value(one, "inputs", inputs)
	receipt.save(RECEIPT)
	ProjectSettings.save()
	_look_at_files()
	var name: String = _current.params.brick
	var result := {"added": _current.names, "folder": HOME + name + "/", "files_written": _current.written.size(), "how": List.BRICKS[name].how}
	if List.BRICKS[name].has("autoload"): result.merge({"autoload": List.BRICKS[name].autoload, "settings_file": _scene_path(name)})
	if not _current.kept.is_empty(): result.kept_as_you_changed_them = _current.kept
	var missing: Array = List.BRICKS[name].get("better", []).filter(func(other): return installed(other).is_empty())
	if not missing.is_empty(): notes.append("Even better with: %s" % ", ".join(missing))
	if not notes.is_empty(): result.notes = notes
	_finish(result)


static func _scene_path(name: String) -> String:
	return HOME + "%s/%s.tscn" % [name, name]


# The autoload is a scene: its settings can then be changed in the inspector.
# An existing one keeps the settings somebody chose.
func _write_scene(name: String, options: Dictionary) -> String:
	var path := _scene_path(name)
	var script := ResourceLoader.load(HOME + "%s/%s.gd" % [name, name], "", ResourceLoader.CACHE_MODE_REPLACE) as Script
	if script == null or script.get_instance_base_type() != &"Node": return "The brick %s does not compile in this version of Godot" % name
	var node: Node = null
	if FileAccess.file_exists(path):
		var before := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE) as PackedScene
		if before != null: node = before.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	if node == null:
		node = Node.new()
		node.name = List.BRICKS[name].autoload
		node.set_script(script)
	for option in options:
		var assigned := _set_option(node, option, options[option])
		if not assigned.is_empty():
			node.free()
			return assigned
	var scene := PackedScene.new()
	var error := scene.pack(node)
	node.free()
	if error == OK: error = ResourceSaver.save(scene, path)
	if error != OK: return "Cannot write %s: %s" % [path, error_string(error)]
	var setting := "autoload/%s" % List.BRICKS[name].autoload
	if not ProjectSettings.has_setting(setting): _plugin.add_autoload_singleton(List.BRICKS[name].autoload, path)
	return ""


func _set_option(node: Node, option: String, value) -> String:
	var info := Codec.property_info(node, option)
	if info.is_empty(): return "The setting %s cannot be changed" % option
	var made := Codec.convert_for(node, option, value)
	if made.has("error"): return "The setting %s: %s" % [option, made.error]
	node.set(option, made.value)
	return ""


# --- Removing -------------------------------------------------------------------

func _remove(params: Dictionary) -> Dictionary:
	var name := str(params.get("brick", ""))
	if not List.BRICKS.has(name): return {"__error__": "brick must be one of %s" % ", ".join(List.BRICKS.keys())}
	var state := installed(name)
	if state.is_empty(): return {"__error__": "The brick %s is not in this project" % name}
	for other in List.BRICKS:
		if name in List.BRICKS[other].get("needs", []) and not installed(other).is_empty(): return {"__error__": "The brick %s needs %s: remove %s first" % [other, name, other]}
	var brick: Dictionary = List.BRICKS[name]
	var changed_files := _changed_files(state)
	if brick.has("autoload") and str(ProjectSettings.get_setting("autoload/" + brick.autoload, "")).ends_with(_scene_path(name)): _plugin.remove_autoload_singleton(brick.autoload)
	var kept_inputs := []
	for action in state.inputs:
		if not ProjectSettings.has_setting("input/" + action): continue
		if _written(ProjectSettings.get_setting("input/" + action)) == _written(List.input_setting(action)): ProjectSettings.set_setting("input/" + action, null)
		else: kept_inputs.append(action)
	var removed := 0
	for path: String in state.files.keys() + [_scene_path(name)]:
		if path in changed_files or not FileAccess.file_exists(path): continue
		for extra in ["", ".uid", ".import"]:
			if FileAccess.file_exists(path + extra): DirAccess.remove_absolute(path + extra)
		removed += 1
	for folder in [HOME + name + "/sounds", HOME + name]:
		# Only when nothing is left inside.
		if DirAccess.dir_exists_absolute(folder) and DirAccess.get_files_at(folder).is_empty() and DirAccess.get_directories_at(folder).is_empty(): DirAccess.remove_absolute(folder)
	var receipt := ConfigFile.new()
	receipt.load(RECEIPT)
	receipt.erase_section(name)
	if receipt.get_sections().is_empty():
		DirAccess.remove_absolute(RECEIPT)
		if DirAccess.dir_exists_absolute(HOME) and DirAccess.get_files_at(HOME).is_empty() and DirAccess.get_directories_at(HOME).is_empty(): DirAccess.remove_absolute(HOME.trim_suffix("/"))
	else: receipt.save(RECEIPT)
	ProjectSettings.save()
	_look_at_files()
	var result := {"removed": name, "files_removed": removed}
	if not changed_files.is_empty(): result.kept_as_you_changed_them = changed_files
	if not kept_inputs.is_empty(): result.kept_actions_as_you_changed_them = kept_inputs
	var used := _uses_of(name)
	if not used.is_empty(): result.still_used_in = used
	return result


static func _written(input: Dictionary) -> Array:
	return input.get("events", []).map(func(event): return event.as_text() if event is InputEvent else "")


func _changed_files(state: Dictionary) -> Array:
	return state.files.keys().filter(func(path): return FileAccess.file_exists(path) and FileAccess.get_sha256(path) != state.files[path])


# Scripts and scenes that speak of a brick that has just gone.
func _uses_of(name: String) -> Array:
	var found := []
	var words := [HOME + name + "/"]
	if List.BRICKS[name].has("autoload"): words.append(List.BRICKS[name].autoload + ".")
	_search("res://", words, found)
	return found


func _search(folder: String, words: Array, found: Array) -> void:
	for name in DirAccess.get_directories_at(folder):
		var inside := folder.path_join(name)
		if name.begins_with(".") or inside in ["res://addons", "res://bricks"] or FileAccess.file_exists(inside.path_join(".gdignore")): continue
		_search(inside, words, found)
	for file in DirAccess.get_files_at(folder):
		if found.size() >= 20 or file.get_extension() not in ["gd", "tscn"]: continue
		var path := folder.path_join(file)
		var text := FileAccess.get_file_as_string(path)
		for word: String in words:
			if RegEx.create_from_string("(?<![\\w.])" + word.replace(".", "\\.")).search(text) != null:
				found.append(path)
				break


# --- Music ----------------------------------------------------------------------

# "listen" is for the panel: the same music, kept in memory instead of files.
func _compose(params: Dictionary) -> void:
	var name := str(params.get("name", "")).strip_edges()
	if name.is_empty(): name = "%s_%d" % [params.get("style", "surprise"), int(params.get("seed", 1))]
	if not name.is_valid_filename() or name.begins_with(".") or name != name.to_lower() or " " in name: return _fail("name must be a simple file name, in small letters, such as village_theme")
	if int(params.get("bars", 16)) not in [4, 8, 16, 32]: return _fail("bars must be 4, 8, 16 or 32")
	var tempo := float(params.get("tempo", 100))
	if tempo < 40 or tempo > 240: return _fail("tempo must be between 40 and 240 beats per minute")
	var folder := MUSIC + name + "/"
	if _current.name != "listen" and DirAccess.dir_exists_absolute(folder) and not params.get("overwrite", false) and not DirAccess.get_files_at(folder).is_empty(): return _fail("%s already exists. Choose another name, or pass overwrite: true." % folder)
	var piece := Composer.compose(params)
	if piece.has("error"): return _fail(piece.error)
	_current.merge({"piece": piece, "folder": folder, "music": name, "layers": {}})
	_current.then = _finish_music
	progress.emit("music")
	_current.group = Maker.render(piece, _current.layers, func(): return _stopping)


func _finish_music() -> void:
	var piece: Dictionary = _current.piece
	var layers: Dictionary = _current.layers
	var out := {}
	_current.out = out
	_current.then = _save_music
	_current.task = WorkerThreadPool.add_task(func() -> void:
		out.measures = Maker.finish(piece, layers)
		out.streams = {}
		for layer in Composer.LAYERS: out.streams[layer] = Synth.stream(Synth.to_bytes(layers[layer][0], layers[layer][1]), true, true)
		for phrase in layers.stingers: out.streams[phrase] = Synth.stream(Synth.to_bytes(layers.stingers[phrase][0], layers.stingers[phrase][1]), true), false, "Finishing music")


func _save_music() -> void:
	var piece: Dictionary = _current.piece
	var folder: String = _current.folder
	var streams: Dictionary = _current.out.streams
	if _current.name == "listen": return _finish({"stream": Maker.stream(piece, streams), "style": piece.style, "seed": piece.seed, "tempo": roundi(piece.tempo), "key": "%s %s" % [piece.key, piece.scale]})
	DirAccess.make_dir_recursive_absolute(folder)
	var size := 0
	for part in streams:
		var path := "%s%s.res" % [folder, part]
		var error := ResourceSaver.save(streams[part], path, ResourceSaver.FLAG_COMPRESS)
		if error != OK: return _fail("Cannot write %s: %s" % [path, error_string(error)])
		streams[part].take_over_path(path)
		size += FileAccess.get_file_as_bytes(path).size()
	var all := Maker.stream(piece, streams)
	var path: String = "%s%s.tres" % [folder, _current.music]
	var error := ResourceSaver.save(all, path)
	if error != OK: return _fail("Cannot write %s: %s" % [path, error_string(error)])
	all.take_over_path(path)
	var notes := FileAccess.open("%s%s.mid" % [folder, _current.music], FileAccess.WRITE)
	if notes != null:
		notes.store_buffer(Maker.midi(piece))
		notes.close()
	_look_at_files()
	var result := {
		"music": path, "folder": folder, "style": piece.style, "seed": piece.seed, "tempo": piece.tempo, "key": "%s %s" % [piece.key, piece.scale], "bars": piece.bars, "chords": piece.chords,
		"layers": Composer.LAYERS, "phrases": ["win", "lose", "surprise"], "notes_file": "%s%s.mid" % [folder, _current.music], "megabytes": snappedf(size / 1048576.0, 0.01), "measures": _current.out.measures,
		"how": ["Music.play(\"%s\")" % path, "Music.intensity = 0.0 to 1.0 brings the layers in", "Another seed gives another tune in the same style"],
	}
	if installed("music").is_empty(): result.how.push_front("add_brick music first: it brings the layers in and keeps the beat. Without it, any AudioStreamPlayer plays this file.")
	_finish(result)


# --- Sound effects --------------------------------------------------------------

func _make_sounds(params: Dictionary) -> void:
	var asked = params.get("sounds", [])
	if asked is String: asked = [asked]
	if not asked is Array or asked.is_empty(): return _fail("sounds must be a list of names, or of families: game, interface, funny")
	var names := []
	for item in asked:
		for name in Library.SOUNDS.get(str(item), [str(item)]):
			if name not in Library.names(): return _fail("There is no sound named %s. There are: %s" % [name, ", ".join(Library.names())])
			if name not in names: names.append(name)
	var folder := str(params.get("folder", SOUNDS)).trim_suffix("/") + "/"
	if not folder.begins_with("res://") or ".." in folder or folder.begins_with("res://addons/dcc_mcp_godot"): return _fail("folder must be a folder of the project, such as res://sounds")
	var variations := int(params.get("variations", VARIATIONS))
	if variations < 1 or variations > 8: return _fail("variations must be between 1 and 8")
	var there := names.filter(func(name): return FileAccess.file_exists(folder + name + ".res"))
	if not there.is_empty() and not params.get("overwrite", false): return _fail("These already exist in %s: %s. Pass overwrite: true, or another folder." % [folder, ", ".join(there)])
	_current.merge({"sound_names": names, "folder": folder})
	_current.then = _save_sounds
	_make(names, variations, int(params.get("seed", 1)))


func _save_sounds() -> void:
	DirAccess.make_dir_recursive_absolute(_current.folder)
	var files := []
	for index in _current.sound_names.size():
		var path: String = _current.folder + _current.sound_names[index] + ".res"
		var error := ResourceSaver.save(_current.made[index], path, ResourceSaver.FLAG_COMPRESS)
		if error != OK: return _fail("Cannot write %s: %s" % [path, error_string(error)])
		_current.made[index].take_over_path(path)
		files.append(path)
	_look_at_files()
	_finish({"files": files, "how": ["Give one of these files to an AudioStreamPlayer, or put it in res://bricks/feel/sounds/ under the name of a moment"]})


# --- Small helpers --------------------------------------------------------------

func _look_at_files() -> void:
	var system := EditorInterface.get_resource_filesystem()
	if system != null and not system.is_scanning(): system.scan()
