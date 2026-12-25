extends RefCounted
# What the party brick hangs on characters and drops on the scene: eyes, hats,
# ducks, confetti. All of it is made here, no file is needed.

const Parts := preload("res://bricks/party/party_parts.gd")
const YELLOW := Color("ffd21f")
const ORANGE := Color("ff8a1f")
const DUCK_LAYER := 1 << 31

static var _duck_mesh: ArrayMesh


# --- Eyes and hats --------------------------------------------------------------

static func eyes(body: Node, seen: Node) -> Node:
	var worn: Node = Eyes3D.new() if seen is Node3D else Eyes2D.new()
	worn.body = body
	seen.add_child(worn)
	return worn


static func hat(body: Node, seen: Node) -> Node:
	var worn: Node = Hat3D.new() if seen is Node3D else Hat2D.new()
	worn.body = body
	seen.add_child(worn)
	return worn


# A pupil is loose: it lags behind the head, falls, and bounces on the rim.
class Pupil:
	var at := Vector2.ZERO
	var speed := Vector2.ZERO

	func move(push: Vector2, delta: float) -> void:
		speed += (push + Vector2(0, -22.0)) * delta
		speed *= exp(-1.6 * delta)
		at += speed * delta
		if at.length() > 1.0:
			var out := at.normalized()
			at = out
			if speed.dot(out) > 0.0: speed = speed.bounce(out) * 0.62


# Something worn on the head: it follows the bone when there is one.
class Worn3D extends Node3D:
	var body: Node
	var width := 0.5
	var head := Vector3.ZERO
	var top := 0.0
	var _bone := []
	var _start := Vector3.ZERO

	func _ready() -> void:
		set_meta("party", true)
		var box: AABB = Parts.box_3d(get_parent())
		_bone = Parts.head_bone(body)
		width = minf(minf(box.size.x, box.size.z), box.size.y * 0.5)
		top = box.end.y
		head = box.get_center()
		head.y = box.end.y - width * 0.5
		if not _bone.is_empty():
			# The head of a person is a seventh of their height; a cartoon's, much more.
			_start = _bone_place()
			head = _start
			width = clampf((top - _start.y) * 0.9, box.size.y * 0.1, box.size.y * 0.6)
			head.y = lerpf(_start.y, top, 0.45)
		else: _start = head
		position = head

	func _bone_place() -> Vector3:
		var skeleton: Skeleton3D = _bone[0]
		return get_parent().global_transform.affine_inverse() * (skeleton.global_transform * skeleton.get_bone_global_pose(_bone[1]).origin)

	func follow() -> void:
		if not _bone.is_empty() and is_instance_valid(_bone[0]): position = head + _bone_place() - _start


class Eyes3D extends Worn3D:
	var _pupils := [Pupil.new(), Pupil.new()]
	var _dots := []
	var _radius := 0.1
	var _was := Vector3.ZERO
	var _speed := Vector3.ZERO
	var _way := Vector3.FORWARD

	func _ready() -> void:
		super()
		_radius = width * 0.27
		for side in 2:
			var white: MeshInstance3D = Parts.ball(_radius, Color.WHITE, 0.55)
			white.position = Vector3((side * 2 - 1) * _radius * 1.02, 0, -width * 0.47)
			add_child(white)
			var dot: MeshInstance3D = Parts.ball(_radius * 0.48, Color("14101c"), 0.35)
			white.add_child(dot)
			_dots.append(dot)
		_was = global_position
		_pupils[1].speed = Vector2(0.6, 0.3)

	func _process(delta: float) -> void:
		if delta <= 0.0: return
		follow()
		var speed := (global_position - _was) / delta
		_was = global_position
		var pushed := ((_speed - speed) / delta).limit_length(90.0)
		_speed = speed
		# Models look one way or the other: these look where the character goes.
		var walk := Vector3(speed.x, 0, speed.z)
		if walk.length() > 0.6 and walk.length() < 200.0: _way = walk.normalized()
		var inside: Vector3 = get_parent().global_basis.inverse() * _way
		if Vector2(inside.x, inside.z).length() > 0.001: rotation.y = lerp_angle(rotation.y, atan2(-inside.x, -inside.z), 1.0 - exp(-10.0 * delta))
		var here := global_basis.orthonormalized().inverse() * pushed
		for side in 2:
			_pupils[side].move(Vector2(here.x, here.y) * (0.9 + side * 0.25), minf(delta, 0.04))
			_dots[side].position = Vector3(_pupils[side].at.x * _radius * 0.46, _pupils[side].at.y * _radius * 0.46, -_radius * 0.88)


