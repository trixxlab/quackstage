@tool
extends RefCounted
# The explorer of levels: what a player can and cannot reach, in 3D and in 2D.

const HERO := """extends CharacterBody3D
const SPEED := 5.0
const JUMP_VELOCITY := 4.5

func _physics_process(delta: float) -> void:
	if not is_on_floor(): velocity += get_gravity() * delta
	if Input.is_action_just_pressed("ui_accept") and is_on_floor(): velocity.y = JUMP_VELOCITY
	move_and_slide()
"""

# Each letter is a block two metres wide. # wall, o pit, space nothing at all,
# K a key in a closed room, C a coin, T a pillar without collision, r a stone.
const LEVEL := """extends Node3D
@export var world_seed := 0
const PLAN := [
	"##########",
	"#P...#...#",
	"#.r..#.K.#",
	"#...r#...#",
	"#.o..#####",
	"#.r......#",
	"#..T.. r.#",
	"#r...C..r#",
	"##########",
]

func block(at: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.position = at
	body.add_child(shape)
	add_child(body)

func thing(letter: String, at: Vector3) -> void:
	var area := Area3D.new()
	area.name = {"K": "Key", "C": "Coin"}[letter]
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	area.add_child(shape)
	area.position = at + Vector3.UP
	add_child(area)

func _ready() -> void:
	var stone := BoxMesh.new()
	stone.size = Vector3(0.3, 0.3, 0.3)
	for row in PLAN.size():
		for column in PLAN[row].length():
			var letter: String = PLAN[row][column]
			var at := Vector3(column * 2.0, 0, row * 2.0)
			if world_seed % 2 == 1 and letter == " ": letter = "."
			if letter == " ": continue
			if letter == "o": block(at + Vector3.DOWN * 7.5, Vector3(2, 5, 2))
			else: block(at + Vector3.DOWN * 4.5, Vector3(2, 9, 2))
			if letter == "#": block(at + Vector3.UP * 1.5, Vector3(2, 3, 2))
			if letter == "P": $Player.position = at + Vector3.UP * 1.1
			if letter in "KC": thing(letter, at)
			if letter == "T" or letter == "r":
				var mesh := MeshInstance3D.new()
				mesh.name = "Pillar" if letter == "T" else "Stone_%d_%d" % [column, row]
				mesh.mesh = BoxMesh.new() if letter == "T" else stone
				if letter == "T": mesh.mesh.size = Vector3(1, 3, 1)
				mesh.position = at + Vector3.UP * (1.5 if letter == "T" else (1.4 if row == 7 and column == 1 else 0.15))
				add_child(mesh)
"""

const LEVEL_SCENE := """[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://level.gd" id="1"]
[ext_resource type="Script" path="res://hero3d.gd" id="2"]

[sub_resource type="CapsuleShape3D" id="c"]
radius = 0.4
height = 1.8

[node name="Level" type="Node3D"]
script = ExtResource("1")

[node name="Player" type="CharacterBody3D" parent="."]
script = ExtResource("2")

[node name="Shape" type="CollisionShape3D" parent="Player"]
shape = SubResource("c")
"""

const RUNNER := """extends CharacterBody2D
@export var speed := 300.0
@export var jump_velocity := -400.0

func _physics_process(delta: float) -> void:
	if not is_on_floor(): velocity.y += 980.0 * delta
	move_and_slide()
"""

# A ground with a gap that can be jumped, a low ledge and one far too high.
const FLAT_LEVEL := """extends Node2D

func block(rect: Rect2) -> void:
	var body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = rect.size
	body.position = rect.get_center()
	body.add_child(shape)
	add_child(body)

func star(star_name: String, at: Vector2) -> void:
	var area := Area2D.new()
	area.name = star_name
	var shape := CollisionShape2D.new()
	shape.shape = CircleShape2D.new()
	shape.shape.radius = 12
	area.add_child(shape)
	area.position = at
	add_child(area)

func _ready() -> void:
	block(Rect2(0, 600, 800, 60))
	block(Rect2(900, 600, 700, 60))
	block(Rect2(-40, 0, 40, 700))
	block(Rect2(1600, 0, 40, 700))
	block(Rect2(400, 530, 120, 20))
	block(Rect2(1200, 300, 120, 20))
	star("Low", Vector2(460, 500))
	star("Far", Vector2(1500, 580))
	star("High", Vector2(1260, 270))
"""

