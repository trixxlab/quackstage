@tool
extends RefCounted
# Director Studio, driven through the real plugin: approvals, Stop, checkpoints.

const Studio = preload("res://addons/dcc_mcp_godot/studio.gd")
const Safety = preload("res://addons/dcc_mcp_godot/studio_safety.gd")
const Checkpoints = preload("res://addons/dcc_mcp_godot/studio_checkpoints.gd")

var t
var studio
var notices: Array[String] = []
var plans: Array[Dictionary] = []


func run(plugin) -> void:
	t = plugin
	studio = t._studio
	studio.notice.connect(func(text, _is_error): notices.append(text))
	studio.restore_prepared.connect(func(point, plan): plans.append({"point": point, "plan": plan}))
	# The editor opens the main scene by itself when it has finished loading.
	var deadline := Time.get_ticks_msec() + 10000
	while "res://main.tscn" not in EditorInterface.get_open_scenes() and Time.get_ticks_msec() < deadline: await t.frames(5)
	await settle()
	EditorInterface.open_scene_from_path("res://edit.tscn")
	await t.frames(10)
	await _check_defaults()
	await _check_approvals()
	await _check_late_answers()
	await _check_stop()
	await _check_disconnection()
	await _check_checkpoints()
	await _check_refused_restores()
	await _check_old_points()
	t.done()


func add(name: String) -> void:
	await t.ask("add_node", {"type": "Node2D", "name": name})


func code_of(id: String) -> int:
	return int(t._replies.get(id, {}).get("error", {}).get("code", 0))


func _check_defaults() -> void:
	t.check("an unattended editor never asks", studio.mode == "free" and not studio.checkpoints_enabled)
	await add("Plain")
	var gone: Dictionary = await t.ask("delete_node", {"node_path": "Plain"})
	t.check("free mode runs a deletion at once", not gone.has("__error__") and t.node("Plain") == null, gone)
	t.check("no checkpoint is made when they are off", not DirAccess.dir_exists_absolute(Checkpoints.ROOT))
	t.check("a deletion inside a batch is risky", Safety.level("capability.batch_execute", {"commands": [{"command": "add_node"}, {"command": "delete_node"}]}) == "risky")
	t.check("a harmless batch is a normal change", Safety.level("capability.batch_execute", {"commands": [{"command": "add_node"}]}) == "write")
	t.check("an unknown request is risky", Safety.level("capability.format_disk", {}) == "risky")


func _check_approvals() -> void:
	studio.mode = "careful"
	await add("Enemy")
	t.check("careful mode does not ask for a normal change", t.node("Enemy") != null and studio.waiting.is_empty())
	var id: String = t.post("delete_node", {"node_path": "Enemy"})
	await t.frames(5)
	t.check("a deletion waits for the user", studio.waiting.size() == 1 and t.node("Enemy") != null and not t._replies.has(id))
	t.check("reads go on meanwhile", not (await t.ask("get_scene_tree")).has("__error__"))
	studio.refuse(studio.waiting[0])
	t.check("a refusal changes nothing and says so", code_of(id) == Studio.REFUSED_BY_USER and t.node("Enemy") != null and studio.waiting.is_empty(), t._replies.get(id))
	id = t.post("delete_node", {"node_path": "Enemy"})
	studio.allow(studio.waiting[0])
	var result: Dictionary = await t.reply(id)
	t.check("an approval runs the action", not result.has("__error__") and t.node("Enemy") == null, result)
	await add("First")
	await add("Second")
	id = t.post("delete_node", {"node_path": "First"})
	studio.allow(studio.waiting[0], true)
	await t.ask("delete_node", {"node_path": "Second"})
	t.check("always allow covers the next call of the tool", t.node("First") == null and t.node("Second") == null and studio.waiting.is_empty())
	id = t.post("batch_execute", {"commands": [{"command": "add_node", "params": {"name": "Batched"}}, {"command": "delete_node", "params": {"node_path": "Batched"}}]})
	t.check("it does not cover the same action in a batch", studio.waiting.size() == 1)
	studio.refuse(studio.waiting[0])
	id = t.post("execute_editor_script", {"path": "res://tool.gd", "method": "run"})
	t.check("the code to approve is shown in full", "OS.get_name()" in studio.full_request(studio.waiting[0]), studio.full_request(studio.waiting[0]))
	studio.allow(studio.waiting[0], true)
	t.post("execute_editor_script", {"path": "res://tool.gd", "method": "run"})
	t.check("code is asked for every time", studio.waiting.size() == 1)
	studio.refuse(studio.waiting[0])
	studio.mode = "strict"
	id = t.post("update_property", {"node_path": ".", "property": "process_priority", "value": 3})
	t.check("strict mode asks for a normal change", studio.waiting.size() == 1 and t.node(".").process_priority == 0)
	studio.allow(studio.waiting[0])
	await t.reply(id)
	var entry: Dictionary = studio.entries.back()
	t.check("the feed shows before and after", entry.before == "0" and entry.after == "3" and entry.status == "ok", entry)
	studio.mode = "careful"
	studio._always.clear()


