extends Node
## Makes what happens in the game felt: a short stop, a shake, a squash, a flash,
## sparks, a word, a sound. One line for each moment:
##
## [codeblock]
## Feel.play("hit", enemy)              # what, and on whom
## Feel.play("explosion", bomb, 1.5)    # stronger
## Feel.play("coin", coin)              # several in a row climb a scale
## [/codeblock]
##
## With [member automatic], buttons, jumps and landings need no line at all.

## Each time something is played: clips and challenges listen to it.
signal played(moment: StringName, power: float, target: Node)

# freeze: seconds stopped. shake: 0 to 1. squash: wider, taller. flash: on the
# target. screen: over the whole screen. rumble: weak and strong motor, seconds.
const MOMENTS := {
	"hit": {"freeze": 0.05, "shake": 0.35, "squash": Vector2(0.35, -0.25), "flash": Color.WHITE, "sparks": ["spark", 10], "words": true, "sound": "hit", "rumble": [0.3, 0.5, 0.12]},
	"hurt": {"freeze": 0.09, "shake": 0.55, "squash": Vector2(-0.25, 0.3), "flash": Color("ff5a5a"), "screen": Color(1.0, 0.1, 0.1, 0.28), "sparks": ["spark", 8], "words": true, "sound": "hurt", "rumble": [0.5, 0.8, 0.22]},
	"jump": {"squash": Vector2(-0.22, 0.28), "sparks": ["dust", 5], "sound": "jump"},
	"land": {"shake": 0.08, "squash": Vector2(0.3, -0.24), "sparks": ["dust", 8], "sound": "land", "rumble": [0.15, 0.0, 0.06]},
	"step": {"sound": "step"},
	"dash": {"squash": Vector2(0.4, -0.2), "sparks": ["dust", 8], "zoom": 0.03, "sound": "dash"},
	"coin": {"squash": Vector2(0.3, 0.3), "sparks": ["star", 6], "sound": "coin", "climbs": true},
	"gem": {"squash": Vector2(0.4, 0.4), "sparks": ["star", 12], "sound": "gem", "climbs": true},
	"heal": {"flash": Color("7dffa0"), "sparks": ["heart", 7], "sound": "heal"},
	"power_up": {"shake": 0.15, "squash": Vector2(0.35, 0.5), "flash": Color("ffe45e"), "sparks": ["star", 18], "ring": true, "words": true, "zoom": 0.05, "sound": "power_up", "rumble": [0.4, 0.4, 0.3]},
	"shoot": {"shake": 0.14, "squash": Vector2(-0.2, 0.1), "sparks": ["spark", 4], "sound": "shoot", "rumble": [0.2, 0.1, 0.06]},
	"slash": {"shake": 0.12, "sound": "slash"},
	"explosion": {"freeze": 0.07, "shake": 0.9, "screen": Color(1.0, 0.95, 0.8, 0.35), "sparks": ["spark", 40], "smoke": 14, "ring": true, "words": true, "zoom": 0.06, "sound": "explosion", "rumble": [0.8, 1.0, 0.45]},
	"death": {"freeze": 0.12, "shake": 0.6, "slow": [0.25, 0.7], "flash": Color.WHITE, "sparks": ["spark", 22], "smoke": 6, "words": true, "zoom": 0.1, "sound": "punch", "rumble": [0.7, 1.0, 0.4]},
	"win": {"slow": [0.4, 0.8], "sparks": ["confetti", 70], "words": true, "zoom": 0.05, "sound": "win", "rumble": [0.4, 0.4, 0.5]},
	"lose": {"slow": [0.5, 0.9], "words": true, "sound": "lose"},
	"boing": {"squash": Vector2(-0.35, 0.55), "sparks": ["star", 5], "sound": "boing"},
	"splat": {"squash": Vector2(0.7, -0.55), "sparks": ["dust", 10], "shake": 0.15, "words": true, "sound": "splat"},
	"fart": {"squash": Vector2(0.3, -0.2), "smoke": 8, "shake": 0.1, "words": true, "sound": "fart"},
	"click": {"squash": Vector2(-0.08, -0.08), "sound": "click"},
	"hover": {"squash": Vector2(0.05, 0.05), "sound": "hover"},
	"error": {"shake": 0.1, "squash": Vector2(0.15, -0.1), "sound": "error"},
}
# A look multiplies the effects. The cartoon also has its own noises.
const LOOKS := {
	"punchy": {"squash": 0.8, "shake": 1.0, "freeze": 1.0, "words": false},
	"cartoon": {"squash": 1.7, "shake": 0.8, "freeze": 1.3, "words": true, "sounds": {"jump": "boing", "hurt": "uh_oh", "hit": "punch", "land": "squeak", "win": "ta_da", "lose": "sad_trombone", "error": "honk"}},
	"soft": {"squash": 0.5, "shake": 0.3, "freeze": 0.0, "words": false, "quiet": 0.5},
	"retro": {"squash": 0.0, "shake": 0.7, "freeze": 1.0, "words": false, "blocky": true},
}
const WORDS := {
	"en": {"hit": ["POW!", "BAM!", "WHACK!", "BONK!"], "hurt": ["OUCH!", "OOF!", "YIKES!"], "power_up": ["YEAH!", "MEGA!", "WOW!"], "explosion": ["KABOOM!", "BOOM!", "BADABOOM!"], "death": ["K.O.!", "SPLASH!", "BYE!"], "win": ["VICTORY!", "WOOHOO!", "GG!"], "lose": ["OOPS...", "SO CLOSE...", "NOPE."], "splat": ["SPLAT!", "SQUISH!"], "fart": ["Pffft...", "Excuse me.", "It was the dog."]},
	"fr": {"hit": ["PAF !", "BIM !", "VLAN !", "TOC !"], "hurt": ["AÏE !", "OUILLE !", "ARGH !"], "power_up": ["OUAIS !", "MÉGA !", "WAOUH !"], "explosion": ["BADABOUM !", "BOUM !", "KABOUM !"], "death": ["K.-O. !", "SPLATCH !", "CIAO !"], "win": ["VICTOIRE !", "YOUPI !", "BRAVO !"], "lose": ["OUPS...", "PRESQUE...", "RATÉ."], "splat": ["SPLOTCH !", "SCHPLAF !"], "fart": ["Prout...", "Pardon.", "C'est le chien."]},
}
const SCALE := [0, 2, 4, 7, 9, 12, 14, 16, 19, 21, 24]
const MAX_BURSTS := 24
const PLAYERS := 14
const FLASH_PAUSE := 0.34

