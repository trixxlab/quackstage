extends CharacterBody2D
## A character that feels good, seen from the side or from above. Jumps are
## given as a height and a time, not as a gravity to guess, and the game forgives
## what a player calls "but I pressed it!".
##
## Put this script on a CharacterBody2D with a CollisionShape2D, or start from
## mover_2d.tscn.

signal jumped
signal landed(speed: float)
signal dashed

## tight stops at once, floaty hangs in the air, heavy is slow to start, slippery
## walks on ice. "custom" keeps the values below as they are.
@export_enum("custom", "tight", "floaty", "heavy", "slippery") var preset := "tight": set = _set_preset
## Seen from above: no gravity, eight directions.
@export var from_above := false
@export_group("Run")
## Pixels per second.
@export var speed := 330.0
## Seconds to reach full speed, and to stop.
@export_range(0.0, 2.0, 0.01) var start_time := 0.07
@export_range(0.0, 2.0, 0.01) var stop_time := 0.05
## How much of it is left in the air.
@export_range(0.0, 1.0, 0.05) var air_control := 0.75
@export_group("Jump")
## Pixels, from the ground to the top.
@export var jump_height := 150.0
## Seconds to reach the top.
@export_range(0.1, 1.5, 0.01) var jump_time := 0.36
## Falling is faster than rising: less moon, more weight.
@export_range(1.0, 4.0, 0.1) var fall_faster := 1.7
## Jumps before touching the ground again.
@export_range(1, 5) var jumps := 1
@export_group("Forgiveness")
## Seconds during which one can still jump after leaving an edge.
@export_range(0.0, 0.4, 0.01) var edge_time := 0.1
## Seconds during which a jump pressed too early is remembered.
@export_range(0.0, 0.4, 0.01) var early_jump := 0.12
## Pixels the head may slide to go around a corner instead of bumping into it.
@export var corner := 14.0
@export_group("Extras")
@export var wall_jump := false
## Pixels. 0 for no dash.
@export var dash_length := 0.0
@export_group("Actions")
@export var left := &"move_left"
@export var right := &"move_right"
@export var up := &"move_up"
@export var down := &"move_down"
@export var jump := &"jump"
@export var dash := &"dash"

const PRESETS := {
	"tight": {"speed": 330.0, "start_time": 0.07, "stop_time": 0.05, "air_control": 0.75, "jump_height": 150.0, "jump_time": 0.36, "fall_faster": 1.7},
	"floaty": {"speed": 280.0, "start_time": 0.16, "stop_time": 0.18, "air_control": 0.9, "jump_height": 190.0, "jump_time": 0.58, "fall_faster": 1.1},
	"heavy": {"speed": 240.0, "start_time": 0.34, "stop_time": 0.2, "air_control": 0.35, "jump_height": 105.0, "jump_time": 0.3, "fall_faster": 2.3},
	"slippery": {"speed": 380.0, "start_time": 0.75, "stop_time": 1.3, "air_control": 0.5, "jump_height": 150.0, "jump_time": 0.4, "fall_faster": 1.5},
}
const DASH_TIME := 0.14
const SLOW_SLIDE := 110.0

var facing := 1.0
var _left_ground := 10.0
var _pressed := 10.0
var _used := 0
var _rising := false
var _dash_left := 0.0
var _can_dash := true
var _dash_way := Vector2.RIGHT
var _fall_speed := 0.0
var _ticks := 0


func _set_preset(value: String) -> void:
	preset = value
	for name in PRESETS.get(value, {}): set(name, PRESETS[value][name])


func _ready() -> void:
	# A project without these actions is played with the arrows and the space bar.
	for pair in [["left", &"ui_left"], ["right", &"ui_right"], ["up", &"ui_up"], ["down", &"ui_down"], ["jump", &"ui_accept"], ["dash", &"ui_focus_next"]]:
		if not InputMap.has_action(get(pair[0])): set(pair[0], pair[1])


# The feel brick asks: jumps and landings are said here, at the exact moment.
func feels_by_itself() -> bool:
	return true


