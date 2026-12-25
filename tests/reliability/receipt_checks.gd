@tool
extends RefCounted
# The receipt: a run or a picture counts for the files it was made with, and only
# for them.

const Checkpoints = preload("res://addons/dcc_mcp_godot/studio_checkpoints.gd")
const MOVER := """extends Node2D

var steps := 0


func _process(_delta: float) -> void:
	steps += 1
	position.x = steps
"""
const LEVEL := """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://mover.gd" id="1"]

[node name="Level" type="Node2D"]

[node name="Mover" type="Node2D" parent="."]
script = ExtResource("1")
"""

var t
var _asked := 0


func run(test) -> void:
	t = test
	t.StudioText.use_french(false)
	await t.files_ready()
	await _write("res://mover.gd", MOVER)
	await _write("res://level.tscn", LEVEL)
	await _write("res://other.tscn", LEVEL.replace("Level", "Other"))
	EditorInterface.get_resource_filesystem().scan()
	await t.files_ready()
	await _check_nothing()
	await _check_files()
	await _check_open_scene()
	await _check_failure()
	await _check_game()
	await _check_start()
	_check_comparison()
	t.done()


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	FileAccess.open(path, FileAccess.WRITE).store_string(text)
	await t.pause(0.05)


func _receipt() -> Dictionary:
	return await t.ask("work_receipt", {}, 20000)


func _play(params := {}) -> Dictionary:
	return await t.ask("lab_play", {"scene": "res://level.tscn", "seconds": 2, "games": 2, "events": []}.merged(params, true), 40000)


func _check_nothing() -> void:
	var value := await _receipt()
	t.check("without a run, the receipt says so", value.get("proof") == "none" and "no hidden game" in value.say[0] and "no picture" in value.say[1], value)
	t.check("it asks to admit it", "did not run the game" in str(value.get("tell_user")), value.get("tell_user"))
	t.check("the person sees it too", t._studio.entries.back().after == "This version was not played · no picture of the game", t._studio.entries.back().after)


func _check_files() -> void:
	await _play()
	var value := await _receipt()
	t.check("hidden games are on the receipt", value.get("proof") == "played" and value.played.games == 2 and value.played.seconds_played == 4.0 and value.played.scenes == ["res://level.tscn"], value)
	t.check("in one sentence", value.say[0] == "Played out of sight: 2 games of res://level.tscn, 4 s of play in all. Nothing broke.", value.say)
	t.check("and it says that nobody saw them", "Nobody has seen this version" in value.tell_user, value.tell_user)
	await t.pause(1.1)
	await _write("res://mover.gd", MOVER)
	await _write("res://NOTES.md", "notes")
	value = await _receipt()
	t.check("a file saved again without a change, or a note, changes nothing", value.get("proof") == "played", value)
	# Not through a tool: another program can write in the project.
	await _write("res://mover.gd", MOVER.replace("steps += 1", "steps += 2"))
	value = await _receipt()
	t.check("an old run does not count for a new version", value.get("proof") == "none" and value.played.changed_since == ["res://mover.gd"] and "res://mover.gd" in value.say[0], value)
	await _write("res://mover.gd", MOVER)
	await _write("res://more/new.json", "{}")
	value = await _receipt()
	t.check("a new file counts as a change", value.get("proof") == "none" and value.played.changed_since == ["res://more/new.json"], value)
	DirAccess.remove_absolute("res://more/new.json")
	value = await _receipt()
	t.check("the version that was played is recognised", value.get("proof") == "played", value)
	DirAccess.remove_absolute("res://other.tscn")
	value = await _receipt()
	t.check("a file taken away counts as a change", "res://other.tscn" in str(value.played.get("changed_since")), value)
	await _write("res://other.tscn", LEVEL.replace("Level", "Other"))


