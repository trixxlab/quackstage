extends "res://addons/dcc_mcp_godot/check_base.gd"
# Finds animations that move nothing, that jump when they loop, or whose feet
# slide, and tells the speed at which a walk was made to be used.

const SOURCES := ["tscn", "glb", "gltf", "fbx", "blend", "dae"]
const CYCLES := "(?i)(?:^|[^a-z])(idle|walk|walking|run|running|jog|sprint|swim|fly|crawl|marche|course)(?:$|[^a-z])"
const STEPS := "(?i)(?:^|[^a-z])(walk|walking|run|running|jog|sprint|marche|course)(?:$|[^a-z])"
const PASSAGES := "(?i)(start|stop|end|_to_|turn|attack|jump|land|fall|die|death|hit)"
const FEET := "(?i)(foot|ankle|pied)"
const SAMPLE_S := 1.0 / 30.0
const MAX_ANIMATIONS := 400

var _cycles := RegEx.create_from_string(CYCLES)
var _steps := RegEx.create_from_string(STEPS)
var _passages := RegEx.create_from_string(PASSAGES)
var _feet := RegEx.create_from_string(FEET)
var _seen := {}
var _speeds := []
# Many games turn loops on in their code: then it is only worth a remark.
var _loops_in_code := false


func run() -> void:
	_loops_in_code = files_of(["gd"]).any(func(path): return "loop_mode" in text_of(path))
	for path in files_of(SOURCES):
		if out_of_time() or _seen.size() > MAX_ANIMATIONS: break
		if not job.paths.is_empty() and not job.paths.any(func(wanted): return path == wanted or path.begins_with(wanted.trim_suffix("/") + "/")): continue
		var packed := ResourceLoader.load(path) as PackedScene
		var scene := packed.instantiate() if packed != null else null
		if scene == null: continue
		_visit(path, scene, scene)
		scene.free()
	facts.walk_speeds = _speeds
	facts.animations = _seen.size()
	if log_capture != null: log_capture.drain()


func _visit(path: String, scene: Node, node: Node) -> void:
	if node == scene or node.owner == scene:
		if node is AnimationPlayer: _check_player(path, scene, node)
		elif node is AnimationTree: _check_tree(path, scene, node)
	for child in node.get_children(): _visit(path, scene, child)


func _check_player(path: String, scene: Node, player: AnimationPlayer) -> void:
	var base := player.get_node_or_null(player.root_node)
	if base == null: return
	var where := str(scene.get_path_to(player))
	for name in player.get_animation_list():
		var animation := player.get_animation(name)
		_check_tracks(path, where, name, animation, base)
		if _seen.has(animation.get_instance_id()) or name == "RESET": continue
		_seen[animation.get_instance_id()] = true
		if animation.get_track_count() == 0:
			add("empty_animation", path, 0, [name], where)
			continue
		_check_loop(path, where, name, animation)
		if _steps.search(name) != null and _passages.search(name) == null: _check_feet(path, where, name, animation, base, scene)


func _check_tracks(path: String, where: String, name: String, animation: Animation, base: Node) -> void:
	var broken := PackedStringArray()
	for track in animation.get_track_count():
		if animation.track_is_enabled(track) and not _track_works(animation, track, base): broken.append(str(animation.track_get_path(track)))
	if not broken.is_empty(): add("broken_track", path, 0, [name, broken.size(), animation.get_track_count(), broken[0]], where, "error" if broken.size() == animation.get_track_count() else "")


static func _track_works(animation: Animation, track: int, base: Node) -> bool:
	var target := animation.track_get_path(track)
	var node := base.get_node_or_null(NodePath(target.get_concatenated_names()))
	if node == null: return false
	match animation.track_get_type(track):
		Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D:
			if target.get_subname_count() > 0: return node is Skeleton3D and node.find_bone(target.get_subname(0)) >= 0
		Animation.TYPE_BLEND_SHAPE:
			return node is MeshInstance3D and node.find_blend_shape_by_name(target.get_subname(0)) >= 0
		Animation.TYPE_VALUE, Animation.TYPE_BEZIER:
			return target.get_subname_count() == 0 or str(target.get_subname(0)) in node
		Animation.TYPE_METHOD:
			for key in animation.track_get_key_count(track):
				if not node.has_method(animation.method_track_get_name(track, key)): return false
	return true