func _physics_process(delta: float) -> void:
	var way := Vector2(Input.get_axis(left, right), Input.get_axis(up, down))
	if way.length() > 1.0: way = way.normalized()
	if absf(way.x) > 0.1: facing = signf(way.x)
	if _dash(way, delta): return
	if from_above:
		motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
		velocity = velocity.move_toward(way * speed, speed * delta / maxf(0.001, start_time if way != Vector2.ZERO else stop_time))
		move_and_slide()
		return
	var grounded := is_on_floor()
	_run(way.x, grounded, delta)
	_jump(grounded, delta)
	_go_around_corner(delta)
	_fall_speed = velocity.y
	move_and_slide()
	if is_on_floor() and not grounded:
		_used = 0
		_can_dash = true
		landed.emit(_fall_speed)
		if _fall_speed > 160.0: _feel("land", clampf(_fall_speed / 700.0, 0.5, 1.8))


func _run(way: float, grounded: bool, delta: float) -> void:
	var time := start_time if absf(way) > 0.1 and (way * velocity.x >= 0.0 or stop_time > start_time) else stop_time
	var change := speed * delta / maxf(0.001, time)
	velocity.x = move_toward(velocity.x, way * speed, change * (1.0 if grounded else air_control))


func _jump(grounded: bool, delta: float) -> void:
	var gravity := 2.0 * jump_height / (jump_time * jump_time) * _pull()
	var push := 2.0 * jump_height / jump_time
	_left_ground = 0.0 if grounded else _left_ground + delta
	_pressed = 0.0 if Input.is_action_just_pressed(jump) else _pressed + delta
	if grounded: _used = 0
	elif _used == 0 and _left_ground > edge_time: _used = 1
	var wall := wall_jump and is_on_wall_only()
	if _pressed <= early_jump:
		var from_ground := _left_ground <= edge_time and _used == 0
		if from_ground or wall or (_used > 0 and _used < jumps):
			# Starting half a step later than physics would, the top is the height asked for.
			velocity.y = -push + gravity * delta * 0.5
			if wall and not from_ground:
				velocity.x = get_wall_normal().x * speed * 1.1
				facing = signf(velocity.x)
			_feel("jump" if from_ground or wall else "double_jump")
			_used = 1 if wall else _used + 1
			_pressed = 10.0
			_left_ground = 10.0
			_rising = true
			jumped.emit()
			return
	if grounded: return
	# Letting go early makes a small jump.
	if _rising and not Input.is_action_pressed(jump) and velocity.y < 0.0:
		velocity.y *= 0.45
		_rising = false
	if velocity.y >= 0.0: _rising = false
	# The top of the jump lasts a little longer: time to aim.
	var weight := fall_faster if velocity.y > 0.0 else 1.0
	if absf(velocity.y) < push * 0.08 and Input.is_action_pressed(jump): weight = 0.75
	velocity.y = minf(velocity.y + gravity * weight * delta, push * 1.8)
	if wall and velocity.y > SLOW_SLIDE: velocity.y = SLOW_SLIDE


# The world may pull less, or more: an area of low gravity, a moon.
func _pull() -> float:
	var usual := float(ProjectSettings.get_setting("physics/2d/default_gravity", 980.0))
	_ticks += 1
	return 1.0 if usual <= 0.0 or _ticks < 4 else get_gravity().length() / usual


# A head that catches a corner by a few pixels slides around it.
func _go_around_corner(delta: float) -> void:
	if velocity.y >= 0.0 or corner <= 0.0: return
	var rise := Vector2(0, velocity.y * delta)
	if not test_move(global_transform, rise): return
	for distance in range(1, int(corner) + 1):
		for side: float in [-1.0, 1.0]:
			var moved := global_transform.translated(Vector2(distance * side, 0))
			if test_move(global_transform, Vector2(distance * side, 0)) or test_move(moved, rise): continue
			global_position.x += distance * side
			return


func _dash(way: Vector2, delta: float) -> bool:
	if dash_length <= 0.0: return false
	if _dash_left <= 0.0:
		if not _can_dash or not Input.is_action_just_pressed(dash): return false
		_dash_way = way.normalized() if way.length() > 0.2 else Vector2(facing, 0)
		_dash_left = DASH_TIME
		_can_dash = from_above
		_feel("dash")
		dashed.emit()
	_dash_left -= delta
	velocity = _dash_way * dash_length / DASH_TIME
	move_and_slide()
	if _dash_left <= 0.0: velocity = _dash_way * speed
	return true


# Nothing here needs the feel brick, and everything is better with it.
func _feel(moment: String, power := 1.0) -> void:
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.play(moment, self, power)