## punchy, cartoon, soft or retro.
@export_enum("punchy", "cartoon", "soft", "retro") var look := "punchy"
## How strong everything is. 0 keeps only the sounds: some players need it.
@export_range(0.0, 2.0, 0.05) var strength := 1.0
## Words such as POW! Only the cartoon look shows them, unless this is on.
@export var words := false
## Flashes over the target and the screen. Never more than three each second.
@export var flashes := true
@export var sounds := true
@export_range(-40.0, 6.0, 0.5) var volume := -6.0
@export var rumble := true
@export_group("By itself")
## Buttons, jumps and landings are felt without any code.
@export var automatic := true
## Folder of the sounds: <moment>.res, .wav, .ogg or .mp3. Replace them freely.
@export_dir var sound_folder := "res://bricks/feel/sounds"

var _trauma := 0.0
var _zoom := 0.0
var _freeze := 0.0
var _slow := 0.0
var _slow_scale := 1.0
var _normal_scale := 1.0
var _our_scale := -1.0
var _noise := FastNoiseLite.new()
var _time := 0.0
var _camera: Node
var _camera_was := {}
var _springs := {}
var _flashing := {}
var _last_flash := -10.0
var _screen: ColorRect
var _voices: Array[AudioStreamPlayer] = []
var _loaded := {}
var _bursts: Array[Node] = []
var _pictures := {}
var _climb := {}
var _bodies := {}
var _random := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	# After the game, so that the camera and the sprites have moved.
	process_priority = 1000
	_noise.frequency = 2.6
	_noise.seed = 3
	for index in PLAYERS:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_voices.append(player)
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	_screen = ColorRect.new()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.color = Color.TRANSPARENT
	_screen.hide()
	layer.add_child(_screen)
	get_tree().node_added.connect(_on_node_added)
	if automatic: _adopt(get_tree().root)


