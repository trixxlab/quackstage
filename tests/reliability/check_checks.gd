@tool
extends RefCounted
# The checks, on a small project where everything that can be wrong is wrong.

const SOUND_SCRIPT := """extends Node2D

@onready var body := $Body
@onready var label := $Lable
var maybe = get_node_or_null("Ghost")


func _ready() -> void:
	# $Comment and "res://comment.png" are not code.
	add_to_group("heroes")
	print(100 %3, " %s" % name)


func _process(_delta: float) -> void:
	if Input.is_action_pressed("jupm"): $AnimationPlayer.play("wolk")
	for enemy in get_tree().get_nodes_in_group("heros"): enemy.hide()
	if ResourceLoader.exists("res://optional.png"): load("res://optional.png")


func _on_body_ready() -> void:
	load("res://gone.png")
	load("res://Hero.gd")
	load("res://level_%d.tscn" % 3)
	FileAccess.open("res://save.txt", FileAccess.WRITE)
	DirAccess.open("res://levels")
"""
const SCENE := """[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://check_hero.gd" id="1"]

[sub_resource type="Animation" id="a"]
resource_name = "walk"
length = 1.0
tracks/0/type = "value"
tracks/0/imported = false
tracks/0/enabled = true
tracks/0/path = NodePath("Body:position")
tracks/0/interp = 1
tracks/0/loop_wrap = true
tracks/0/keys = {
"times": PackedFloat32Array(0, 0.5, 1),
"transitions": PackedFloat32Array(1, 1, 1),
"update": 0,
"values": [Vector2(0, 0), Vector2(0, 10), Vector2(0, 0)]
}

[sub_resource type="Animation" id="b"]
resource_name = "spin"
length = 1.0
loop_mode = 1
tracks/0/type = "value"
tracks/0/imported = false
tracks/0/enabled = true
tracks/0/path = NodePath("Body:rotation")
tracks/0/interp = 1
tracks/0/loop_wrap = true
tracks/0/keys = {
"times": PackedFloat32Array(0, 0.5, 1),
"transitions": PackedFloat32Array(1, 1, 1),
"update": 0,
"values": [0.0, 0.5, 1.0]
}
tracks/1/type = "value"
tracks/1/imported = false
tracks/1/enabled = true
tracks/1/path = NodePath("Boddy:position")
tracks/1/interp = 1
tracks/1/loop_wrap = true
tracks/1/keys = {
"times": PackedFloat32Array(0),
"transitions": PackedFloat32Array(1),
"update": 0,
"values": [Vector2(0, 0)]
}

[sub_resource type="AnimationLibrary" id="l"]
_data = {
"spin": SubResource("b"),
"walk": SubResource("a")
}

[node name="Hero" type="Node2D"]
script = ExtResource("1")

[node name="Body" type="Node2D" parent="."]

[node name="Label" type="Label" parent="."]

[node name="AnimationPlayer" type="AnimationPlayer" parent="."]
libraries = {
"": SubResource("l")
}

[connection signal="ready" from="Body" to="." method="_on_body_ready"]
[connection signal="draw" from="Body" to="." method="_on_body_drawn"]
"""

var t
var lab


func run(test) -> void:
	t = test
	lab = t._studio.lab
	await t.files_ready()
	await _check_code()
	await _check_release()
	await _check_models()
	t.done()


# --- Models ---------------------------------------------------------------------

# A ball far from its pivot, with a hole and a crumb, and far too detailed.
func _bad_ball(offset: Vector3) -> Node3D:
	var ball := SphereMesh.new()
	ball.radial_segments = 180
	ball.rings = 90
	var arrays := ball.get_mesh_arrays()
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var kept := PackedInt32Array()
	for at in range(0, corners.size(), 3):
		if points[corners[at]].distance_to(Vector3(0.5, 0, 0)) > 0.06: kept.append_array(corners.slice(at, at + 3))
	var first := points.size()
	for corner in [Vector3.ZERO, Vector3(0.001, 0, 0), Vector3(0, 0.001, 0)]:
		points.append(corner + Vector3(0, 0.6, 0))
		arrays[Mesh.ARRAY_NORMAL].append(Vector3.BACK)
		arrays[Mesh.ARRAY_TEX_UV].append(Vector2.ZERO)
		arrays[Mesh.ARRAY_TANGENT].append_array([1.0, 0.0, 0.0, 1.0])
	kept.append_array([first, first + 1, first + 2])
	arrays[Mesh.ARRAY_INDEX] = kept
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.name = "Ball"
	node.mesh = mesh
	node.position = offset
	var root := Node3D.new()
	root.add_child(node)
	node.owner = root
	return root