class Hat3D extends Worn3D:
	func _ready() -> void:
		super()
		var hue := fposmod(body.get_instance_id() * 0.000137, 1.0)
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = width * 0.34
		cone.height = width * 0.95
		cone.radial_segments = 20
		cone.material = Parts.paint(Color.from_hsv(hue, 0.75, 1.0))
		var paper := MeshInstance3D.new()
		paper.mesh = cone
		paper.position.y = top - head.y + cone.height * 0.42
		paper.rotation.z = 0.12
		add_child(paper)
		var pompon: MeshInstance3D = Parts.ball(width * 0.11, Color.from_hsv(fposmod(hue + 0.5, 1.0), 0.6, 1.0))
		pompon.position.y = cone.height * 0.5
		paper.add_child(pompon)
		for ring in 2:
			var band := TorusMesh.new()
			band.outer_radius = cone.bottom_radius * (0.78 - ring * 0.32) + width * 0.02
			band.inner_radius = band.outer_radius - width * 0.05
			band.material = Parts.paint(Color.WHITE)
			var stripe := MeshInstance3D.new()
			stripe.mesh = band
			stripe.position.y = cone.height * (-0.28 + ring * 0.32)
			paper.add_child(stripe)

	func _process(_delta: float) -> void:
		follow()


class Eyes2D extends Node2D:
	var body: Node
	var _pupils := [Pupil.new(), Pupil.new()]
	var _radius := 8.0
	var _was := Vector2.ZERO
	var _speed := Vector2.ZERO

	func _ready() -> void:
		var box: Rect2 = Parts.box_2d(get_parent())
		_radius = minf(box.size.x * 0.24, box.size.y * 0.17)
		position = Vector2(box.get_center().x, box.position.y + maxf(_radius * 1.3, box.size.y * 0.24))
		z_index = 1
		_was = global_position
		_pupils[1].speed = Vector2(0.6, 0.3)

	func _process(delta: float) -> void:
		if delta <= 0.0: return
		var speed := (global_position - _was) / delta
		_was = global_position
		var pushed := ((_speed - speed) / delta / 55.0).limit_length(90.0)
		_speed = speed
		for side in 2: _pupils[side].move(Vector2(pushed.x, -pushed.y) * (0.9 + side * 0.25), minf(delta, 0.04))
		queue_redraw()

	func _draw() -> void:
		for side in 2:
			var middle := Vector2((side * 2 - 1) * _radius * 0.98, 0)
			draw_circle(middle, _radius * 1.12, Color("14101c"), true, -1.0, true)
			draw_circle(middle, _radius, Color.WHITE, true, -1.0, true)
			var at: Vector2 = _pupils[side].at
			draw_circle(middle + Vector2(at.x, -at.y) * _radius * 0.46, _radius * 0.5, Color("14101c"), true, -1.0, true)


