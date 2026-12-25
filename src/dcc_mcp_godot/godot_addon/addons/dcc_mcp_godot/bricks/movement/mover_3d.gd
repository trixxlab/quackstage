extends CharacterBody3D
## A character that feels good, seen from behind, from its own eyes or from above.
## It moves relative to the camera. Jumps are given as a height and a time.
##
## Put this script on a CharacterBody3D with a CollisionShape3D, or start from
## mover_3d.tscn, which has a camera that follows.

signal jumped
signal landed(speed: float)
signal dashed

## tight stops at once, floaty hangs in the air, heavy is slow to start, slippery
## walks on ice. "custom" keeps the values below as they are.
@export_enum("custom", "tight", "floaty", "heavy", "slippery") var preset := "tight": set = _set_preset
@export_group("Run")
## Metres per second.
@export var speed := 7.0
## Seconds to reach full speed, and to stop.
@export_range(0.0, 2.0, 0.01) var start_time := 0.09
@export_range(0.0, 2.0, 0.01) var stop_time := 0.07
## How much of it is left in the air.
@export_range(0.0, 1.0, 0.05) var air_control := 0.6
## The node that turns towards where one goes. Empty: the first one that is seen.
@export var body_to_turn: Node3D
@export_range(0.0, 30.0, 0.5) var turn_speed := 14.0
@export_group("Jump")
## Metres, from the ground to the top.
@export var jump_height := 2.2
## Seconds to reach the top.
@export_range(0.1, 1.5, 0.01) var jump_time := 0.38
@export_range(1.0, 4.0, 0.1) var fall_faster := 1.7
## Jumps before touching the ground again.
@export_range(1, 5) var jumps := 1
@export_group("Forgiveness")
## Seconds during which one can still jump after leaving an edge.
@export_range(0.0, 0.4, 0.01) var edge_time := 0.12
## Seconds during which a jump pressed too early is remembered.
@export_range(0.0, 0.4, 0.01) var early_jump := 0.13
## Metres of a step that is climbed without jumping. 0 for none.
@export_range(0.0, 1.0, 0.05) var step_height := 0.35
@export_group("Extras")
## Metres. 0 for no dash.
@export var dash_length := 0.0
@export_group("Actions")
@export var left := &"move_left"
@export var right := &"move_right"
@export var forward := &"move_up"
@export var back := &"move_down"
@export var jump := &"jump"
@export var dash := &"dash"

const PRESETS := {
	"tight": {"speed": 7.0, "start_time": 0.09, "stop_time": 0.07, "air_control": 0.6, "jump_height": 2.2, "jump_time": 0.38, "fall_faster": 1.7},
	"floaty": {"speed": 6.0, "start_time": 0.18, "stop_time": 0.2, "air_control": 0.85, "jump_height": 3.0, "jump_time": 0.62, "fall_faster": 1.1},
	"heavy": {"speed": 4.6, "start_time": 0.4, "stop_time": 0.22, "air_control": 0.25, "jump_height": 1.3, "jump_time": 0.3, "fall_faster": 2.3},
	"slippery": {"speed": 8.0, "start_time": 0.8, "stop_time": 1.4, "air_control": 0.4, "jump_height": 2.2, "jump_time": 0.42, "fall_faster": 1.5},
}
const DASH_TIME := 0.15

var facing := Vector3.FORWARD
var _left_ground := 10.0
var _pressed := 10.0
var _used := 0
var _rising := false
var _dash_left := 0.0
var _can_dash := true
var _fall_speed := 0.0
var _ticks := 0
# Where the shape ends, below the origin of the body.
var _feet := 0.0


func _set_preset(value: String) -> void:
	preset = value
	for name in PRESETS.get(value, {}): set(name, PRESETS[value][name])


func _ready() -> void:
	# A project without these actions is played with the arrows and the space bar.
	for pair in [["left", &"ui_left"], ["right", &"ui_right"], ["forward", &"ui_up"], ["back", &"ui_down"], ["jump", &"ui_accept"], ["dash", &"ui_focus_next"]]:
		if not InputMap.has_action(get(pair[0])): set(pair[0], pair[1])
	for child in get_children():
		if child is CollisionShape3D and child.shape != null: _feet = child.position.y + child.shape.get_debug_mesh().get_aabb().position.y
	if body_to_turn != null: return
	for child in get_children():
		if child is VisualInstance3D or (child is Node3D and not child is Camera3D and not child is CollisionShape3D and not child is SpringArm3D and not child.find_children("*", "VisualInstance3D").is_empty()):
			body_to_turn = child
			return


# The feel brick asks: jumps and landings are said here, at the exact moment.
func feels_by_itself() -> bool:
	return true