# What an AI model often is: bits glued inside it, so that some edges carry four faces.
func _knotted_ball() -> Node3D:
	var root := _bad_ball(Vector3.ZERO)
	var ball: MeshInstance3D = root.get_child(0)
	var fine := SphereMesh.new()
	fine.radial_segments = 120
	fine.rings = 60
	var arrays := fine.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var all := PackedVector3Array()
	for at in range(0, corners.size(), 3):
		var a := points[corners[at]]
		var b := points[corners[at + 1]]
		var c := points[corners[at + 2]]
		all.append_array([a, b, c])
		if at % 210 == 0 and not (a.is_equal_approx(b) or b.is_equal_approx(c) or a.is_equal_approx(c)):
			var tip := (a + b + c) / 3.0 * 0.98
			var end := (a + b) / 2.0 * 0.98
			all.append_array([a, b, tip, b, a, end, a, tip, end, tip, b, end])
	arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = all
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(Array(all).map(func(point): return point.normalized()))
	ball.mesh = ArrayMesh.new()
	ball.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return root


func _save_model(root: Node3D, path: String) -> void:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	document.append_from_scene(root, state)
	document.write_to_filesystem(state, path)
	root.free()


func _check_models() -> void:
	_save_model(_bad_ball(Vector3(3, 0, 0)), "res://rock.glb")
	EditorInterface.get_resource_filesystem().scan()
	await t.files_ready()
	var result: Dictionary = await t.ask("check_project", {"areas": ["models"], "budget": {"triangles": 5000}}, 60000)
	var rock := "res://rock.glb"
	t.check("a model over the budget is found", _has("many_triangles", rock, "5000"), result)
	t.check("its hole, its crumb and its far pivot are found", _has("holes", rock, "1") and _has("crumbs", rock, "1") and _has("far_pivot", rock, "2.50"), lab.job.get("findings"))
	t.check("each model is measured", result.get("models_checked") == 1 and result.models_ready == 0 and absf(result.models[0].size_m[2] - 1.0) < 0.01, result.get("models"))
	if lab.Checkup.Repair.find_blender().is_empty():
		print("SKIP|no Blender here: the repair was not checked")
		return
	var bytes := FileAccess.get_file_as_bytes(rock)
	result = await t.ask("repair_model", {"path": rock, "triangles": 5000, "collision": "convex", "height": 2, "wait_s": 45}, 60000)
	t.check("a hidden Blender mends the model", result.get("verdict") == "repaired" and result.still_wrong.is_empty(), result)
	if result.get("verdict") != "repaired": return
	t.check("the budget and the height are respected", result.after.triangles <= 5100 and absf(result.after.size_m[1] - 2.0) < 0.02 and result.after.holes == 0, result.after)
	t.check("the shape is kept", result.report.shape_shift_percent.largest <= 1.5, result.report)
	t.check("the project is left alone", FileAccess.get_file_as_bytes(rock) == bytes, "")
	t.check("two pictures show the change", FileAccess.file_exists(result.pictures.before) and FileAccess.file_exists(result.pictures.after), result.pictures)
	var kept: Dictionary = await t.ask("repair_model", {"job": result.job, "save_as": "res://models/rock_light.glb"}, 30000)
	await t.files_ready()
	await t.pause(1.0)
	var scene = load("res://models/rock_light.glb") if ResourceLoader.exists("res://models/rock_light.glb") else null
	var root: Node = scene.instantiate() if scene != null else null
	t.check("the model can be kept in the project, with its collision", kept.get("saved") == "res://models/rock_light.glb" and root != null and not root.find_children("*", "CollisionShape3D", true, false).is_empty(), kept)
	if root != null: root.free()
	_save_model(_knotted_ball(), "res://knots.glb")
	result = await t.ask("repair_model", {"path": "res://knots.glb", "triangles": 3000, "wait_s": 45}, 60000)
	t.check("a lighter shape has no new hole and no new crumb", result.get("verdict") == "repaired" and result.before.holes == 0 and result.after.holes == 0 and result.after.crumbs == 0 and result.after.triangles <= 3000, [result.get("before"), result.get("after"), result])