class Hat2D extends Node2D:
	var body: Node
	var _wide := 20.0
	var _hue := 0.0

	func _ready() -> void:
		var box: Rect2 = Parts.box_2d(get_parent())
		_wide = minf(box.size.x * 0.62, box.size.y * 0.45)
		_hue = fposmod(body.get_instance_id() * 0.000137, 1.0)
		position = Vector2(box.get_center().x, box.position.y + _wide * 0.12)
		rotation = 0.12
		z_index = 1

	func _draw() -> void:
		var tall := _wide * 1.25
		var paper := func(up: float, half: float) -> Vector2: return Vector2(half * _wide * 0.5 * (1.0 - up), -tall * up)
		draw_colored_polygon(PackedVector2Array([paper.call(0.0, -1.0), paper.call(0.0, 1.0), Vector2(0, -tall)]), Color.from_hsv(_hue, 0.75, 1.0))
		for up: float in [0.16, 0.5]: draw_colored_polygon(PackedVector2Array([paper.call(up, -1.0), paper.call(up, 1.0), paper.call(up + 0.13, 1.0), paper.call(up + 0.13, -1.0)]), Color.WHITE)
		draw_circle(Vector2(0, -tall), _wide * 0.15, Color.from_hsv(fposmod(_hue + 0.5, 1.0), 0.6, 1.0), true, -1.0, true)


# --- Ducks ----------------------------------------------------------------------

static func duck_3d(random: RandomNumberGenerator) -> Node:
	if _duck_mesh == null: _duck_mesh = _shape_duck()
	var duck := Duck3D.new()
	var size := random.randf_range(0.8, 1.35)
	var ball := SphereShape3D.new()
	ball.radius = 0.24 * size
	var shape := CollisionShape3D.new()
	shape.shape = ball
	duck.add_child(shape)
	var look := MeshInstance3D.new()
	look.mesh = _duck_mesh
	look.scale = Vector3.ONE * size
	duck.add_child(look)
	duck.rotation = Vector3(random.randf(), random.randf(), random.randf()) * TAU
	duck.angular_velocity = Vector3(random.randf_range(-6, 6), random.randf_range(-6, 6), random.randf_range(-6, 6))
	var rubber := PhysicsMaterial.new()
	rubber.bounce = 0.62
	duck.physics_material_override = rubber
	return duck


static func duck_2d(random: RandomNumberGenerator, scale: float) -> Node:
	var duck := Duck2D.new()
	duck.size = random.randf_range(16.0, 27.0) * scale
	var ball := CircleShape2D.new()
	ball.radius = duck.size * 0.8
	var shape := CollisionShape2D.new()
	shape.shape = ball
	duck.add_child(shape)
	duck.rotation = random.randf() * TAU
	duck.angular_velocity = random.randf_range(-7, 7)
	var rubber := PhysicsMaterial.new()
	rubber.bounce = 0.62
	duck.physics_material_override = rubber
	return duck


# One mesh in three colours: seventy ducks are drawn as seventy, not as four hundred.
static func _shape_duck() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var paints := [YELLOW, ORANGE, Color("14101c")]
	var balls := [
		[[Vector3(0, 0, 0), Vector3(0.21, 0.16, 0.26)], [Vector3(0, 0.23, -0.13), Vector3(0.14, 0.14, 0.14)], [Vector3(0, 0.1, 0.25), Vector3(0.09, 0.1, 0.1)], [Vector3(-0.19, 0.03, 0.03), Vector3(0.05, 0.09, 0.15)], [Vector3(0.19, 0.03, 0.03), Vector3(0.05, 0.09, 0.15)]],
		[[Vector3(0, 0.205, -0.28), Vector3(0.075, 0.026, 0.085)]],
		[[Vector3(-0.07, 0.27, -0.245), Vector3(0.024, 0.03, 0.02)], [Vector3(0.07, 0.27, -0.245), Vector3(0.024, 0.03, 0.02)]],
	]
	for color in 3:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for ball in balls[color]:
			var sphere := SphereMesh.new()
			sphere.radius = 1.0
			sphere.height = 2.0
			sphere.radial_segments = 16 if color == 0 else 10
			sphere.rings = 8 if color == 0 else 5
			tool.append_from(sphere, 0, Transform3D(Basis.from_scale(ball[1]), ball[0]))
		tool.commit(mesh)
		mesh.surface_set_material(color, Parts.paint(paints[color]))
	return mesh