func _physics_process(delta: float) -> void:
	var way := _direction()
	if way.length() > 0.1: facing = way.normalized()
	if body_to_turn != null and way.length() > 0.1:
		body_to_turn.rotation.y = lerp_angle(body_to_turn.rotation.y, atan2(-facing.x, -facing.z), 1.0 - exp(-turn_speed * delta))
	if _dash(way, delta): return
	var grounded := is_on_floor()
	var time := start_time if way.length() > 0.1 else stop_time
	var level := Vector3(velocity.x, 0, velocity.z).move_toward(way * speed, speed * delta / maxf(0.001, time) * (1.0 if grounded else air_control))
	velocity.x = level.x
	velocity.z = level.z
	_jump(grounded, delta)
	if grounded and velocity.y <= 0.0: _climb_step(delta)
	_fall_speed = -velocity.y
	move_and_slide()
	if is_on_floor() and not grounded:
		_used = 0
		_can_dash = true
		landed.emit(_fall_speed)
		if _fall_speed > 3.0: _feel("land", clampf(_fall_speed / 13.0, 0.5, 1.8))


# Forward is where the camera looks, along the ground.
func _direction() -> Vector3:
	var pushed := Input.get_vector(left, right, forward, back)
	var camera := get_viewport().get_camera_3d()
	var turned := Basis(Vector3.UP, camera.global_rotation.y if camera != null else 0.0)
	return turned * Vector3(pushed.x, 0, pushed.y)


func _jump(grounded: bool, delta: float) -> void:
	var gravity := 2.0 * jump_height / (jump_time * jump_time) * _pull()
	var push := 2.0 * jump_height / jump_time
	_left_ground = 0.0 if grounded else _left_ground + delta
	_pressed = 0.0 if Input.is_action_just_pressed(jump) else _pressed + delta
	if grounded: _used = 0
	elif _used == 0 and _left_ground > edge_time: _used = 1
	if _pressed <= early_jump:
		var from_ground := _left_ground <= edge_time and _used == 0
		if from_ground or (_used > 0 and _used < jumps):
			velocity.y = push - gravity * delta * 0.5
			_feel("jump" if from_ground else "double_jump")
			_used += 1
			_pressed = 10.0
			_left_ground = 10.0
			_rising = true
			jumped.emit()
			return
	if grounded: return
	if _rising and not Input.is_action_pressed(jump) and velocity.y > 0.0:
		velocity.y *= 0.45
		_rising = false
	if velocity.y <= 0.0: _rising = false
	var weight := fall_faster if velocity.y < 0.0 else 1.0
	if absf(velocity.y) < push * 0.08 and Input.is_action_pressed(jump): weight = 0.75
	velocity.y = maxf(velocity.y - gravity * weight * delta, -push * 2.5)


# The world may pull less, or more: an area of low gravity, a moon.
func _pull() -> float:
	var usual := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_ticks += 1
	return 1.0 if usual <= 0.0 or _ticks < 4 else get_gravity().length() / usual


# Up, forward, down: a foot on the next step, when there is one.
func _climb_step(delta: float) -> void:
	var ahead := Vector3(velocity.x, 0, velocity.z) * delta
	if step_height <= 0.0 or ahead.length() < 0.001 or not test_move(global_transform, ahead): return
	var lift := Vector3.UP * step_height
	if test_move(global_transform, lift): return
	var way := ahead.normalized()
	var reach := way * maxf(ahead.length(), 0.12)
	var raised := global_transform.translated(lift)
	if test_move(raised, reach): return
	var hit := KinematicCollision3D.new()
	if not test_move(raised.translated(reach), -lift, hit): return
	# A round foot meets the edge, whose slope says nothing: look just behind it.
	var edge := hit.get_position() + way * 0.03
	var ray := PhysicsRayQueryParameters3D.create(edge + Vector3.UP * 0.1, edge + Vector3.DOWN * 0.1, collision_mask, [get_rid()])
	var top := get_world_3d().direct_space_state.intersect_ray(ray)
	if top.is_empty() or top.normal.angle_to(Vector3.UP) > floor_max_angle or top.position.y - global_position.y - _feet > step_height + 0.02: return
	global_position.y += step_height + hit.get_travel().y + 0.01


func _dash(way: Vector3, delta: float) -> bool:
	if dash_length <= 0.0: return false
	if _dash_left <= 0.0:
		if not _can_dash or not Input.is_action_just_pressed(dash): return false
		if way.length() > 0.2: facing = way.normalized()
		_dash_left = DASH_TIME
		_can_dash = is_on_floor()
		_feel("dash")
		dashed.emit()
	_dash_left -= delta
	velocity = facing * dash_length / DASH_TIME
	move_and_slide()
	if _dash_left <= 0.0: velocity = facing * speed
	return true


# Nothing here needs the feel brick, and everything is better with it.
func _feel(moment: String, power := 1.0) -> void:
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.play(moment, self, power)
