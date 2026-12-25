extends SpringArm3D
## A camera that follows from behind and does not go through walls. The mouse or
## the right stick turns it. Give it the character as parent.

@export_range(0.5, 40.0, 0.5) var smooth := 14.0
@export_range(0.05, 2.0, 0.05) var mouse_speed := 0.25
@export_range(0.5, 8.0, 0.1) var stick_speed := 3.0
## Hide the pointer while playing. Escape gives it back.
@export var hold_mouse := false
@export var height := 1.4

var _turn := Vector2(0.0, -0.32)
var _target: Node3D


func _ready() -> void:
	top_level = true
	_target = get_parent()
	if _target is CollisionObject3D: add_excluded_object(_target.get_rid())
	global_position = _target.global_position + Vector3.UP * height
	if hold_mouse: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED: _look(-event.relative * mouse_speed * 0.01)
	elif event.is_action_pressed("ui_cancel"): Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif hold_mouse and event is InputEventMouseButton and event.pressed: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _look(by: Vector2) -> void:
	_turn += by
	_turn.y = clampf(_turn.y, -1.3, 0.5)


func _physics_process(delta: float) -> void:
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.2: _look(-stick * stick_speed * delta)
	rotation = Vector3(_turn.y, _turn.x, 0)
	# The camera follows a jump more slowly than a run: the ground stays in sight.
	var wanted := _target.global_position + Vector3.UP * height
	var near := 1.0 - exp(-smooth * delta)
	global_position.x = lerpf(global_position.x, wanted.x, near)
	global_position.z = lerpf(global_position.z, wanted.z, near)
	global_position.y = lerpf(global_position.y, wanted.y, 1.0 - exp(-smooth * 0.45 * delta))
