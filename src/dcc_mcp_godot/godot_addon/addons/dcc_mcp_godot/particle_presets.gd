@tool
extends RefCounted
# Particle settings that look right in 2D and in 3D. Everything is written once,
# in metres and with Y up; a 2D node gets the same movement in pixels, Y down.

const PIXELS_PER_METRE := 50.0
const TEXTURE_PIXELS := 64
const STREAK_PIXELS := 8

# velocity, size: [smallest, largest]. box, ball: where particles are born.
# colors: along the life. curve: size along the life. stretch: length / width,
# for drops and sparks that follow their own path.
const PRESETS := {
	"fire": {"amount": 48, "life": 0.9, "up": Vector3.UP, "spread": 14.0, "velocity": [1.1, 2.1], "gravity": Vector3(0, 1.0, 0), "ball": 0.22, "size": [0.35, 0.7], "curve": [0.5, 1.0, 0.15], "colors": ["#ffd76a99", "#ff8a1f88", "#d8300a00"], "glow": true, "turbulence": 0.6, "uneven": 0.35},
	"smoke": {"amount": 32, "life": 2.8, "up": Vector3.UP, "spread": 18.0, "velocity": [0.4, 0.9], "gravity": Vector3(0, 0.25, 0), "ball": 0.2, "size": [0.6, 1.1], "curve": [0.4, 0.8, 1.6], "colors": ["#77777700", "#6e6e6e99", "#8c8c8c00"], "damping": 0.15, "spin": 25.0, "turbulence": 0.4},
	"sparks": {"amount": 40, "life": 0.7, "up": Vector3.UP, "spread": 65.0, "velocity": [2.6, 5.2], "gravity": Vector3(0, -9.8, 0), "size": [0.03, 0.06], "curve": [1.0, 0.8, 0.0], "colors": ["#fffbe0", "#ffc04a", "#ff5a1400"], "glow": true, "stretch": 6.0},
	"explosion": {"amount": 70, "life": 0.8, "up": Vector3.UP, "spread": 180.0, "velocity": [2.5, 7.0], "gravity": Vector3(0, 0.6, 0), "ball": 0.15, "size": [0.5, 1.2], "curve": [0.5, 1.0, 1.2], "colors": ["#fff3b8", "#ff8a1f", "#6b3a2acc", "#40383800"], "damping": 7.0, "uneven": 0.55, "burst": true},
	"dust": {"amount": 22, "life": 0.8, "up": Vector3.UP, "spread": 80.0, "velocity": [0.8, 1.8], "gravity": Vector3(0, 0.1, 0), "box": Vector3(0.3, 0.02, 0.3), "size": [0.25, 0.5], "curve": [0.5, 1.0, 1.3], "colors": ["#c9b79c99", "#c9b79c66", "#c9b79c00"], "damping": 2.5, "burst": true},
	"rain": {"amount": 700, "life": 1.2, "up": Vector3.DOWN, "spread": 1.5, "velocity": [11.0, 13.0], "gravity": Vector3(0, -4.0, 0), "box": Vector3(9, 0.1, 9), "size": [0.015, 0.025], "colors": ["#b9d4ff77", "#b9d4ff77"], "stretch": 22.0, "warm": true},
	"snow": {"amount": 500, "life": 8.0, "up": Vector3.DOWN, "spread": 12.0, "velocity": [0.8, 1.3], "gravity": Vector3(0, -0.35, 0), "box": Vector3(9, 0.1, 9), "size": [0.04, 0.09], "colors": ["#ffffff00", "#ffffffee", "#ffffff00"], "turbulence": 0.5, "drift": 0.06, "warm": true},
	"magic": {"amount": 60, "life": 1.6, "up": Vector3.UP, "spread": 30.0, "velocity": [0.3, 0.8], "gravity": Vector3(0, 0.4, 0), "ball": 0.6, "size": [0.05, 0.13], "curve": [0.0, 1.0, 0.0], "colors": ["#8ff6ff", "#a77dff", "#ff6bd600"], "glow": true, "turbulence": 1.4},
	"confetti": {"amount": 90, "life": 3.2, "up": Vector3.UP, "spread": 45.0, "velocity": [5.0, 9.0], "gravity": Vector3(0, -6.0, 0), "size": [0.09, 0.15], "colors": ["#ffffff", "#ffffff", "#ffffff00"], "damping": 2.2, "spin": 420.0, "turbulence": 0.9, "flat": true, "rainbow": true, "burst": true},
	"splash": {"amount": 40, "life": 0.7, "up": Vector3.UP, "spread": 38.0, "velocity": [2.4, 4.6], "gravity": Vector3(0, -11.0, 0), "box": Vector3(0.2, 0.02, 0.2), "size": [0.06, 0.14], "curve": [1.0, 0.8, 0.3], "colors": ["#e8f7ff", "#9fd4ff", "#9fd4ff00"], "burst": true},
}