func _check_open_scene() -> void:
	EditorInterface.open_scene_from_path("res://level.tscn")
	await t.frames(10)
	await t.ask("add_node", {"type": "CollisionShape2D", "name": "Shape"})
	await t.ask("add_resource", {"node_path": "Shape", "property": "shape", "resource_type": "RectangleShape2D", "properties": {"size": [30, 40]}})
	await t.ask("add_node", {"type": "Sprite2D", "name": "Dot", "properties": {"texture": "res://dot.png"}})
	var value := await _receipt()
	t.check("a scene changed but not saved counts as a change", value.get("proof") == "none" and value.played.changed_since == ["res://level.tscn"], value)
	await _play()
	value = await _receipt()
	t.check("it can be played before it is saved", value.get("proof") == "played", value)
	await t.ask("save_scene")
	await t.frames(10)
	t.check("the scene is saved", "Dot" in FileAccess.get_file_as_string("res://level.tscn") and Checkpoints.unsaved_scenes().is_empty())
	value = await _receipt()
	t.check("saving it changes nothing", value.get("proof") == "played", value)
	await t.ask("update_property", {"node_path": "Dot", "property": "position", "value": [3, 4]})
	await t.ask("save_scene")
	value = await _receipt()
	t.check("changing it does", value.get("proof") == "none" and value.played.changed_since == ["res://level.tscn"], value)


func _check_failure() -> void:
	await _write("res://mover.gd", MOVER.replace("position.x = steps", "if name == \"Mover\" and steps > 20 and get_parent().name == \"Level\": get_node(\"Nobody\").show()"))
	await _play()
	await _play({"scene": "res://other.tscn", "games": 1})
	var value := await _receipt()
	var caught: Array = value.played.get("caught", [])
	t.check("a good run does not hide a bad one", value.played.get("games") == 3 and value.played.failed == 2 and caught.size() == 1 and caught[0].file == "res://mover.gd" and caught[0].line == 8, value)
	t.check("the sentence says what broke", "2 failed: " in value.say[0] and "(res://mover.gd:8)" in value.say[0], value.say)
	t.check("so does the panel", t._studio.entries.back().after.begins_with("Hidden games that fail: 2 of 3"), t._studio.entries.back().after)
	await _write("res://more/new.json", "{}")
	await _play({"allow_errors": true})
	value = await _receipt()
	t.check("a run that ignores the errors says so", value.played.get("failed") == 0 and value.say[0].ends_with("Script errors were ignored."), value)
	await t.ask("check_project", {"areas": ["code"]}, 40000)
	value = await _receipt()
	t.check("the checks of this version are listed", value.get("checks", []).size() == 1 and value.checks[0].check == "code", value.get("checks"))
	await _write("res://mover.gd", MOVER)
	value = await _receipt()
	t.check("and forgotten with the next one", not value.has("checks") and value.proof == "none", value)


# The game of this test has no window, so the pictures are announced by hand.
func _picture(result: Dictionary) -> void:
	_asked += 1
	var id := "picture-%d" % _asked
	t._runtime_requests[id] = {"action": "capture_frames" if result.has("paths") else "get_game_screenshot", "session_id": t._debugger.active_session_id()}
	t._handle_runtime_response({"id": id, "result": result})