# --- Loops ----------------------------------------------------------------------

func _check_loop(path: String, where: String, name: String, animation: Animation) -> void:
	var worst := 0.0
	var worst_track := ""
	for track in animation.get_track_count():
		if animation.track_get_key_count(track) < 3: continue
		var jump := _jump(animation, track)
		if jump > worst:
			worst = jump
			worst_track = str(animation.track_get_path(track))
	if animation.loop_mode == Animation.LOOP_LINEAR:
		if worst > 1.0: add("loop_jump", path, 0, [name, worst_track], where)
	elif animation.loop_mode == Animation.LOOP_NONE and worst <= 1.0 and _cycles.search(name) != null and _passages.search(name) == null: add("no_loop", path, 0, [name], where, "info" if _loops_in_code else "")


# More than 1 when the end and the start of a track are plainly apart: more
# than any step inside the animation, and enough to be seen.
static func _jump(animation: Animation, track: int) -> float:
	var type := animation.track_get_type(track)
	var visible := 0.0
	match type:
		Animation.TYPE_ROTATION_3D: visible = deg_to_rad(6.0)
		Animation.TYPE_POSITION_3D, Animation.TYPE_VALUE: visible = -1.0
		_: return 0.0
	var last = _value_at(animation, track, animation.length)
	var first = _value_at(animation, track, 0.0)
	if typeof(first) != typeof(last) or typeof(first) not in [TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_QUATERNION]: return 0.0
	# A value that steps from key to key is meant to jump.
	if type == Animation.TYPE_VALUE and (animation.value_track_get_update_mode(track) == Animation.UPDATE_DISCRETE or animation.track_get_interpolation_type(track) == Animation.INTERPOLATION_NEAREST): return 0.0
	var before = first
	var largest := 0.0
	var span := 0.0
	var steps := clampi(ceili(animation.length / SAMPLE_S), 4, 120)
	for index in range(1, steps + 1):
		var value = _value_at(animation, track, animation.length * index / steps * 0.999)
		largest = maxf(largest, _gap(before, value))
		span = maxf(span, _gap(first, value))
		before = value
	if visible < 0: visible = maxf(span * 0.08, 0.001)
	return _gap(first, last) / maxf(visible, largest * 2.5)


static func _value_at(animation: Animation, track: int, time: float):
	match animation.track_get_type(track):
		Animation.TYPE_ROTATION_3D: return animation.rotation_track_interpolate(track, time)
		Animation.TYPE_POSITION_3D: return animation.position_track_interpolate(track, time)
	return animation.value_track_interpolate(track, time)


static func _gap(left, right) -> float:
	if left is Quaternion: return left.normalized().angle_to(right.normalized())
	return absf(left - right) if left is float else left.distance_to(right)


# --- Feet -----------------------------------------------------------------------