func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	FileAccess.open(path, FileAccess.WRITE).store_string(text)
	await t.pause(0.05)


# The findings of one check, as "line values".
func _found(id: String) -> Array:
	return lab.job.findings.filter(func(item): return item.id == id)


func _has(id: String, file: String, value := "", level := "") -> bool:
	return _found(id).any(func(item): return item.file == file and (value.is_empty() or value in str(item.values)) and (level.is_empty() or item.level == level))


# --- Code -----------------------------------------------------------------------

func _check_code() -> void:
	await _write("res://levels/first.tscn", "[gd_scene format=3]\n\n[node name=\"First\" type=\"Node\"]\n")
	await _write("res://words/fr.txt", "bonjour")
	await _write("res://check_words.gd", "extends Node\n\nfunc _ready() -> void:\n\tDirAccess.open(\"res://words\")\n")
	await _write("res://check_hero.gd", SOUND_SCRIPT)
	await _write("res://check.tscn", SCENE)
	var result: Dictionary = await t.ask("check_project", {"areas": ["code", "animations"]}, 40000)
	t.check("the project is read out of sight", result.get("status") == "done" and result.verdict == "findings", result)
	if result.get("status") != "done": return
	var script := "res://check_hero.gd"
	t.check("a missing file is found, with its line", _has("missing_file", script, "gone.png", "error") and _found("missing_file")[0].line == 21 and _found("missing_file").size() == 1, _found("missing_file"))
	t.check("a wrong capital is found on Windows too", _has("wrong_case", script, "res://hero.gd", "error"), _found("wrong_case"))
	t.check("writing in the project is refused", _has("writes_in_project", script, "save.txt"), _found("writes_in_project"))
	t.check("a signal without its method is found", _has("missing_method", "res://check.tscn", "_on_body_drawn") and _found("missing_method").size() == 1, _found("missing_method"))
	t.check("a missing node is found, comments and texts left out", _has("missing_node", script, "Lable", "error") and _found("missing_node").size() == 1, _found("missing_node"))
	t.check("an unknown input action is found", _has("unknown_action", script, "jupm", "error"), _found("unknown_action"))
	t.check("an unknown group is found with the likely name", _has("unknown_group", script, "heroes"), _found("unknown_group"))
	t.check("an unknown animation is found with the likely name", _has("unknown_animation", script, "walk"), _found("unknown_animation"))
	t.check("a track that moves nothing is found", _has("broken_track", "res://check.tscn", "Boddy:position"), _found("broken_track"))
	t.check("an animation that jumps when it loops is found", _has("loop_jump", "res://check.tscn", "spin") and _found("loop_jump").size() == 1, _found("loop_jump"))
	t.check("a cycle that does not loop is found", _has("no_loop", "res://check.tscn", "walk"), _found("no_loop"))
	var first: Dictionary = result.findings[0]
	t.check("each finding says what is wrong and what to do", first.has_all(["problem", "fix", "severity", "file"]) and not "%" in first.problem, first)
	t.check("a listed folder of scenes is told, a folder of texts is not", _has("lists_project", script, "res://levels") and _found("lists_project").size() == 1, _found("lists_project"))
	await _check_what_is_new()