const FLAT_SCENE := """[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://flat.gd" id="1"]
[ext_resource type="Script" path="res://runner.gd" id="2"]

[sub_resource type="RectangleShape2D" id="c"]
size = Vector2(30, 48)

[node name="Flat" type="Node2D"]
script = ExtResource("1")

[node name="Player" type="CharacterBody2D" parent="."]
position = Vector2(100, 560)
script = ExtResource("2")

[node name="Shape" type="CollisionShape2D" parent="Player"]
shape = SubResource("c")
"""

var t
var lab


func run(test) -> void:
	t = test
	lab = t._studio.lab
	await t.files_ready()
	var files := {"hero3d.gd": HERO, "level.gd": LEVEL, "level.tscn": LEVEL_SCENE, "runner.gd": RUNNER, "flat.gd": FLAT_LEVEL, "flat.tscn": FLAT_SCENE}
	for name in files: FileAccess.open("res://" + name, FileAccess.WRITE).store_string(files[name])
	EditorInterface.get_resource_filesystem().scan()
	await t.files_ready()
	await _check_level()
	await _check_flat()
	await _check_generated()
	t.done()


func _found(id: String) -> Array:
	return lab.job.get("findings", []).filter(func(finding): return finding.id == id)


func _check_level() -> void:
	var result: Dictionary = await t.ask("check_world", {"scene": "res://level.tscn"}, 60000)
	t.check("the player and its abilities are found", result.get("player", {}).get("speed") == 5.0 and absf(result.player.jump_height - 1.03) < 0.02 and result.player.guessed.is_empty(), result)
	if not result.has("player"): return
	t.check("the key of the closed room cannot be reached", _found("unreachable").map(func(finding): return finding.values[0]) == ["Key"], result.findings)
	t.check("the coin can, and it is known how far it is", result.targets_reached == "1/2" and result.targets.any(func(target): return target.reached and target.seconds_away > 1.5 and target.seconds_away < 6), result.targets)
	var holes := _found("fall_out")
	t.check("the hole in the floor is found where it is", holes.size() == 1 and absf(holes[0].place[0] - 12) < 1.5 and absf(holes[0].place[2] - 12) < 1.5 and holes[0].level == "error", holes)
	var pits := _found("trap")
	t.check("the pit without a way out is found", pits.size() == 1 and absf(pits[0].place[0] - 4) < 1 and absf(pits[0].place[2] - 8) < 1, pits)
	t.check("the pillar without collision is found", _found("walk_through").map(func(finding): return finding.values[0]) == ["Pillar"], _found("walk_through"))
	t.check("the stone that floats is found, and only that one", _found("floating").map(func(finding): return finding.values[0]) == ["Stone_1_7"] and _found("buried").is_empty(), _found("floating"))
	t.check("a map shows it", Image.load_from_file(result.map) != null if result.has("map") else false, result.get("map"))
	t.check("a level that never changes is explored once", result.worlds == 1 and not result.changes_each_time, result.worlds)
	result = await t.ask("check_world", {"scene": "res://level.tscn", "jump_height": 3.5}, 60000)
	t.check("jumping higher opens the closed room", _found("unreachable").is_empty(), result.get("findings"))


func _check_flat() -> void:
	var result: Dictionary = await t.ask("check_world", {"scene": "res://flat.tscn"}, 60000)
	t.check("a 2D level is explored with its jumps", result.get("targets_reached") == "2/3" and _found("unreachable").map(func(finding): return finding.values[0]) == ["High"], result)
	t.check("the gap is found in 2D", _found("fall_out").size() == 1 and absf(_found("fall_out")[0].place[0] - 850) < 80, _found("fall_out"))


func _check_generated() -> void:
	var result: Dictionary = await t.ask("check_world", {"scene": "res://level.tscn", "worlds": 6, "seed_into": {"node": ".", "property": "world_seed"}}, 90000)
	t.check("a generated level is explored in many versions", result.get("worlds") == 6 and result.changes_each_time, result)
	var holes: Array = result.get("findings", []).filter(func(finding): return finding.check == "fall_out")
	t.check("how often each problem comes is told", holes.size() == 1 and holes[0].worlds == "3/6" and holes[0].examples[0].seed == 2, holes)