func _check_late_answers() -> void:
	await add("Late")
	var request := {"node_path": "Late"}
	var id: String = t.post("delete_node", request)
	studio.waiting[0].deadline_ms = 0
	await t.frames(3)
	t.check("no answer in time is reported to the AI", code_of(id) == Studio.WAITING_FOR_USER and t.node("Late") != null, t._replies.get(id))
	studio.allow(studio.waiting[0])
	await t.frames(3)
	t.check("a late approval does not act on its own", t.node("Late") != null and studio.waiting.is_empty())
	await t.ask("delete_node", request)
	t.check("the same request then passes", t.node("Late") == null)
	await add("Late")
	t.post("delete_node", request)
	t.check("a late approval counts once", studio.waiting.size() == 1 and t.node("Late") != null)
	studio.refuse(studio.waiting[0])


func _check_stop() -> void:
	var id: String = t.post("delete_node", {"node_path": "Late"})
	studio.stop()
	t.check("Stop refuses what was waiting", code_of(id) == Studio.STOPPED_BY_USER and studio.waiting.is_empty())
	id = t.post("get_scene_tree")
	t.check("Stop refuses reads too", code_of(id) == Studio.STOPPED_BY_USER)
	t.check("the adapter can still see the editor", (await t.ask("context.snapshot")).has("version"))
	studio.resume()
	t.check("the AI can work again after Resume", not (await t.ask("get_scene_tree")).has("__error__") and t.node("Late") != null)


func _check_disconnection() -> void:
	t.post("delete_node", {"node_path": "Late"})
	var entry: Dictionary = studio.waiting[0]
	studio.connection_lost()
	studio.allow(entry)
	await t.frames(3)
	t.check("a lost connection cancels what was waiting", studio.waiting.is_empty() and entry.status == "lost" and t.node("Late") != null)


# --- Checkpoints ----------------------------------------------------------------

func project_state() -> Dictionary:
	var state := {}
	_hash_files("res://", state)
	return state


func _hash_files(path: String, state: Dictionary) -> void:
	for name in DirAccess.get_directories_at(path):
		if not name.begins_with("."): _hash_files(path.path_join(name), state)
	for name in DirAccess.get_files_at(path): state[path.path_join(name)] = FileAccess.get_sha256(path.path_join(name))


func difference(left: Dictionary, right: Dictionary) -> Array:
	return (left.keys() + right.keys()).filter(func(path): return left.get(path) != right.get(path))


func settle() -> void:
	var deadline := Time.get_ticks_msec() + 15000
	await t.frames(3)
	while (studio.checkpoints.busy or studio.is_restoring() or EditorInterface.get_resource_filesystem().is_scanning()) and Time.get_ticks_msec() < deadline: await t.frames(2)


func go_back(point: Dictionary) -> void:
	plans.clear()
	studio.prepare_restore(point)
	await settle()
	if not plans.is_empty(): studio.confirm_restore(point)
	await settle()
	await t.frames(10)


func _check_checkpoints() -> void:
	studio.mode = "free"
	EditorInterface.save_scene()
	# A scene with changes that are only in the editor.
	EditorInterface.open_scene_from_path("res://base.tscn")
	await t.frames(5)
	await t.ask("add_node", {"type": "Marker2D", "name": "Unsaved"})
	var uid := ResourceLoader.get_resource_uid("res://base.tscn")
	await settle()
	var before := project_state()
	studio.checkpoints_enabled = true
	studio._arrived = false
	var made: Dictionary = await t.ask("create_script", {"path": "res://new/made.gd", "source": "extends Node\n"})
	await settle()
	var points: Array = studio.checkpoints.points
	t.check("a checkpoint precedes the first change", points.size() == 1 and FileAccess.file_exists("res://new/made.gd"), [points, made])
	t.check("the checkpoint does not contain that change", not studio.checkpoints.files_of(points[0]).has("res://new/made.gd"))
	await t.ask("edit_script", {"path": "res://hero.gd", "source": "class_name Hero\nextends Node2D\n\n\nfunc hit() -> int:\n\treturn 7\n"})
	t.check("one checkpoint covers a burst of changes", points.size() == 1)
	var entry: Dictionary = studio.entries.back()
	t.check("the feed counts the lines of a file", entry.before.begins_with("6 ") and entry.after.begins_with("7 "), entry)
	await t.ask("set_project_setting", {"key": "application/config/name", "value": "Changed"})
	t.check("a risky change gets a checkpoint of its own", points.size() == 2, points)
	DirAccess.remove_absolute("res://dot.png")
	await t.ask("delete_scene", {"path": "res://inherited.tscn"})
	await t.ask("delete_node", {"node_path": "Unsaved"})
	await t.ask("save_scene")
	await settle()
	var changed := project_state()
	t.check("the project really changed", difference(before, changed).size() >= 5, difference(before, changed))

	var first: Dictionary = points[0]
	await go_back(first)
	var restored := project_state()
	var expected := before.duplicate()
	expected["res://base.tscn"] = restored.get("res://base.tscn")
	t.check("the plan lists what changes before anything does", plans.size() == 1 and "res://hero.gd" in plans[0].plan.write and "res://new/made.gd" in plans[0].plan.remove, plans)
	t.check("every file is back, byte for byte", difference(expected, restored).is_empty(), [difference(expected, restored), notices.back()])
	var scene := FileAccess.get_file_as_string("res://base.tscn")
	t.check("unsaved work of the open scene is back", "Unsaved" in scene and t.node("Unsaved") != null, scene)
	t.check("the scene keeps its identifier", ResourceUID.id_to_text(uid) in scene.get_slice("\n", 0) and ResourceLoader.get_resource_uid("res://base.tscn") == uid, scene.get_slice("\n", 0))
	t.check("project settings are back in the editor too", ProjectSettings.get_setting("application/config/name") == "Reliability")
	t.check("loaded scripts are back", load("res://hero.gd").new().hit() is Node2D)

	var forward: Dictionary = points.back()
	t.check("the present was saved before going back", forward.id != first.id and studio.checkpoints.files_of(forward).has("res://new/made.gd"), points)
	await go_back(forward)
	t.check("going forward again works", difference(changed, project_state()).is_empty(), difference(changed, project_state()))
	var count: int = points.size()
	studio.save_checkpoint()
	await settle()
	studio.save_checkpoint()
	await settle()
	t.check("nothing new means no new checkpoint", points.size() <= count + 1, points)
	var reopened := Checkpoints.new()
	t.check("checkpoints survive a restart", reopened.points.size() == points.size() and reopened.files_of(reopened.points[0]).size() == int(first.files))