func _check_game() -> void:
	t.check("the game starts", await t._start_game())
	var value := await _receipt()
	t.check("a game without a picture was not looked at", value.proof == "none" and "no picture of this version" in value.say[1] and value.pictures.game_ran_s > 0 and "you did not look" in value.tell_user, value)
	await _write("res://shots/one.png", "not an image")
	_picture({"path": "res://shots/one.png"})
	value = await _receipt()
	t.check("a picture of the running game is on the receipt", value.proof == "pictured" and value.pictures.count == 1 and value.pictures.last == "res://shots/one.png" and not value.pictures.has("one_color"), value)
	t.check("it asks what the picture shows", "If you did not open it" in value.tell_user, value.tell_user)
	_picture({"paths": ["res://.dcc-mcp/a_000.png", "res://.dcc-mcp/a_001.png"], "frames": [{}, {"one_color": true}]})
	await t.ask("execute_game_script", {"node_path": ".", "method": "complain"})
	await t.pause(0.4)
	value = await _receipt()
	t.check("an empty screen is told", value.pictures.count == 3 and value.pictures.get("one_color") == true and "single color" in value.say[1], value)
	t.check("so are the errors of the game", value.pictures.errors == 1 and "logged 1 error: soft failure (res://main.gd:7)" in value.say[1], value)
	await _write("res://hero.gd", "class_name Hero\nextends Node2D\n\nfunc hit() -> Hero:\n\treturn null\n")
	_picture({"path": "res://.dcc-mcp/game.png"})
	value = await _receipt()
	t.check("a game started before the change does not show it", value.proof == "none" and value.pictures.changed_since == ["res://hero.gd"], value)
	await t.ask("stop_scene")
	await t.pause(0.8)
	t.check("the game starts again", await t._start_game())
	_picture({"path": "res://.dcc-mcp/game.png"})
	await t.ask("lab_play", {"scene": "res://level.tscn", "seconds": 1, "games": 1, "events": []}, 40000)
	value = await _receipt()
	t.check("the new version was played and looked at", value.proof == "played_and_pictured" and value.pictures.count == 1 and value.pictures.errors == 0, value)
	t.check("the panel sums it up", t._studio.entries.back().after == "Hidden games: 1 · pictures of the game: 1", t._studio.entries.back().after)
	await t.ask("stop_scene")
	await t.pause(0.3)


# It may have read the older content: nobody can tell.
func _check_start() -> void:
	await _write("res://mover.gd", MOVER + "# late\n")
	var now := int(Time.get_unix_time_from_system())
	var receipt = t._studio.receipt
	t.check("a file written while the game starts is not trusted", not receipt._read_files({}, now - 5).has("res://mover.gd") and receipt._read_files({}, now + 1).has("res://mover.gd"))


func _check_comparison() -> void:
	var Today = load("res://addons/dcc_mcp_godot/work_receipt.gd").Today
	var before := "[gd_scene load_steps=3 format=3 uid=\"uid://a\"]\n\n[ext_resource type=\"Script\" uid=\"uid://x\" path=\"res://a.gd\" id=\"1_abc\"]\n[ext_resource type=\"Script\" path=\"res://b.gd\" id=\"2_def\"]\n\n[sub_resource type=\"Box\" id=\"Box_1\"]\n\n[node name=\"A\" type=\"Node\" unique_id=12]\nscript = ExtResource(\"1_abc\")\nshape = SubResource(\"Box_1\")\n"
	var renamed := "[gd_scene format=3]\n\n[ext_resource type=\"Script\" path=\"res://b.gd\" id=\"1_zzz\"]\n[ext_resource type=\"Script\" path=\"res://a.gd\" id=\"2_yyy\"]\n\n[sub_resource type=\"Box\" id=\"Box_9\"]\n\n[node name=\"A\" type=\"Node\" unique_id=99]\nscript = ExtResource(\"2_yyy\")\nshape = SubResource(\"Box_9\")\n"
	var same := func(text: String) -> bool: return Today.without_ids(before.to_utf8_buffer()) == Today.without_ids(text.to_utf8_buffer())
	t.check("other identifiers are the same scene", same.call(renamed))
	t.check("another script is not", not same.call(renamed.replace("2_yyy\")", "1_zzz\")")) and not same.call(renamed.replace("name=\"A\"", "name=\"B\"")))
	var Peer = load("res://addons/dcc_mcp_godot/runtime_peer.gd")
	var pixels := PackedByteArray()
	for index in 30: pixels.append_array([7, 8, 9])
	var dotted := pixels.duplicate()
	dotted[46] = 200
	t.check("a picture of one color is recognised", Peer._is_one_color(pixels, 3) and not Peer._is_one_color(dotted, 3))