func _check_what_is_new() -> void:
	lab.session_point = t._studio.checkpoints.points.back().id
	await _write("res://check_hero.gd", SOUND_SCRIPT.replace("gone.png", "gone.png\")\n\tload(\"res://gone_too.png") + "\n\nfunc broken() -> void:\n\tvar x: int = \"text\"\n")
	var result: Dictionary = await t.ask("check_project", {"areas": ["code"]}, 40000)
	var fresh: Array = lab.job.findings.filter(func(item): return item.new)
	t.check("a script that does not compile is found", _has("script_error", "res://check_hero.gd", "", "error") and _found("script_error")[0].line == 30, _found("script_error"))
	t.check("new problems are told from old ones", fresh.size() == 2 and result.get("new") == 2 and result.findings[0].new and result.has("compared_with"), fresh)
	var elsewhere: Dictionary = await t.ask("check_project", {"areas": ["code"], "paths": ["res://levels"], "since": "none"}, 40000)
	t.check("`paths` keeps the rest of the project out of the answer", elsewhere.get("status") == "done" and lab.job.findings.all(func(item): return item.file.begins_with("res://levels/")), lab.job.findings)
	await _check_guard()


# The game runs, but a line that is never read here has just been broken.
func _check_guard() -> void:
	await _write("res://check_hero.gd", SOUND_SCRIPT + "\n\nfunc later() -> void:\n\tload(\"res://gone_too.png\")\n")
	lab._guard_params = {"scene": "res://base.tscn", "seconds": 1, "games": 1, "events": []}
	lab.set_guard(true)
	var deadline := Time.get_ticks_msec() + 30000
	while (lab._guard_due_ms > 0 or lab.guard.status in ["", "running"]) and Time.get_ticks_msec() < deadline: await t.frames(2)
	var found: Array = lab.guard.get("result", {}).get("findings", [])
	t.check("the guard sees a broken line that the game has not reached yet", lab.guard.status == "failed" and found.size() == 1 and "gone_too" in found[0].problem, lab.guard)
	t.check("a game that runs is not said to fail", lab.failing_params.is_empty(), lab.failing_params)
	lab.set_guard(false)
	lab._guard_params = {}


# --- Release --------------------------------------------------------------------

func _check_release() -> void:
	var key := "sk-" + "ab12CD34ef56GH78ij90KL12mn34"
	await _write("res://check_hero.gd", "extends Node2D\nvar key := \"%s\"\nvar url := \"http://localhost:8080\"\n\nfunc _ready() -> void:\n\tprint(FileAccess.get_file_as_string(\"res://levels/one.txt\"))\n" % key)
	await _write("res://levels/one.txt", "one")
	await _write("res://check.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Script\" path=\"res://check_hero.gd\" id=\"1\"]\n\n[node name=\"Hero\" type=\"Node2D\"]\nscript = ExtResource(\"1\")\n")
	await _write("res://sounds/boom.wav", "x")
	await _write("res://sketch.psd", "x")
	await _write("res://export_presets.cfg", "[preset.0]\n\nname=\"Phone\"\nplatform=\"Android\"\nexport_filter=\"all_resources\"\ninclude_filter=\"*.json\"\nexclude_filter=\"\"\nexport_path=\"\"\n\n[preset.0.options]\n\npackage/unique_name=\"com.example.game\"\npermissions/camera=true\n")
	ProjectSettings.set_setting("application/run/main_scene", "res://check.tscn")
	ProjectSettings.save()
	var result: Dictionary = await t.ask("check_project", {"areas": ["release"]}, 60000)
	t.check("a release with a secret key is refused", result.get("verdict") == "no_go" and _has("secret", "res://check_hero.gd", "OpenAI"), result)
	t.check("the key itself is never shown", not key.right(12) in str(result), "")
	t.check("an address of this computer is found", _has("local_address", "res://check_hero.gd", "localhost"), _found("local_address"))
	t.check("a file the export would leave out is found", _has("not_exported", "res://levels/one.txt", "Phone") and "*.txt" in str(result), _found("not_exported"))
	t.check("sensitive rights and an example name are found", _has("permissions", "res://export_presets.cfg", "camera") and _has("example_package", "res://export_presets.cfg", "com.example"), lab.job.findings)
	t.check("sounds without a licence are listed", _has("no_license", "res://sounds", "boom.wav"), _found("no_license"))
	t.check("a working file is found", _has("work_file", "res://sketch.psd"), _found("work_file"))
