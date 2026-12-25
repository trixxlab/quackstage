extends RefCounted
# How the party brick finds and measures what is seen of a character: a sprite, a
# mesh or an animated model, without knowing how it was made.


# --- Measuring ------------------------------------------------------------------

# What is seen of a character: never the body itself, physics hates being scaled.
static func visual(body: Node) -> Node:
	for child in body.get_children():
		if child is Sprite2D or child is AnimatedSprite2D or child is Polygon2D or child is VisualInstance3D: return child
	for child in body.get_children():
		if child is Camera3D or child is CollisionShape3D or child is RayCast3D or child is SpringArm3D: continue
		if child is Node3D and not child.find_children("*", "VisualInstance3D", true, false).is_empty(): return child
		if child is Node2D and not child.find_children("*", "Sprite2D", true, false).is_empty(): return child
		if child is Node2D and not child.find_children("*", "AnimatedSprite2D", true, false).is_empty(): return child
	if body is CollisionObject2D or body is CollisionObject3D: return null
	return body if body is Sprite2D or body is AnimatedSprite2D or body is VisualInstance3D else null


# The box around everything that is seen, in the space of `seen`.
static func box_3d(seen: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for part in [seen] + seen.find_children("*", "VisualInstance3D", true, false):
		if not part is GeometryInstance3D or part is CPUParticles3D or part is GPUParticles3D or part is Label3D or part.has_meta("party"): continue
		var place := Transform3D.IDENTITY
		var up: Node = part
		while up != seen and up is Node3D:
			place = up.transform * place
			up = up.get_parent()
		var its: AABB = place * part.get_aabb()
		box = its if first else box.merge(its)
		first = false
	return box if not first else AABB(Vector3(-0.4, 0, -0.4), Vector3(0.8, 1.7, 0.8))


static func box_2d(seen: Node2D) -> Rect2:
	if seen is Sprite2D and seen.texture != null: return seen.get_rect()
	if seen is AnimatedSprite2D and seen.sprite_frames != null:
		var picture: Texture2D = seen.sprite_frames.get_frame_texture(seen.animation, seen.frame)
		if picture != null: return Rect2(seen.offset - (picture.get_size() / 2.0 if seen.centered else Vector2.ZERO), picture.get_size())
	if seen is Polygon2D and not seen.polygon.is_empty():
		var box := Rect2(seen.polygon[0], Vector2.ZERO)
		for point in seen.polygon: box = box.expand(point)
		return box
	for child in seen.get_children():
		if child is Sprite2D or child is AnimatedSprite2D or child is Polygon2D: return child.transform * box_2d(child)
	return Rect2(-24, -36, 48, 72)


static func bottom(seen: Node) -> float:
	return box_3d(seen).position.y if seen is Node3D else box_2d(seen).end.y


static func head_bone(body: Node) -> Array:
	for skeleton: Skeleton3D in body.find_children("*", "Skeleton3D", true, false):
		for bone in skeleton.get_bone_count():
			var name := skeleton.get_bone_name(bone).to_lower()
			if "head" in name and not "end" in name.get_slice("head", 1) and not "top" in name: return [skeleton, bone]
	return []


# A node somebody called Head. The one that holds a camera is a neck, not a head.
static func head_node(body: Node) -> Node:
	for node in body.find_children("*", "", true, false):
		var name := str(node.name).to_lower()
		if not (name.begins_with("head") or name.begins_with("tete") or name.begins_with("tête")): continue
		if (node is VisualInstance3D or node is Sprite2D or node is AnimatedSprite2D or node is Polygon2D or (node is Node3D and not node is CollisionShape3D)) and node.find_children("*", "Camera3D", true, false).is_empty() and not node is CollisionObject3D: return node
	return null


static func has_head(body: Node) -> bool:
	return not head_bone(body).is_empty() or head_node(body) != null


# --- Changing -------------------------------------------------------------------

# Each of these answers with what undoes it.
static func resize(seen: Node, factor: float) -> Callable:
	_grow(seen, factor)
	return func() -> void:
		if is_instance_valid(seen): _grow(seen, 1.0 / factor)


static func _grow(seen: Node, factor: float) -> void:
	# The feet stay where they are.
	seen.position.y += bottom(seen) * seen.scale.y * (1.0 - factor)
	seen.scale *= factor


static func swell_heads(body: Node, factor: float) -> Array:
	var bone := head_bone(body)
	if not bone.is_empty():
		var swelling := BigHead.new()
		swelling.bone = bone[1]
		swelling.factor = factor
		bone[0].add_child(swelling)
		return [func() -> void:
			if is_instance_valid(swelling): swelling.queue_free()]
	var head := head_node(body)
	return [resize(head, factor)] if head != null else []


class BigHead extends SkeletonModifier3D:
	var bone := 0
	var factor := 2.0

	# After the animation, so that no pose undoes it.
	func _process_modification_with_delta(_delta: float) -> void:
		var skeleton := get_skeleton()
		if skeleton != null: skeleton.set_bone_pose_scale(bone, skeleton.get_bone_pose_scale(bone) * factor)


# --- Building -------------------------------------------------------------------

static func paint(color: Color) -> StandardMaterial3D:
	var made := StandardMaterial3D.new()
	made.albedo_color = color
	made.roughness = 0.35
	return made


static func ball(radius: float, color: Color, flat := 1.0) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 20
	mesh.rings = 10
	mesh.material = paint(color)
	var made := MeshInstance3D.new()
	made.mesh = mesh
	made.scale.z = flat
	made.set_meta("party", true)
	return made
