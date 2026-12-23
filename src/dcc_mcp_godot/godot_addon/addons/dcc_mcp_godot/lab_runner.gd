@tool
extends RefCounted
# Plays games out of sight: starts Godot without a window, a few at a time, and
# collects what lab_player.gd wrote. Each game gets an empty user:// folder, so
# the saves of the person are neither read nor touched.

const PLAYER := "res://addons/dcc_mcp_godot/lab_player.gd"
const FPS := 60
# The folders Godot derives user:// from.
const USER_FOLDERS := {
	"Windows": ["APPDATA", "LOCALAPPDATA"],
	"Linux": ["XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"],
}
const STARTUP_MS := 25000
const MAX_LOG_LINES := 12


class Run extends RefCounted:
	signal finished
	var job := {}
	var folder := ""
	var pid := -1
	var started_ms := 0
	var result := {}


	func end(value: Dictionary) -> void:
		result = value
		finished.emit()


var count := 0
var slots := clampi(floori(OS.get_processor_count() / 3.0), 1, 4)
var _root := ""
var _waiting: Array[Run] = []
var _active: Array[Run] = []


static func is_supported() -> bool:
	return USER_FOLDERS.has(OS.get_name())


# Play every job and return the results in the same order. When `enough` accepts
# a result, the games after it are stopped and their status is "cancelled".
func play(jobs: Array, enough := Callable()) -> Array:
	var runs: Array[Run] = []
	for job in jobs:
		var run := Run.new()
		# The same game may be played twice at once, each with its own files.
		run.job = job.duplicate()
		runs.append(run)
		_waiting.append(run)
	_start_waiting()
	var results := []
	for run in runs:
		if run.result.is_empty(): await run.finished
		results.append(run.result)
		if enough.is_valid() and run.result.status != "cancelled" and enough.call(run.result): _cancel(runs)
	return results


func cancel_all() -> void:
	_cancel(_waiting + _active)


func shutdown() -> void:
	cancel_all()
	if not _root.is_empty(): _remove(_root)


func process() -> void:
	for run in _active.duplicate():
		var elapsed: int = Time.get_ticks_msec() - run.started_ms
		if OS.is_process_running(run.pid):
			# Half the speed of a real game is already far too slow: it is stuck.
			if elapsed < STARTUP_MS + int(run.job.frames) * 2000.0 / FPS: continue
			OS.kill(run.pid)
			_close(run, {"status": "failed", "failure": {"kind": "frozen", "message": "The game stopped responding"}})
		else: _close(run, _read(run))
	_start_waiting()


func _start_waiting() -> void:
	while not _waiting.is_empty() and _active.size() < slots:
		var run: Run = _waiting.pop_front()
		if not _launch(run):
			run.end({"status": "error", "failure": {"kind": "lab", "message": "A hidden game could not be started"}})


func _launch(run: Run) -> bool:
	run.folder = new_folder()
	if run.folder.is_empty(): return false
	run.job.out = run.folder.path_join("result.bin")
	var path := run.folder.path_join("job.bin")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return false
	file.store_var(run.job)
	file.close()
	var arguments := [
		"--headless", "--path", ProjectSettings.globalize_path("res://").trim_suffix("/"),
		"--fixed-fps", str(FPS), "--log-file", run.folder.path_join("godot.log"),
		"--script", PLAYER, "--", "--dcc-lab=" + path,
	]
	# A child inherits the environment. Nothing else runs between these lines.
	var saved := {}
	for name in USER_FOLDERS[OS.get_name()]:
		saved[name] = OS.get_environment(name) if OS.has_environment(name) else null
		OS.set_environment(name, run.folder)
	run.pid = OS.create_process(OS.get_executable_path(), arguments)
	for name in saved:
		if saved[name] == null: OS.unset_environment(name)
		else: OS.set_environment(name, saved[name])
	if run.pid <= 0: return false
	count += 1
	run.started_ms = Time.get_ticks_msec()
	_active.append(run)
	return true


func _read(run: Run) -> Dictionary:
	if FileAccess.file_exists(run.job.out):
		var result = FileAccess.open(run.job.out, FileAccess.READ).get_var()
		if result is Dictionary and result.has("status"): return result
	var lines := FileAccess.get_file_as_string(run.folder.path_join("godot.log")).strip_edges().split("\n")
	return {"status": "failed", "failure": {"kind": "crash", "message": "The game crashed (exit code %d)" % OS.get_process_exit_code(run.pid), "log": "\n".join(lines.slice(-MAX_LOG_LINES))}}


func _close(run: Run, result: Dictionary) -> void:
	_active.erase(run)
	_remove(run.folder)
	run.end(result)


func _cancel(runs: Array) -> void:
	for run in runs.duplicate():
		if not run.result.is_empty(): continue
		_waiting.erase(run)
		if run in _active:
			OS.kill(run.pid)
			_close(run, {"status": "cancelled"})
		else: run.end({"status": "cancelled"})


# --- Files ----------------------------------------------------------------------

func new_folder() -> String:
	if _root.is_empty():
		var parent: String = OS.call("get_temp_dir") if OS.has_method("get_temp_dir") else OS.get_cache_dir()
		_root = parent.path_join("dcc_mcp_godot_lab").path_join("%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var folder := _root.path_join(str(Time.get_ticks_usec()))
	return folder if DirAccess.make_dir_recursive_absolute(folder) == OK else ""


# A pack that gives these files another content, or hides them when it is null.
func make_pack(folder: String, contents: Dictionary) -> String:
	var path := folder.path_join("version.pck")
	var packer := PCKPacker.new()
	if packer.pck_start(path) != OK: return ""
	for name: String in contents:
		var error := OK
		if contents[name] == null:
			if packer.has_method("add_file_removal"): error = packer.call("add_file_removal", name)
		else:
			var copy := folder.path_join(name.md5_text())
			var file := FileAccess.open(copy, FileAccess.WRITE)
			if file == null or not file.store_buffer(contents[name]): return ""
			file.close()
			error = packer.add_file(name, copy)
		if error != OK: return ""
	return path if packer.flush() == OK else ""


func remove_folder(folder: String) -> void:
	if not _root.is_empty() and folder.begins_with(_root + "/"): _remove(folder)


# Only ever called on folders made above.
func _remove(folder: String) -> void:
	var directory := DirAccess.open(folder)
	if directory == null: return
	directory.include_hidden = true
	for name in directory.get_files(): directory.remove(name)
	for name in directory.get_directories():
		if directory.is_link(name): directory.remove(name)
		else: _remove(folder.path_join(name))
	DirAccess.remove_absolute(folder)
