extends Node2D
# A place made of plain shapes, to try a character and the other bricks. It is not
# a game: take what is useful, or delete it.

const MOVER := preload("res://bricks/movement/mover_2d.tscn")

var player: CharacterBody2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color("8fc7ee"))
	_block(Rect2(-400, 540, 3200, 200), Color("5b8f58"))
	for index in 4: _block(Rect2(420 + index * 240, 430 - index % 2 * 130, 150, 26), Color("d9a566"))
	_block(Rect2(1500, 300, 60, 240), Color("8c6f9e"))
	_block(Rect2(1700, 200, 60, 340), Color("8c6f9e"))
	for index in 9: _coin(Vector2(320 + index * 60, 490 - absf(4 - index) * 8))
	for index in 3: _spring(Vector2(1180 + index * 90, 540))
	for index in 4: _dummy(Vector2(2000 + index * 110, 540))
	player = MOVER.instantiate()
	player.position = Vector2(120, 480)
	player.jumps = 2
	player.wall_jump = true
	add_child(player)
	var camera := Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 7.0
	camera.limit_bottom = 740
	player.add_child(camera)
	_help()


func _physics_process(_delta: float) -> void:
	if player.position.y > 1200.0:
		player.position = Vector2(120, 480)
		player.velocity = Vector2.ZERO


func _shape(size: Vector2) -> CollisionShape2D:
	var box := RectangleShape2D.new()
	box.size = size
	var shape := CollisionShape2D.new()
	shape.shape = box
	return shape


func _picture(points: PackedVector2Array, color: Color) -> Polygon2D:
	var picture := Polygon2D.new()
	picture.polygon = points
	picture.color = color
	return picture


func _corners(size: Vector2) -> PackedVector2Array:
	return PackedVector2Array([-size / 2.0, Vector2(size.x, -size.y) / 2.0, size / 2.0, Vector2(-size.x, size.y) / 2.0])


func _block(place: Rect2, color: Color) -> void:
	var body := StaticBody2D.new()
	body.position = place.get_center()
	body.add_child(_shape(place.size))
	body.add_child(_picture(_corners(place.size), color))
	add_child(body)


func _area(at: Vector2, size: Vector2, picture: Polygon2D, entered: Callable) -> Area2D:
	var area := Area2D.new()
	area.position = at
	area.add_child(_shape(size))
	area.add_child(picture)
	area.body_entered.connect(func(body: Node2D) -> void:
		if body == player: entered.call(area))
	add_child(area)
	return area


func _coin(at: Vector2) -> void:
	var round := PackedVector2Array()
	for index in 20: round.append(Vector2.from_angle(index * TAU / 20.0) * Vector2(12, 15))
	_area(at, Vector2(28, 32), _picture(round, Color("ffcf3f")), func(area: Area2D) -> void:
		_feel("coin", area)
		area.set_deferred("monitoring", false)
		area.hide()
		await get_tree().create_timer(6.0).timeout
		area.show()
		area.monitoring = true)


func _spring(at: Vector2) -> void:
	_area(at - Vector2(0, 9), Vector2(60, 18), _picture(_corners(Vector2(64, 18)), Color("ff6bb0")), func(area: Area2D) -> void:
		player.velocity.y = -980.0
		_feel("boing", area))


func _dummy(at: Vector2) -> void:
	var size := Vector2(44, 74)
	var dummy := _area(at - Vector2(0, 37), size, _picture(_corners(size), Color("ff8a5c")), func(area: Area2D) -> void:
		_feel("explosion" if randf() < 0.3 else "hit", area))
	dummy.add_to_group("npc")


func _feel(moment: String, target: Node) -> void:
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.play(moment, target)


func _help() -> void:
	var french := TranslationServer.get_locale().begins_with("fr")
	var lines := ["Flèches ou ZQSD, espace pour sauter deux fois" if french else "Arrows or WASD, space to jump twice"]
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