func _check_refused_restores() -> void:
	var points: Array = studio.checkpoints.points
	FileAccess.open("res://notes.txt", FileAccess.WRITE).store_string("one")
	studio.save_checkpoint()
	await settle()
	var point: Dictionary = points.back()
	FileAccess.open("res://notes.txt", FileAccess.WRITE).store_string("twenty")
	FileAccess.open("res://hero.gd", FileAccess.WRITE).store_string("extends Node\n")
	var entry: Dictionary = studio.checkpoints.files_of(point)["res://notes.txt"]
	var pack := FileAccess.open(Checkpoints.ROOT.path_join(entry.pack), FileAccess.READ_WRITE)
	pack.seek(int(entry.offset))
	pack.store_string("?")
	pack.close()
	var before := project_state()
	await go_back(point)
	t.check("a damaged checkpoint restores nothing", difference(before, project_state()).is_empty() and "notes.txt" in notices.back(), notices.back())
	for path in ["res://../outside.txt", "res://.godot/x", "res://addons/dcc_mcp_godot/plugin.gd", "C:/x", "/etc/x", "res://a\\..\\b"]:
		t.check("a forged path is refused: " + path, not Checkpoints._is_restorable_path(path))


func _check_old_points() -> void:
	var store := Checkpoints.new("res://.godot/dcc_mcp_godot/other")
	var dropped_pack := ""
	for index in Checkpoints.MAX_POINTS + 3:
		FileAccess.open("res://notes.txt", FileAccess.WRITE).store_string("version %d" % index)
		if index == 3: dropped_pack = store.points[2].id + ".pack"
		if index == 5: store.protected_id = store.points[0].id
		store.begin("n%d" % index)
		while store.busy:
			await t.get_tree().process_frame
			store.process()
	t.check("old checkpoints are dropped, except the one in use", store.points.size() == Checkpoints.MAX_POINTS and store.points[0].label == "n0" and store.points[1].label == "n4", store.points.map(func(point): return point.label))
	var packs := DirAccess.get_files_at("res://.godot/dcc_mcp_godot/other").size() - 1 - store.points.size()
	t.check("their contents are dropped with them", not dropped_pack.is_empty() and not FileAccess.file_exists("res://.godot/dcc_mcp_godot/other/" + dropped_pack) and packs == store.points.size(), [dropped_pack, packs])
	for index in Checkpoints.MAX_LAB_POINTS + 2:
		FileAccess.open("res://notes.txt", FileAccess.WRITE).store_string("lab %d" % index)
		store.begin("lab", "lab")
		while store.busy:
			await t.get_tree().process_frame
			store.process()
	var for_lab := store.points.filter(func(point): return point.kind == "lab").size()
	t.check("those of the Labo do not push the others out", for_lab == Checkpoints.MAX_LAB_POINTS and store.points.size() == Checkpoints.MAX_POINTS and store.points[0].label == "n0", [for_lab, store.points.size()])
	var intact := store.points.filter(func(point): return point.kind != "lab").all(func(point): return store.content(store.files_of(point)["res://notes.txt"]).get_string_from_utf8() == "version " + point.label.trim_prefix("n"))
	t.check("every remaining checkpoint still has its contents", intact)
	store.shutdown()