# --- What a game calls ----------------------------------------------------------

## Play a moment. [param target] is what it happens to, [param power] how strong
## it is, and [param at] where, when it is not on the target.
func play(moment: StringName, target: Node = null, power := 1.0, at: Variant = null) -> void:
	var name := str(moment)
	var recipe: Dictionary = MOMENTS.get(name, {})
	var style: Dictionary = LOOKS[look]
	var force := power * strength
	if at == null and target != null and is_instance_valid(target): at = _place(target)
	if sounds: _sound(name, recipe, style, power)
	if force > 0.0:
		if recipe.has("shake"): shake(recipe.shake * power * style.shake)
		if recipe.has("freeze") and style.freeze > 0.0: freeze(recipe.freeze * minf(power, 2.0) * style.freeze)
		if recipe.has("slow"): slow(recipe.slow[0], recipe.slow[1])
		if recipe.has("zoom"): _zoom = maxf(_zoom, recipe.zoom * minf(force, 2.0))
		if recipe.has("squash") and target != null: squash(target, recipe.squash * power * style.squash)
		if recipe.has("flash") and target != null and flashes: _flash(target, recipe.flash)
		if recipe.has("screen") and flashes and not style.has("quiet"): _flash_screen(Color(recipe.screen, recipe.screen.a * minf(force, 1.4)))
		if at != null:
			if recipe.has("sparks"): burst(recipe.sparks[0], at, roundi(recipe.sparks[1] * minf(force, 2.5)))
			if recipe.has("ring"): burst("ring", at, 1)
			if recipe.has("smoke"): burst("smoke", at, roundi(recipe.smoke * minf(force, 2.0)))
			if recipe.get("words", false) and (words or style.words): say(_word(name), at, recipe.get("flash", Color("ffd23e")) if name != "hit" else Color("ffd23e"), minf(1.6, 0.8 + power * 0.3))
		if rumble and recipe.has("rumble"):
			for pad in Input.get_connected_joypads(): Input.start_joy_vibration(pad, minf(1.0, recipe.rumble[0] * force), minf(1.0, recipe.rumble[1] * force), recipe.rumble[2])
	played.emit(moment, power, target)


## Shake the camera, from 0 to 1. Several shakes add up, then calm down.
func shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount * strength)


## Stop the game for a very short time, so that a blow lands.
func freeze(seconds: float) -> void:
	_freeze = minf(0.25, maxf(_freeze, seconds * minf(1.0, strength)))


## Slow the game down, then let it come back.
func slow(time_scale := 0.3, seconds := 0.6) -> void:
	_slow_scale = clampf(time_scale, 0.05, 1.0)
	_slow = maxf(_slow, seconds)


## Squash and stretch: x is wider, y is taller. It bounces back by itself.
func squash(target: Node, amount: Vector2) -> void:
	var picture := _visual(target)
	if picture == null: return
	var key := picture.get_instance_id()
	if not _springs.has(key): _springs[key] = {"node": picture, "value": Vector2.ZERO, "speed": Vector2.ZERO, "base": picture.scale, "written": picture.scale, "shift": 0.0}
	var limited := (amount * strength).clamp(Vector2(-0.6, -0.6), Vector2(1.4, 1.4))
	_springs[key].value = limited if limited.length() > _springs[key].value.length() else _springs[key].value
	_springs[key].speed = Vector2.ZERO