class Duck3D extends RigidBody3D:
	signal landed
	var _age := 0.0

	func _ready() -> void:
		mass = 0.2
		collision_layer = DUCK_LAYER
		collision_mask = 0xFFFFFFFF
		contact_monitor = true
		max_contacts_reported = 1
		body_entered.connect(func(_body: Node) -> void: landed.emit(), CONNECT_ONE_SHOT)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age > 16.0: leave()

	func leave() -> void:
		set_physics_process(false)
		var tween := create_tween()
		tween.tween_property(get_child(1), "scale", Vector3.ONE * 0.01, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tween.tween_callback(queue_free)


class Duck2D extends RigidBody2D:
	signal landed
	var size := 20.0
	var _age := 0.0

	func _ready() -> void:
		mass = 0.2
		z_index = 90
		collision_layer = DUCK_LAYER
		collision_mask = 0xFFFFFFFF
		contact_monitor = true
		max_contacts_reported = 1
		body_entered.connect(func(_body: Node) -> void: landed.emit(), CONNECT_ONE_SHOT)

	func _physics_process(delta: float) -> void:
		_age += delta
		if _age > 16.0: leave()

	func leave() -> void:
		set_physics_process(false)
		var tween := create_tween()
		tween.tween_property(self, "modulate:a", 0.0, 0.35)
		tween.tween_callback(queue_free)

	func _draw() -> void:
		var beak := PackedVector2Array([Vector2(0.95, -0.72), Vector2(1.55, -0.5), Vector2(0.95, -0.36)])
		draw_colored_polygon(Transform2D(0.0, Vector2.ONE * size, 0.0, Vector2.ZERO) * beak, ORANGE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.72))
		draw_circle(Vector2(-0.1, 0.35) * size, size * 1.02, YELLOW, true, -1.0, true)
		draw_set_transform(Vector2.ZERO)
		draw_circle(Vector2(0.52, -0.55) * size, size * 0.58, YELLOW, true, -1.0, true)
		draw_circle(Vector2(0.7, -0.68) * size, size * 0.11, Color("14101c"), true, -1.0, true)
		draw_arc(Vector2(-0.25, 0.15) * size, size * 0.42, 0.2, PI - 0.4, 12, Color("e0a800"), size * 0.1, true)


# --- Confetti -------------------------------------------------------------------

static func confetti(screen: Vector2) -> Node:
	var paper := Confetti.new()
	paper.position = Vector2(screen.x / 2.0, -20.0)
	paper.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	paper.emission_rect_extents = Vector2(screen.x / 2.0, 4.0)
	paper.amount = 130
	paper.lifetime = 5.0
	paper.preprocess = 1.0
	paper.direction = Vector2.DOWN
	paper.spread = 25.0
	paper.gravity = Vector2(0, screen.y * 0.05)
	paper.initial_velocity_min = screen.y * 0.12
	paper.initial_velocity_max = screen.y * 0.26
	paper.angular_velocity_min = -300.0
	paper.angular_velocity_max = 300.0
	paper.angle_max = 360.0
	paper.scale_amount_min = 0.6
	paper.scale_amount_max = 1.4
	var colors := Gradient.new()
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colors.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	colors.colors = PackedColorArray([Color("ff4d5e"), Color("ffd23e"), Color("4fd36b"), Color("4aa8ff"), Color("c06bff")])
	paper.color_initial_ramp = colors
	var picture := Image.create_empty(12, 7, false, Image.FORMAT_RGBA8)
	picture.fill(Color.WHITE)
	paper.texture = ImageTexture.create_from_image(picture)
	return paper


class Confetti extends CPUParticles2D:
	func leave() -> void:
		emitting = false
		get_tree().create_timer(lifetime).timeout.connect(queue_free)