# Without a shape to draw, 3D particles are simulated but never seen.
static func make_visible(node: Node, preset := {}) -> void:
	if node is GPUParticles3D:
		if node.draw_pass_1 == null or not preset.is_empty(): node.draw_pass_1 = _quad(preset)
	elif node is GPUParticles2D and not preset.is_empty():
		node.texture = _square(preset) if preset.get("flat", false) else _soft_texture(preset.get("stretch", 1.0))


# What the process material and the node receive, in the units of this node.
static func values(name: String, is_3d: bool, size := 1.0) -> Dictionary:
	var preset: Dictionary = PRESETS[name]
	var unit := size * (1.0 if is_3d else PIXELS_PER_METRE)
	var material := {
		"direction": _turned(preset.up, is_3d), "spread": preset.spread, "gravity": _turned(preset.gravity, is_3d) * unit,
		"initial_velocity_min": preset.velocity[0] * unit, "initial_velocity_max": preset.velocity[1] * unit,
		"damping_min": preset.get("damping", 0.0) * unit * 0.6, "damping_max": preset.get("damping", 0.0) * unit,
		"angular_velocity_min": -preset.get("spin", 0.0), "angular_velocity_max": preset.get("spin", 0.0),
		"angle_min": 0.0, "angle_max": 360.0 if preset.has("spin") else 0.0,
		"hue_variation_min": -1.0 if preset.has("rainbow") else 0.0, "hue_variation_max": 1.0 if preset.has("rainbow") else 0.0,
		"turbulence_enabled": preset.has("turbulence"),
		"lifetime_randomness": preset.get("uneven", 0.0),
		"color_ramp": _ramp(preset), "scale_curve": _curve(preset),
		"particle_flag_disable_z": not is_3d, "particle_flag_align_y": preset.has("stretch"),
	}
	# A quad is one metre wide, a 2D texture as many pixels as it has.
	var side := size if is_3d else unit / (STREAK_PIXELS if preset.has("stretch") else TEXTURE_PIXELS)
	material.scale_min = preset.size[0] * side
	material.scale_max = preset.size[1] * side
	if preset.has("turbulence"):
		material.turbulence_noise_strength = preset.turbulence
		# It acts on every step: over a long life, a little is already a lot.
		material.turbulence_influence_min = 0.03 * preset.get("drift", 1.0)
		material.turbulence_influence_max = 0.12 * preset.get("drift", 1.0)
	if preset.has("rainbow"): material.color = Color("#ff4d5e")
	if preset.has("ball"):
		material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		material.emission_sphere_radius = preset.ball * unit
	elif preset.has("box"):
		material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		material.emission_box_extents = preset.box * unit
	else: material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	var burst: bool = preset.get("burst", false)
	var on_node := {"amount": preset.amount, "lifetime": preset.life, "one_shot": burst, "explosiveness": 0.95 if burst else 0.0, "preprocess": preset.life if preset.has("warm") else 0.0}
	if is_3d: on_node.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY if preset.has("stretch") else GPUParticles3D.TRANSFORM_ALIGN_DISABLED
	return {"material": material, "node": on_node}


static func apply_look(node: Node, name: String) -> void:
	var preset: Dictionary = PRESETS[name]
	make_visible(node, preset)
	if node is GPUParticles3D:
		var reach: float = (preset.velocity[1] * preset.life + 1.0) * 1.5
		node.visibility_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2)
		return
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD if preset.get("glow", false) else CanvasItemMaterial.BLEND_MODE_MIX
	node.material = material


static func _turned(value: Vector3, is_3d: bool) -> Vector3:
	return value if is_3d else Vector3(value.x, -value.y, 0)


static func _ramp(preset: Dictionary) -> GradientTexture1D:
	var gradient := Gradient.new()
	var count: int = preset.colors.size()
	gradient.colors = PackedColorArray(preset.colors.map(func(text): return Color(text)))
	gradient.offsets = PackedFloat32Array(range(count).map(func(index): return index / float(count - 1)))
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


static func _curve(preset: Dictionary) -> CurveTexture:
	if not preset.has("curve"): return null
	var curve := Curve.new()
	curve.max_value = 2.0
	for index in 3: curve.add_point(Vector2([0.0, 0.35, 1.0][index], preset.curve[index]))
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture


static func _quad(preset: Dictionary) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(1, preset.get("stretch", 1.0))
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	# Without this, colours written as #ff8a1f come out pale.
	material.vertex_color_is_srgb = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	if not preset.get("flat", false): material.albedo_texture = _soft_texture()
	if preset.get("glow", false): material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	# The node itself turns the drops along their path: see transform_align.
	material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if preset.has("stretch") else BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	quad.material = material
	return quad


static func _soft_texture(stretch := 1.0) -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	texture.width = TEXTURE_PIXELS if stretch == 1.0 else STREAK_PIXELS
	texture.height = roundi(texture.width * stretch)
	return texture


static func _square(_preset: Dictionary) -> GradientTexture2D:
	var texture := GradientTexture2D.new()
	texture.gradient = Gradient.new()
	texture.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE])
	texture.width = TEXTURE_PIXELS
	texture.height = TEXTURE_PIXELS * 5 / 8
	return texture