## A word that pops up and floats away.
func say(text: String, at: Variant, color := Color("ffd23e"), size := 1.0) -> void:
	var label: Node
	var tween := create_tween()
	var side := _random.randf_range(-1.0, 1.0)
	if at is Vector3:
		label = Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.font_size = 96
		label.outline_size = 28
		# As large on the screen from near and from afar.
		label.fixed_size = true
		label.pixel_size = 0.00125 * size
		label.modulate = color
		label.outline_modulate = Color("201430")
		_world().add_child(label)
		label.global_position = at + Vector3(side * 0.3, 0.7, 0)
		label.scale = Vector3.ONE * 0.2
		tween.tween_property(label, "scale", Vector3.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(label, "global_position", label.global_position + Vector3(side * 0.4, 0.9, 0), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	else:
		label = Node2D.new()
		label.z_index = RenderingServer.CANVAS_ITEM_Z_MAX
		var text_label := Label.new()
		text_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		text_label.text = text
		text_label.add_theme_font_size_override("font_size", 44)
		text_label.add_theme_constant_override("outline_size", 14)
		text_label.add_theme_color_override("font_color", color)
		text_label.add_theme_color_override("font_outline_color", Color("201430"))
		label.add_child(text_label)
		_world().add_child(label)
		text_label.position = -text_label.get_minimum_size() / 2.0
		label.global_position = at + Vector2(side * 18, -34)
		label.scale = Vector2.ONE * 0.2
		label.rotation = side * 0.16
		tween.tween_property(label, "scale", Vector2.ONE * size * _pixel_size(), 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(label, "global_position", label.global_position + Vector2(side * 26, -58) * _pixel_size(), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	if label is Label3D: label.text = text
	tween.tween_property(label, "modulate:a", 0.0, 0.25)
	if label is Label3D: tween.parallel().tween_property(label, "outline_modulate:a", 0.0, 0.25)
	tween.tween_callback(label.queue_free)


## A burst of spark, star, heart, dust, smoke, confetti or ring.
func burst(kind: String, at: Variant, count := 12) -> void:
	_bursts = _bursts.filter(func(node): return is_instance_valid(node))
	if count <= 0 or _bursts.size() >= MAX_BURSTS: return
	var flat := not at is Vector3
	var unit := 55.0 * _pixel_size() if flat else 1.0
	var up := -1.0 if flat else 1.0
	var made: Node = CPUParticles2D.new() if flat else CPUParticles3D.new()
	# seconds, slowest, fastest, pull, size, how soon it slows down
	var settings: Array = {
		"spark": [0.5, 3.2, 8.5, -9.0, 0.17, 3.0], "ring": [0.32, 0.0, 0.0, 0.0, 4.2, 0.0], "star": [0.8, 1.8, 4.0, -4.5, 0.26, 2.0], "heart": [1.1, 0.9, 2.0, 1.2, 0.28, 1.2],
		"dust": [0.55, 0.7, 2.0, 0.6, 0.30, 3.5], "smoke": [1.0, 0.5, 1.7, 1.5, 0.75, 2.0], "confetti": [2.6, 4.5, 10.0, -7.0, 0.17, 2.6],
	}[kind]
	made.one_shot = true
	made.explosiveness = 0.94
	made.amount = count
	made.lifetime = settings[0]
	made.initial_velocity_min = settings[1] * unit
	made.initial_velocity_max = settings[2] * unit
	made.damping_min = settings[5] * unit * 0.6
	made.damping_max = settings[5] * unit
	made.spread = 180.0 if kind in ["spark", "star"] else (55.0 if kind == "confetti" else 80.0)
	made.direction = Vector2(0, -1) if flat else Vector3(0, 1, 0)
	made.gravity = Vector2(0, settings[3] * up * unit) if flat else Vector3(0, settings[3], 0)
	made.angle_max = 360.0
	made.angular_velocity_min = -260.0 if kind in ["star", "confetti"] else 0.0
	made.angular_velocity_max = 260.0 if kind in ["star", "confetti"] else 0.0
	var side: float = settings[4] * unit / (32.0 if flat else 1.0)
	made.scale_amount_min = side * 0.6
	made.scale_amount_max = side * 1.25
	var fading := Curve.new()
	for point in {"smoke": [[0.0, 0.5], [0.3, 1.0]], "dust": [[0.0, 0.5], [0.3, 1.0]], "ring": [[0.0, 0.1], [0.4, 0.8], [1.0, 1.0]]}.get(kind, [[0.0, 1.0], [0.6, 0.9], [1.0, 0.0]]): fading.add_point(Vector2(point[0], point[1]))
	made.scale_amount_curve = fading
	made.color = {"spark": Color("ffe9a0"), "star": Color("ffd23e"), "heart": Color("ff5d8f"), "dust": Color("d8c9b0", 0.75), "smoke": Color("8a8794", 0.7), "confetti": Color.WHITE, "ring": Color("fff6d8", 0.9)}[kind]
	if kind == "confetti":
		var papers := Gradient.new()
		papers.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
		papers.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
		papers.colors = PackedColorArray([Color("ff4d5e"), Color("ffd23e"), Color("4fd36b"), Color("4aa8ff"), Color("c06bff")])
		made.color_initial_ramp = papers
	if kind in ["smoke", "dust", "ring"]:
		var ramp := Gradient.new()
		ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
		made.color_ramp = ramp
	if flat: made.texture = _picture(kind)
	else:
		var quad := QuadMesh.new()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		material.billboard_keep_scale = true
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.albedo_texture = _picture(kind)
		quad.material = material
		made.mesh = quad
	_world().add_child(made)
	made.global_position = at
	if flat: made.z_index = 100
	made.emitting = true
	_bursts.append(made)
	made.finished.connect(made.queue_free)


## Give buttons and characters below this node their sounds and squashes.
func watch(node: Node) -> void:
	_adopt(node)


# --- Every frame ----------------------------------------------------------------

func _process(delta: float) -> void:
	# Our own effects do not slow down with the game.
	var real := delta / maxf(0.001, Engine.time_scale)
	_time += real
	_rule_time(real)
	_move_camera(real)
	_move_springs(minf(real, 0.05))
	_end_flashes(real)
	if automatic: _watch_bodies()


func _rule_time(real: float) -> void:
	_freeze = maxf(0.0, _freeze - real)
	_slow = maxf(0.0, _slow - real)
	var wanted := 1.0
	if _freeze > 0.0: wanted = 0.02
	elif _slow > 0.0: wanted = lerpf(_slow_scale, 1.0, clampf(1.0 - _slow / 0.25, 0.0, 1.0))
	if _our_scale < 0.0:
		if wanted >= 1.0: return
		_normal_scale = Engine.time_scale
	# Somebody else changed the speed meanwhile: that is now the normal one.
	elif not is_equal_approx(Engine.time_scale, _our_scale): _normal_scale = Engine.time_scale
	if wanted >= 1.0:
		Engine.time_scale = _normal_scale
		_our_scale = -1.0
		return
	Engine.time_scale = _normal_scale * wanted
	_our_scale = Engine.time_scale


func _move_camera(real: float) -> void:
	_trauma = maxf(0.0, _trauma - real * 1.7)
	_zoom = maxf(0.0, _zoom - real * 0.45)
	var camera: Node = get_viewport().get_camera_2d()
	if camera == null: camera = get_viewport().get_camera_3d()
	if _camera != null and (not is_instance_valid(_camera) or _camera != camera or (_trauma <= 0.0 and _zoom <= 0.0)): _release_camera()
	if camera == null or (_trauma <= 0.0 and _zoom <= 0.0): return
	if _camera == null:
		_camera = camera
		_camera_was = {"x": 0.0, "y": 0.0, "turn": 0.0, "zoom": 1.0, "shift": Vector2.ZERO}
	var power := _trauma * _trauma
	var x := _noise.get_noise_2d(_time * 22.0, 0.0) * power
	var y := _noise.get_noise_2d(_time * 22.0, 90.0) * power
	if LOOKS[look].has("blocky"):
		x = roundf(x * 6.0) / 6.0
		y = roundf(y * 6.0) / 6.0
	_push_camera({"x": x, "y": y, "turn": _noise.get_noise_2d(_time * 18.0, 180.0) * power, "zoom": 1.0 + _zoom})


# Only what we added is taken back: the camera of the game stays the game's.
func _push_camera(now: Dictionary) -> void:
	if _camera is Camera2D:
		_camera.zoom *= now.zoom / _camera_was.zoom
		now.shift = Vector2(now.x, now.y) * get_viewport().get_visible_rect().size.y * 0.075 / _camera.zoom
		_camera.offset += now.shift - _camera_was.shift
	else:
		_camera.h_offset += (now.x - _camera_was.x) * 0.55
		_camera.v_offset += (now.y - _camera_was.y) * 0.55
		_camera.rotation.z += (now.turn - _camera_was.turn) * 0.07
		_camera.fov = clampf(_camera.fov * _camera_was.zoom / now.zoom, 1.0, 179.0)
	_camera_was = now


func _release_camera() -> void:
	if is_instance_valid(_camera): _push_camera({"x": 0.0, "y": 0.0, "turn": 0.0, "zoom": 1.0})
	_camera = null


func _move_springs(real: float) -> void:
	for key in _springs.keys():
		var spring: Dictionary = _springs[key]
		var node: Node = spring.node if is_instance_valid(spring.node) else null
		if node == null:
			_springs.erase(key)
			continue
		# The game turned the sprite or resized it meanwhile: keep that change.
		if node.scale != spring.written: spring.base = _changed_base(spring.base, node.scale, spring.written)
		spring.speed += (-spring.value * 420.0 - spring.speed * 17.0) * real
		spring.value += spring.speed * real
		var ended: bool = spring.value.length() < 0.004 and spring.speed.length() < 0.05
		var factor: Vector2 = Vector2.ONE if ended else Vector2.ONE + spring.value.clamp(Vector2(-0.7, -0.7), Vector2(2, 2))
		if node is Node3D: node.scale = spring.base * Vector3(factor.x, factor.y, factor.x)
		else: node.scale = spring.base * factor
		if ended: node.scale = spring.base
		spring.written = node.scale
		# The feet stay on the ground.
		var shift: float = _bottom(node) * (1.0 - factor.y)
		if node is Control: pass
		elif node is Node3D: node.position.y += (shift - spring.shift) * spring.base.y
		else: node.position.y += (shift - spring.shift) * absf(spring.base.y)
		spring.shift = shift
		if ended: _springs.erase(key)


static func _changed_base(base: Variant, now: Variant, written: Variant) -> Variant:
	for axis in (3 if base is Vector3 else 2):
		if absf(written[axis]) > 0.0001: base[axis] *= now[axis] / written[axis]
	return base


static func _bottom(node: Node) -> float:
	if node is Sprite2D: return node.get_rect().end.y
	if node is AnimatedSprite2D and node.sprite_frames != null:
		var picture: Texture2D = node.sprite_frames.get_frame_texture(node.animation, node.frame)
		if picture != null: return picture.get_height() * 0.5 if node.centered else float(picture.get_height())
	if node is VisualInstance3D: return node.get_aabb().position.y
	return 0.0


# --- Flashes --------------------------------------------------------------------

func _flash(target: Node, color: Color) -> void:
	var picture := _visual(target)
	if picture == null: return
	var key := picture.get_instance_id()
	if _flashing.has(key):
		_flashing[key].left = 0.09
		return
	if picture is CanvasItem:
		_flashing[key] = {"node": picture, "left": 0.09, "was": picture.modulate}
		picture.modulate = Color(color.r * 5.0, color.g * 5.0, color.b * 5.0, picture.modulate.a)
		return
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.albedo_color = Color(color, 0.85)
	var painted := []
	for part in [picture] + picture.find_children("*", "GeometryInstance3D", true, false).slice(0, 24):
		if not part is GeometryInstance3D: continue
		painted.append([part, part.material_overlay])
		part.material_overlay = paint
	_flashing[key] = {"node": picture, "left": 0.09, "painted": painted}


func _end_flashes(real: float) -> void:
	for key in _flashing.keys():
		var flash: Dictionary = _flashing[key]
		flash.left -= real
		if flash.left > 0.0: continue
		_flashing.erase(key)
		if flash.has("was") and is_instance_valid(flash.node): flash.node.modulate = flash.was
		for part in flash.get("painted", []):
			if is_instance_valid(part[0]): part[0].material_overlay = part[1]
	if _screen.visible:
		_screen.color.a = maxf(0.0, _screen.color.a - real * 1.5)
		_screen.visible = _screen.color.a > 0.0


# Quick flashes over a whole screen can make some people ill.
func _flash_screen(color: Color) -> void:
	if _time - _last_flash < FLASH_PAUSE: return
	_last_flash = _time
	_screen.color = Color(color, minf(color.a, 0.45))
	_screen.show()


# --- Sounds ---------------------------------------------------------------------

func _sound(name: String, recipe: Dictionary, style: Dictionary, power: float) -> void:
	var file: String = style.get("sounds", {}).get(name, recipe.get("sound", name))
	var stream := _stream(file)
	if stream == null: stream = _stream(recipe.get("sound", name))
	if stream == null: return
	var pitch := 1.0
	if recipe.get("climbs", false):
		var climb: Dictionary = _climb.get(name, {"at": -10.0, "step": -1})
		climb.step = mini(climb.step + 1, SCALE.size() - 1) if _time - climb.at < 0.9 else 0
		climb.at = _time
		_climb[name] = climb
		pitch = pow(2.0, SCALE[climb.step] / 12.0)
	var free := _voices.filter(func(player): return not player.playing)
	var player: AudioStreamPlayer = free[0] if not free.is_empty() else _voices[0]
	player.stream = stream
	player.pitch_scale = pitch
	player.volume_db = volume + linear_to_db(clampf(0.7 + power * 0.3, 0.3, 1.6)) - (6.0 if style.has("quiet") else 0.0)
	player.play()


func _stream(name: String) -> AudioStream:
	if _loaded.has(name): return _loaded[name]
	var found: AudioStream = null
	for kind in ["res", "tres", "wav", "ogg", "mp3"]:
		var path := sound_folder.path_join("%s.%s" % [name, kind])
		if ResourceLoader.exists(path):
			found = load(path)
			break
	_loaded[name] = found
	return found


# --- By itself ------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if automatic and (node is BaseButton or node is CharacterBody2D or node is CharacterBody3D): _adopt_one(node)


func _adopt(from: Node) -> void:
	for kind in ["BaseButton", "CharacterBody2D", "CharacterBody3D"]:
		for node in from.find_children("*", kind, true, false): _adopt_one(node)
	_adopt_one(from)


func _adopt_one(node: Node) -> void:
	if node.has_meta("no_feel") or node.has_meta("has_feel"): return
	if node is BaseButton:
		node.set_meta("has_feel", true)
		node.mouse_entered.connect(func() -> void:
			if not node.disabled: play("hover", node))
		node.focus_entered.connect(func() -> void: play("hover", node))
		node.pressed.connect(func() -> void: play("click", node))
	elif node is CharacterBody2D or node is CharacterBody3D:
		node.set_meta("has_feel", true)
		_bodies[node.get_instance_id()] = {"node": node, "floor": true, "fall": 0.0, "air": 0.0}


# A body that leaves the ground upwards has jumped; one that finds it has landed.
func _watch_bodies() -> void:
	if get_tree().paused: return
	for key in _bodies.keys():
		var body: Dictionary = _bodies[key]
		if not is_instance_valid(body.node):
			_bodies.erase(key)
			continue
		var node: Node = body.node
		if not node.is_inside_tree() or not node.can_process(): continue
		var flat := node is CharacterBody2D
		if flat and node.motion_mode == CharacterBody2D.MOTION_MODE_FLOATING: continue
		var up: float = -node.velocity.y if flat else node.velocity.y
		var unit := 55.0 if flat else 1.0
		var ground: bool = node.is_on_floor()
		# Bodies with their own moments, such as the movement brick, say it themselves.
		if ground != body.floor and not node.has_method("feels_by_itself"):
			if not ground and up > 1.5 * unit: play("jump", node)
			elif ground and body.air > 0.12 and body.fall > 3.0 * unit: play("land", node, clampf(body.fall / (10.0 * unit), 0.6, 1.8))
		body.air = 0.0 if ground else body.air + get_process_delta_time()
		body.fall = 0.0 if ground else maxf(body.fall, -up)
		body.floor = ground


# --- Small helpers --------------------------------------------------------------

# What is seen of a node. The body itself is never scaled: physics hates it.
func _visual(target: Node) -> Node:
	if target == null or not is_instance_valid(target): return null
	if target is CollisionObject2D or target is CollisionObject3D:
		for kind in (["AnimatedSprite2D", "Sprite2D", "Polygon2D"] if target is CollisionObject2D else []):
			var found := target.find_children("*", kind, true, false)
			if not found.is_empty(): return found[0]
		for child in target.get_children():
			if child is VisualInstance3D or (child is Node3D and not child is CollisionShape3D and not child is Camera3D and not child is RayCast3D and not child is SpringArm3D and not child.find_children("*", "VisualInstance3D", true, false).is_empty()): return child
			if child is Node2D and not child is CollisionShape2D and not child is CollisionPolygon2D and not child is Camera2D and not child is RayCast2D: return child
		return null
	if target is Control:
		target.pivot_offset = target.size / 2.0
		return target
	return target if target is Node2D or target is Node3D else null


func _place(target: Node) -> Variant:
	if target is Node3D or target is Node2D: return target.global_position
	if target is Control: return target.get_global_transform_with_canvas() * (target.size / 2.0) if target.get_canvas_layer_node() == null else null
	return null


func _world() -> Node:
	var scene := get_tree().current_scene
	return scene if scene != null else get_tree().root


# In 2D, effects keep the same size on the screen whatever the zoom.
func _pixel_size() -> float:
	var camera := get_viewport().get_camera_2d()
	var size := clampf(get_viewport().get_visible_rect().size.y / 648.0, 0.25, 4.0)
	return size / camera.zoom.x if camera != null else size


func _word(moment: String) -> String:
	var known: Dictionary = WORDS.get(TranslationServer.get_locale().left(2), WORDS.en)
	var choices: Array = known.get(moment, ["!"])
	return choices[_random.randi() % choices.size()]


# Shapes drawn once, white, so that the colour of the burst paints them.
func _picture(kind: String) -> Texture2D:
	if LOOKS[look].has("blocky"): kind = "confetti"
	if kind == "smoke": kind = "dust"
	if _pictures.has(kind): return _pictures[kind]
	var image := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var p := Vector2(x - 15.5, 15.5 - y) / 15.5
			var alpha := 0.0
			match kind:
				"spark": alpha = clampf((1.0 - p.length()) * 2.2, 0.0, 1.0)
				"dust": alpha = smoothstep(1.0, 0.25, p.length())
				"ring": alpha = smoothstep(0.13, 0.0, absf(p.length() - 0.84))
				"confetti": alpha = 1.0 if absf(p.x) < 0.9 and absf(p.y) < 0.55 else 0.0
				"star":
					# One tenth of the star, folded over itself: a line from a tip to a hollow.
					var angle := absf(fposmod(atan2(p.x, p.y) + TAU / 10.0, TAU / 5.0) - TAU / 10.0)
					var side := Vector2.from_angle(TAU / 10.0) * 0.46 - Vector2(0.98, 0.0)
					alpha = clampf(side.normalized().cross(Vector2.from_angle(angle) * p.length() - Vector2(0.98, 0.0)) * 14.0 + 0.5, 0.0, 1.0)
				"heart":
					var q := Vector2(p.x * 1.25, p.y * 1.2 + 0.12)
					var edge := pow(q.x * q.x + q.y * q.y - 0.75, 3.0) - q.x * q.x * q.y * q.y * q.y
					alpha = clampf(-edge * 40.0, 0.0, 1.0)
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	_pictures[kind] = ImageTexture.create_from_image(image)
	return _pictures[kind]
