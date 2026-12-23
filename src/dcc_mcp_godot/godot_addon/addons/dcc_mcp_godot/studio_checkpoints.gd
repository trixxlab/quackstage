@tool
extends RefCounted
# Saves and restores the state of the project files.
#
# A checkpoint lists every project file with its content hash. The contents that
# changed since the previous one go one after the other into a single pack file:
# creating a file for each would be a hundred times slower. Everything is under
# res://.godot/, which version control and the AI's file tools leave alone. Open
# scenes with unsaved changes are stored as they are in the editor. Reading files
# happens on a thread, so the editor stays responsive; restoring happens on the
# main thread.

signal finished(result: Dictionary)

const ROOT := "res://.godot/dcc_mcp_godot/checkpoints"
const SELF := "res://addons/dcc_mcp_godot"
const FORMAT := 1
const MAX_POINTS := 40
const MAX_LAB_POINTS := 12
const MAX_FILE_BYTES := 16777216
# A file named by the request about to run is worth more than an average one.
const MAX_NAMED_FILE_BYTES := 134217728
const MAX_NEW_BYTES := 268435456
const MAX_FILES := 100000
const MAX_ACTIONS := 60
# File times have a resolution of one or two seconds: a file changed just before
# it was read can change again without a new time.
const RECENT_SECONDS := 3

var points: Array[Dictionary] = []
var busy := false
# What the AI did since the last checkpoint: [action, target] pairs.
var actions: Array = []
# The point being restored must survive the one saved just before.
var protected_id := ""

var _root: String
var _thread: Thread
var _job: Dictionary = {}
var _cancelled := false
var _files_cache: Dictionary = {}


func _init(root := ROOT) -> void:
	_root = root
	_load_index()


func shutdown() -> void:
	_cancelled = true
	if _thread != null and _thread.is_started(): _thread.wait_to_finish()
	_thread = null
	busy = false


# Start a checkpoint. `finished` follows with {"point": …}, {"same": point} when
# nothing changed since the last one, or {"error": …}.
func begin(label: String, kind := "auto", named_paths: Array[String] = []) -> void:
	if busy: return
	busy = true
	var scenes := read_unsaved_scenes()
	if scenes.has("error"):
		_finish.call_deferred({"error": scenes.error})
		return
	_job = {
		"label": label,
		"kind": kind,
		"named": named_paths,
		"scenes": scenes.contents,
		"actions": actions.slice(-MAX_ACTIONS),
		"action_count": actions.size(),
		"id": "%d-%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()],
		"previous": files_of(points.back()) if not points.is_empty() else {},
		"last": points.back() if not points.is_empty() else {},
	}
	_cancelled = false
	_thread = Thread.new()
	var error := _thread.start(_run.bind(_job))
	if error != OK: _finish.call_deferred({"error": error_string(error)})


# Called every frame by the plugin.
func process() -> void:
	if _thread == null or not _thread.is_started() or _thread.is_alive(): return
	var result: Dictionary = _thread.wait_to_finish()
	_thread = null
	_finish(result)


func _finish(result: Dictionary) -> void:
	_thread = null
	busy = false
	if result.has("point"):
		points.append(result.point)
		actions = actions.slice(_job.action_count)
		_files_cache = {result.point.id: result.files}
		var error := _save_point(result.point, result.files)
		if error.is_empty(): error = _save_index()
		if error.is_empty(): _drop_old_points()
		else:
			points.pop_back()
			result = {"error": error}
	finished.emit(result)


# --- Reading the project (thread) ---------------------------------------------

