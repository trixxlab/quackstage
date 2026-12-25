extends Node3D
# A place made of grey shapes, to try a character and the other bricks. It is not
# a game: take what is useful, or delete it.

const MOVER := preload("res://bricks/movement/mover_3d.tscn")
const PASTEL := [Color("ff9fb2"), Color("ffd27f"), Color("a8e6a1"), Color("9fd3ff"), Color("cdb4ff")]

var player: CharacterBody3D
var _lift: AnimatableBody3D
var _time := 0.0


func _ready() -> void:
	_light()
	_block(Vector3(0, -0.5, 0), Vector3(60, 1, 60), Color("8d93a8"), true)
	for index in 6: _block(Vector3(-9 + index * 1.0, 0.15 + index * 0.15, -6), Vector3(1, 0.3 + index * 0.3, 4), Color("b9bfd2"))
	_block(Vector3(-1.5, 0.9, -6), Vector3(5, 1.8, 4), Color("b9bfd2"))
	var ramp := _block(Vector3(8, 0.9, -6), Vector3(7, 0.4, 4), Color("b9bfd2"))
	ramp.rotation.z = 0.32
	for index in 4: _block(Vector3(12 + index * 0.5, 1.6 + index * 1.5, -12 - index * 4), Vector3(3, 0.5, 3), PASTEL[index])
	_lift = AnimatableBody3D.new()
	_dress(_lift, Vector3(3, 0.4, 3), PASTEL[4])
	_lift.position = Vector3(-14, 0.4, 2)
	add_child(_lift)
	for index in 10: _crate(Vector3(5 + index % 4 * 1.05, 0.5 + index / 4 * 1.05, 4))
	_pad(Vector3(-5, 0, 6))
	for index in 12: _coin(Vector3.FORWARD.rotated(Vector3.UP, index * TAU / 12.0) * 6.0 + Vector3(0, 1, 4))
	for index in 3: _dummy(Vector3(-8 - index * 1.8, 0, 10))
	player = MOVER.instantiate()
	player.position = Vector3(0, 0.1, 4)
	add_child(player)
	_help()


func _physics_process(delta: float) -> void:
	_time += delta
	_lift.position.y = 0.4 + 2.2 * (1.0 - cos(_time * 0.9))
	if player.position.y < -15.0:
		player.position = Vector3(0, 1, 4)
		player.velocity = Vector3.ZERO


func _light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.shadow_enabled = true
	sun.light_energy = 1.1
	add_child(sun)
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("5aa7e8")
	sky.sky_horizon_color = Color("d6ecff")
	sky.ground_horizon_color = Color("d6ecff")
	environment.sky = Sky.new()
	environment.sky.sky_material = sky
	environment.background_mode = Environment.BG_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)


func _dress(body: PhysicsBody3D, size: Vector3, color: Color) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	body.add_child(shape)
	var mesh := BoxMesh.new()
	mesh.size = size
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.85
	mesh.material = paint
	var look := MeshInstance3D.new()
	look.mesh = mesh
	body.add_child(look)


func _block(at: Vector3, size: Vector3, color: Color, checked := false) -> StaticBody3D:
	var body := StaticBody3D.new()
	_dress(body, size, color)
	body.position = at
	add_child(body)
	if checked:
		# Squares of one metre: distances and speeds can be read.
		var squares := Image.create_empty(2, 2, false, Image.FORMAT_RGB8)
		squares.fill(Color.WHITE)
		for corner in 2: squares.set_pixel(corner, corner, Color(0.86, 0.86, 0.9))
		var paint: StandardMaterial3D = body.get_child(1).mesh.material
		paint.albedo_texture = ImageTexture.create_from_image(squares)
		paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC
		paint.uv1_triplanar = true
		paint.uv1_world_triplanar = true
		paint.uv1_scale = Vector3.ONE * 0.5
	return body


func _crate(at: Vector3) -> void:
	var crate := RigidBody3D.new()
	_dress(crate, Vector3.ONE, PASTEL[int(at.x * 7.0) % 5])
	crate.position = at
	add_child(crate)


func _area(at: Vector3, size: Vector3, mesh: Mesh, color: Color, entered: Callable) -> Area3D:
	var area := Area3D.new()
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	area.add_child(shape)
	var look := MeshInstance3D.new()
	look.mesh = mesh
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.4
	look.material_override = paint
	area.add_child(look)
	area.position = at
	area.body_entered.connect(func(body: Node3D) -> void:
		if body == player: entered.call(area))
	add_child(area)
	return area


func _coin(at: Vector3) -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.35
	disc.bottom_radius = 0.35
	disc.height = 0.08
	var coin := _area(at, Vector3.ONE, disc, Color("ffcf3f"), func(area: Area3D) -> void:
		_feel("coin", area)
		area.set_deferred("monitoring", false)
		area.hide()
		await get_tree().create_timer(6.0).timeout
		area.show()
		area.monitoring = true)
	coin.get_child(1).rotation.x = PI / 2.0
	var turn := coin.create_tween().set_loops()
	turn.tween_property(coin, "rotation:y", TAU, 2.4).as_relative()


func _pad(at: Vector3) -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.2
	disc.height = 0.3
	_area(at, Vector3(1.8, 0.7, 1.8), disc, Color("ff6bb0"), func(area: Area3D) -> void:
		player.velocity.y = 17.0
		_feel("boing", area))


func _dummy(at: Vector3) -> void:
	var body := CapsuleMesh.new()
	body.radius = 0.4
	body.height = 1.6
	var dummy := _area(at + Vector3.UP * 0.8, Vector3(1, 1.8, 1), body, Color("ff8a5c"), func(area: Area3D) -> void:
		_feel("explosion" if randf() < 0.3 else "hit", area))
	dummy.add_to_group("npc")


func _feel(moment: String, target: Node) -> void:
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.play(moment, target)


func _help() -> void:
	var french := TranslationServer.get_locale().begins_with("fr")
	var lines := ["Flèches ou ZQSD, espace pour sauter" if french else "Arrows or WASD, space to jump"]
	if has_node("/root/Party"): lines.append("F9 : surprise" if french else "F9: surprise")
	if has_node("/root/Clips"): lines.append("F8 : garder un clip" if french else "F8: keep a clip")
	var label := Label.new()
	label.text = "\n".join(lines)
	label.position = Vector2(18, 14)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color("201430"))
	var layer := CanvasLayer.new()
	layer.add_child(label)
	add_child(layer)