# In place, the foot on the ground goes backwards at the speed the character
# should move. With root motion it stays where it is.
func _check_feet(path: String, where: String, name: String, animation: Animation, base: Node, scene: Node) -> void:
	var skeleton: Skeleton3D
	var tracks := {}
	for track in animation.get_track_count():
		var target := animation.track_get_path(track)
		if target.get_subname_count() == 0: continue
		var node := base.get_node_or_null(NodePath(target.get_concatenated_names()))
		if not node is Skeleton3D: continue
		skeleton = node
		tracks[[node.find_bone(target.get_subname(0)), animation.track_get_type(track)]] = track
	if skeleton == null: return
	var feet := []
	for bone in skeleton.get_bone_count():
		if _feet.search(skeleton.get_bone_name(bone)) != null and tracks.has([bone, Animation.TYPE_ROTATION_3D]): feet.append(bone)
	# Keep the end of each leg: what touches the ground.
	feet = feet.filter(func(bone): return not feet.any(func(other): return _is_above(skeleton, bone, other)))
	if feet.size() < 2 or not _stands_upright(skeleton): return
	var place := Transform3D()
	var above: Node = skeleton
	while above != null:
		if above is Node3D: place = above.transform * place
		if above == scene: break
		above = above.get_parent()
	var steps := clampi(ceili(animation.length / SAMPLE_S), 8, 150)
	var step_s := animation.length / steps
	var speeds := []
	var travelled := 0.0
	for foot in feet.slice(0, 4):
		var points := PackedVector3Array()
		for index in steps + 1: points.append(place * _bone_at(skeleton, animation, tracks, foot, animation.length * index / steps * 0.9999).origin)
		var low := INF
		var high := -INF
		for point in points:
			low = minf(low, point.y)
			high = maxf(high, point.y)
		if high - low < 0.01: return
		for index in steps:
			if maxf(points[index].y, points[index + 1].y) > low + (high - low) * 0.15: continue
			var move := points[index + 1] - points[index]
			speeds.append(Vector2(move.x, move.z).length() / step_s)
		travelled = maxf(travelled, Vector2(points[-1].x - points[0].x, points[-1].z - points[0].z).length())
	if speeds.size() < 4: return
	speeds.sort()
	# The ankle is slower than the ground while the foot rolls from heel to toe.
	var usual: float = speeds[int(speeds.size() * 0.7)]
	var own_speed := travelled / animation.length
	if own_speed > 0.3:
		if usual > maxf(0.15, own_speed * 0.2): add("sliding_feet", path, 0, [name, "%.2f" % usual], where)
		_speeds.append({"file": path, "animation": name, "speed": snappedf(own_speed, 0.01), "moves_by_itself": true})
		return
	if usual < 0.15: return
	var apart: Array = speeds.map(func(speed): return absf(speed - usual))
	apart.sort()
	@warning_ignore("integer_division")
	if apart[apart.size() / 2] > usual * 0.5: add("sliding_feet", path, 0, [name, "%.2f" % apart[apart.size() / 2]], where)
	_speeds.append({"file": path, "animation": name, "speed": snappedf(usual, 0.01), "moves_by_itself": false})
	add("walk_speed", path, 0, [name, "%.1f" % usual], where)


# On four legs, the feet say little about the speed.
static func _stands_upright(skeleton: Skeleton3D) -> bool:
	var box := AABB(skeleton.get_bone_global_rest(0).origin, Vector3.ZERO)
	for bone in skeleton.get_bone_count(): box = box.expand(skeleton.get_bone_global_rest(bone).origin)
	return box.size.y > box.size.z * 1.2 or box.size.z > box.size.y * 1.2 and skeleton.transform.basis.get_euler().length() > 0.5


static func _is_above(skeleton: Skeleton3D, bone: int, other: int) -> bool:
	other = skeleton.get_bone_parent(other)
	while other >= 0 and other != bone: other = skeleton.get_bone_parent(other)
	return other >= 0


static func _bone_at(skeleton: Skeleton3D, animation: Animation, tracks: Dictionary, bone: int, time: float) -> Transform3D:
	var pose := Transform3D()
	while bone >= 0:
		var rest := skeleton.get_bone_rest(bone)
		var turn := rest.basis.get_rotation_quaternion()
		var origin := rest.origin
		if tracks.has([bone, Animation.TYPE_ROTATION_3D]): turn = animation.rotation_track_interpolate(tracks[[bone, Animation.TYPE_ROTATION_3D]], time)
		if tracks.has([bone, Animation.TYPE_POSITION_3D]): origin = animation.position_track_interpolate(tracks[[bone, Animation.TYPE_POSITION_3D]], time)
		pose = Transform3D(Basis(turn), origin) * pose
		bone = skeleton.get_bone_parent(bone)
	return pose


# --- Animation trees ------------------------------------------------------------

func _check_tree(path: String, scene: Node, tree: AnimationTree) -> void:
	var player := tree.get_node_or_null(tree.anim_player) as AnimationPlayer
	var known: Array = Array(player.get_animation_list() if player != null else tree.get_animation_list()).map(func(name): return str(name))
	if known.is_empty() or tree.tree_root == null: return
	for name in _wanted(tree.tree_root, 0):
		if name not in known: add("tree_animation", path, 0, [name], str(scene.get_path_to(tree)))


static func _wanted(node: AnimationNode, depth: int) -> Array:
	if depth > 12 or node == null: return []
	if node is AnimationNodeAnimation: return [str(node.animation)] if not str(node.animation).is_empty() else []
	var names := []
	for property in node.get_property_list():
		# States, blend points and nested trees are all stored as such.
		if property.type == TYPE_OBJECT and property.usage & PROPERTY_USAGE_STORAGE and node.get(property.name) is AnimationNode: names.append_array(_wanted(node.get(property.name), depth + 1))
	return names