func _run(job: Dictionary) -> Dictionary:
	var started := int(Time.get_unix_time_from_system())
	var pack := Pack.new(_root.path_join(job.id + ".pack"))
	var state := {"files": {}, "pack": pack, "known": {}, "uncovered": 0, "error": "", "started": started}
	for entry in job.previous.values():
		if not str(entry.sha).is_empty(): state.known[entry.sha] = entry
	var found := []
	_list_files("res://", job, state, found)
	# Small files first: scripts and scenes must not lose their place to sounds
	# and models when a large project fills the pack.
	found.sort_custom(func(left, right): return left[1] < right[1])
	for item in found:
		if _cancelled or not state.error.is_empty(): break
		_read_file(item[0], item[1], job, state)
	for path in job.scenes:
		var entry := _keep(job.scenes[path], state)
		entry.unsaved = true
		state.files[path] = entry
	if _cancelled: state.error = "cancelled"
	if state.error.is_empty(): state.error = pack.finish()
	if not state.error.is_empty():
		pack.discard()
		return {"error": state.error}
	var changed := _count_changes(job.previous, state.files)
	if not job.last.is_empty() and changed == 0 and pack.size == 0: return {"same": job.last}
	return {
		"point": {
			"id": job.id,
			"time": started,
			"label": job.label,
			"kind": job.kind,
			"files": state.files.size(),
			"changed": changed if not job.last.is_empty() else 0,
			"uncovered": state.uncovered,
			"actions": job.actions,
		},
		"files": state.files,
	}


func _list_files(path: String, job: Dictionary, state: Dictionary, found: Array) -> void:
	var directory := DirAccess.open(path)
	if directory == null: return
	directory.include_hidden = false
	if directory.file_exists(".gdignore"): return
	for name in directory.get_directories():
		if _cancelled or not state.error.is_empty(): return
		var child := path.path_join(name)
		# A link could lead out of the project, and restoring would follow it.
		if name.begins_with(".") or child == SELF or directory.is_link(name): continue
		_list_files(child, job, state, found)
	for name in directory.get_files():
		if name.begins_with(".") or directory.is_link(name): continue
		var file := path.path_join(name)
		found.append([file, _size_of(file) if file not in job.named else 0])
	if found.size() > MAX_FILES: state.error = "more than %d files" % MAX_FILES


func _read_file(path: String, size: int, job: Dictionary, state: Dictionary) -> void:
	if path in job.named: size = _size_of(path)
	var time := int(FileAccess.get_modified_time(path))
	var known: Dictionary = job.previous.get(path, {})
	var same: bool = not known.is_empty() and not known.has("unsaved") and int(known.size) == size and int(known.time) == time
	var named: bool = path in job.named
	if same and not known.has("recent") and (not str(known.sha).is_empty() or not named):
		state.files[path] = known
		if str(known.sha).is_empty(): state.uncovered += 1
		return
	var entry := {"sha": "", "size": size, "time": time}
	var limit := MAX_NAMED_FILE_BYTES if named else MAX_FILE_BYTES
	if size >= 0 and size <= limit and state.pack.size + size <= MAX_NEW_BYTES:
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() == size: entry = _keep(bytes, state)
	entry.time = time
	if state.started - time <= RECENT_SECONDS: entry.recent = true
	if str(entry.sha).is_empty(): state.uncovered += 1
	state.files[path] = entry


static func _size_of(path: String) -> int:
	# FileAccess.get_size() is four times faster, but newer than Godot 4.4.
	if ClassDB.class_has_method("FileAccess", "get_size") and ClassDB.has_method("class_call_static"):
		return ClassDB.call("class_call_static", "FileAccess", "get_size", path)
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else -1


# Store a content unless the previous checkpoint already has it.
static func _keep(bytes: PackedByteArray, state: Dictionary) -> Dictionary:
	var sha := hash_of(bytes)
	var stored: Dictionary = state.known.get(sha, {})
	if stored.is_empty():
		stored = {"sha": sha, "size": bytes.size(), "pack": state.pack.name, "offset": state.pack.size}
		if not state.pack.add(bytes): state.error = "the disk refused %d bytes" % bytes.size()
		state.known[sha] = stored
	return {"sha": sha, "size": bytes.size(), "pack": stored.pack, "offset": stored.offset, "time": 0}


static func hash_of(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty(): context.update(bytes)
	return context.finish().hex_encode()


func content(entry: Dictionary) -> PackedByteArray:
	if not str(entry.get("pack", "")).is_valid_filename(): return PackedByteArray()
	var file := FileAccess.open(_root.path_join(entry.pack), FileAccess.READ)
	if file == null: return PackedByteArray()
	file.seek(int(entry.offset))
	return file.get_buffer(int(entry.size))


# Contents written one after the other. The file gets its name only once it has
# been read back, so a pack is complete or absent.
class Pack extends RefCounted:
	const BLOCK := 4194304

	var name: String
	var size := 0
	var _path: String
	var _file: FileAccess
	var _written := HashingContext.new()

	func _init(path: String) -> void:
		_path = path
		name = path.get_file()

	func add(bytes: PackedByteArray) -> bool:
		if bytes.is_empty(): return true
		if _file == null:
			if DirAccess.make_dir_recursive_absolute(_path.get_base_dir()) != OK: return false
			_file = FileAccess.open(_path + ".tmp", FileAccess.WRITE)
			if _file == null: return false
			_written.start(HashingContext.HASH_SHA256)
		_written.update(bytes)
		size += bytes.size()
		return _file.store_buffer(bytes)

	func finish() -> String:
		if _file == null: return ""
		_file.close()
		var file := FileAccess.open(_path + ".tmp", FileAccess.READ)
		if file == null: return error_string(FileAccess.get_open_error())
		var read := HashingContext.new()
		read.start(HashingContext.HASH_SHA256)
		var left := size
		while left > 0:
			var block := file.get_buffer(mini(left, BLOCK))
			if block.is_empty(): break
			read.update(block)
			left -= block.size()
		file.close()
		if left > 0 or read.finish() != _written.finish(): return "the disk did not keep what was written"
		var error := DirAccess.rename_absolute(_path + ".tmp", _path)
		return "" if error == OK else error_string(error)

	func discard() -> void:
		if _file == null: return
		_file.close()
		DirAccess.remove_absolute(_path + ".tmp")


static func same_content(left: Dictionary, right: Dictionary) -> bool:
	if left.is_empty() or right.is_empty(): return left.is_empty() and right.is_empty()
	if not str(left.sha).is_empty() and not str(right.sha).is_empty(): return left.sha == right.sha
	return left.get("size") == right.get("size") and left.get("time") == right.get("time")


static func _count_changes(before: Dictionary, after: Dictionary) -> int:
	var count := 0
	for path in after:
		if not same_content(before.get(path, {}), after[path]): count += 1
	for path in before:
		if not after.has(path): count += 1
	return count


# --- Open scenes ----------------------------------------------------------------

static func unsaved_scenes() -> Array[String]:
	var paths: Array[String] = []
	if EditorInterface.has_method("get_unsaved_scenes"):
		for path in EditorInterface.call("get_unsaved_scenes"):
			if not str(path).is_empty(): paths.append(str(path))
	return paths


# Keep an open scene as the editor would save it now. Its file on disk is older.
func read_unsaved_scenes() -> Dictionary:
	var contents := {}
	var unsaved := unsaved_scenes()
	if unsaved.is_empty(): return {"contents": contents}
	for root in EditorInterface.call("get_open_scene_roots"):
		if root == null or root.scene_file_path not in unsaved: continue
		var path: String = root.scene_file_path
		var packed := PackedScene.new()
		var error := packed.pack(root)
		var temporary := _root.path_join("unsaved.%s" % path.get_extension())
		if error == OK: error = DirAccess.make_dir_recursive_absolute(_root)
		if error == OK: error = ResourceSaver.save(packed, temporary)
		if error != OK: return {"error": "%s: %s" % [path, error_string(error)]}
		contents[path] = _with_identity_of(path, temporary)
		DirAccess.remove_absolute(temporary)
	return {"contents": contents}


# Saving under another name gives the copy an identifier of its own. Put back
# the one of the scene, or the references to it would break after a restore.
func _with_identity_of(path: String, copy: String) -> PackedByteArray:
	var id := ResourceLoader.get_resource_uid(path)
	if path.get_extension() != "tscn":
		if id != ResourceUID.INVALID_ID and ResourceSaver.has_method("set_uid"): ResourceSaver.call("set_uid", copy, id)
		return FileAccess.get_file_as_bytes(copy)
	var text := FileAccess.get_file_as_string(copy)
	var end := text.find("\n")
	var header := text.left(end)
	var expression := RegEx.create_from_string(" uid=\"[^\"]*\"")
	var identity := "" if id == ResourceUID.INVALID_ID else " uid=\"%s\"" % ResourceUID.id_to_text(id)
	if expression.search(header) != null: header = expression.sub(header, identity)
	elif not identity.is_empty(): header = header.trim_suffix("]") + identity + "]"
	return (header + text.substr(end)).to_utf8_buffer()


# --- Restoring ------------------------------------------------------------------

# What going from the last checkpoint to `point` changes:
# {"write": [paths], "remove": [paths], "uncovered": [paths]}
func plan(point: Dictionary) -> Dictionary:
	var target := files_of(point)
	var current := files_of(points.back())
	var result := {"write": [] as Array[String], "remove": [] as Array[String], "uncovered": [] as Array[String]}
	if target.is_empty(): return result
	for path in target:
		if same_content(current.get(path, {}), target[path]): continue
		if str(target[path].sha).is_empty(): result.uncovered.append(path)
		# Never overwrite a file whose present content could not be kept.
		elif current.has(path) and str(current[path].sha).is_empty(): result.uncovered.append(path)
		else: result.write.append(path)
	for path in current:
		if target.has(path): continue
		# Godot writes these next to a file by itself and would only do it again.
		if path.get_extension() in ["uid", "import"] and target.has(path.get_basename()): continue
		if str(current[path].sha).is_empty(): result.uncovered.append(path)
		else: result.remove.append(path)
	for list in result.values(): list.sort()
	return result


# Apply `plan(point)`. The caller has just made a checkpoint of the present
# state, so every overwritten or removed content is stored.
func restore(point: Dictionary) -> Dictionary:
	var changes := plan(point)
	var target := files_of(point)
	# Check every content before touching the first file.
	var contents := {}
	for path in changes.write:
		if not _is_restorable_path(path): return {"error": "%s is outside the project" % path}
		var sha := str(target[path].sha)
		if contents.has(sha): continue
		var bytes := content(target[path])
		if hash_of(bytes) != sha: return {"error": "the stored copy of %s is damaged" % path}
		contents[sha] = bytes
	for path in changes.remove:
		if not _is_restorable_path(path): return {"error": "%s is outside the project" % path}
	var settings_before := _read_settings()
	var failed: Array[String] = []
	var written: Array[String] = []
	var removed: Array[String] = []
	for path in changes.write:
		if _write(path, contents[str(target[path].sha)]): written.append(path)
		else: failed.append(path)
	for path in changes.remove:
		if DirAccess.remove_absolute(path) == OK: removed.append(path)
		else: failed.append(path)
	var restart := false
	if "res://project.godot" in written: restart = _apply_settings(settings_before, _read_settings())
	_refresh_editor(written, removed)
	return {"written": written, "removed": removed, "uncovered": changes.uncovered, "failed": failed, "restart": restart}


# The list of files comes from disk. Only accept what a checkpoint can contain.
static func _is_restorable_path(path: String) -> bool:
	if not path.begins_with("res://") or path != path.simplify_path() or path.begins_with(SELF + "/"): return false
	var directory := DirAccess.open("res://")
	var walked := "res://"
	for part in path.trim_prefix("res://").split("/"):
		if part.is_empty() or part.begins_with(".") or "\\" in part or ":" in part: return false
		walked = walked.path_join(part)
		if directory.is_link(walked): return false
	return true


static func _write(path: String, bytes: PackedByteArray) -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK: return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	var stored := file.store_buffer(bytes)
	file.close()
	return stored and FileAccess.get_file_as_bytes(path) == bytes


static func _read_settings() -> ConfigFile:
	var settings := ConfigFile.new()
	settings.load("res://project.godot")
	return settings


# {name: value} for every setting that differs, null for one that is gone.
static func setting_changes(before: ConfigFile, after: ConfigFile) -> Dictionary:
	var changes := {}
	for settings in [before, after]:
		for section in settings.get_sections():
			if section.is_empty(): continue
			for key in settings.get_section_keys(section):
				var value = after.get_value(section, key) if after.has_section_key(section, key) else null
				var previous = before.get_value(section, key) if before.has_section_key(section, key) else null
				if var_to_str(previous) != var_to_str(value): changes["%s/%s" % [section, key]] = value
	return changes


# The editor holds the project settings in memory and would write them back over
# the restored file. Returns true when some only apply after a restart.
static func _apply_settings(before: ConfigFile, after: ConfigFile) -> bool:
	var restart := false
	var changes := setting_changes(before, after)
	for name: String in changes:
		var value = changes[name]
		if value == null and ProjectSettings.property_can_revert(name): value = ProjectSettings.property_get_revert(name)
		ProjectSettings.set_setting(name, value)
		restart = restart or name.get_slice("/", 0) in ["autoload", "editor_plugins", "rendering", "display", "internationalization"]
	return restart


func _refresh_editor(written: Array[String], removed: Array[String]) -> void:
	# Resources already in memory keep their old content until they are replaced.
	for path in written:
		if not ResourceLoader.has_cached(path): continue
		var extension := path.get_extension()
		if extension == "gd":
			var script := load(path) as GDScript
			if script != null:
				script.source_code = FileAccess.get_file_as_string(path)
				script.reload(true)
		elif extension not in ["tscn", "scn"]: ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	EditorInterface.get_resource_filesystem().scan()
	var editor := EditorInterface.get_script_editor()
	if editor != null and editor.has_method("reload_open_files"): editor.call("reload_open_files")
	var unsaved := unsaved_scenes()
	for path in EditorInterface.get_open_scenes():
		if path in removed: continue
		if path in written or path in unsaved: EditorInterface.reload_scene_from_path(path)


# --- Storage --------------------------------------------------------------------

func files_of(point: Dictionary) -> Dictionary:
	if not _files_cache.has(point.id):
		var data = JSON.parse_string(FileAccess.get_file_as_string(_root.path_join("%s.json" % point.id)))
		if not data is Dictionary or not data.get("files") is Dictionary: return {}
		_files_cache[point.id] = data.files
	return _files_cache[point.id]


func _save_point(point: Dictionary, files: Dictionary) -> String:
	return _save_json("%s.json" % point.id, {"format": FORMAT, "files": files})


func _save_index() -> String:
	return _save_json("index.json", {"format": FORMAT, "points": points})


func _save_json(name: String, value: Dictionary) -> String:
	var error := DirAccess.make_dir_recursive_absolute(_root)
	if error != OK: return error_string(error)
	var path := _root.path_join(name)
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null: return error_string(FileAccess.get_open_error())
	var stored := file.store_string(JSON.stringify(value))
	file.close()
	if not stored: return "the disk is full"
	error = DirAccess.rename_absolute(path + ".tmp", path)
	return "" if error == OK else error_string(error)


func _load_index() -> void:
	points.clear()
	if not FileAccess.file_exists(_root.path_join("index.json")): return
	var data = JSON.parse_string(FileAccess.get_file_as_string(_root.path_join("index.json")))
	if not data is Dictionary or data.get("format") != FORMAT or not data.get("points") is Array: return
	for item in data.points:
		if item is Dictionary and item.has_all(["id", "time", "label", "kind", "files", "changed", "uncovered"]) and str(item.id).is_valid_filename(): points.append(item)


func _drop_old_points() -> void:
	var dropped: Array[Dictionary] = []
	# The guard makes one after each change: they must not push the others out.
	var for_lab := points.filter(func(point): return point.kind == "lab" and point.id != protected_id)
	for point in for_lab.slice(0, maxi(0, for_lab.size() - MAX_LAB_POINTS)):
		points.erase(point)
		dropped.append(point)
	while points.size() > MAX_POINTS: dropped.append(points.pop_at(1 if points[0].id == protected_id else 0))
	if dropped.is_empty(): return
	if not _save_index().is_empty(): return
	var used := {}
	for point in points:
		var files := files_of(point)
		# Without its list, nobody knows which packs the point still needs.
		if files.is_empty() and int(point.files) > 0: return
		for entry in files.values(): used[entry.get("pack", "")] = true
	for point in dropped: DirAccess.remove_absolute(_root.path_join("%s.json" % point.id))
	for name in DirAccess.get_files_at(_root):
		if name.get_extension() == "pack" and not used.has(name): DirAccess.remove_absolute(_root.path_join(name))
	var last: Dictionary = points.back()
	_files_cache = {last.id: files_of(last)}
