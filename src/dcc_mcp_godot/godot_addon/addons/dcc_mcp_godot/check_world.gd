extends "res://addons/dcc_mcp_godot/lab_player.gd"
# Goes everywhere a player can go, without playing: the real body of the
# character is moved step by step over the real collisions. It walks, falls and
# jumps from each place it reaches until there is nowhere new.
#
# 2D games are explored with the same code: x to the right, y up, z unused.

const MAX_PLACES := 60000
const PLACES_WANTED := 30000.0
const TICK_S := 1.0 / 30.0
const MAX_AIR_TICKS := 150
const MAX_TARGETS := 300
const MAX_MESH_TRIANGLES := 100000
const MAP_SIDE := 560
const SPEEDS := "(?i)^_?(max_|walk_|move_|run_|sprint_|movement_)?speed$"
const JUMPS := "(?i)^_?jump(_?(velocity|speed|force|strength|impulse|power))?$"
const JUMP_HEIGHTS := "(?i)^_?(max_)?jump_height$"
# Nobody is meant to reach these, nor to bump into those.
const DEADLY := "(?i)(kill|death|dead|void|fall|out_?of|lava|hazard|danger|mort|vide)"
const SOFT := "(?i)(grass|bush|leaf|leaves|foliage|plant|flower|fern|vine|water|fog|smoke|cloud|decal|shadow|glow|beam|ray|light|sky|particle|herbe|feuill|fleur|eau|ciel)"

var findings: Array[Dictionary] = []
var facts := {}

var _body: Node
var _flat := false
# Seen from above, or flying: nothing falls.
var _floats := false
var _hit
var _basis
var _travel := Vector3.ZERO
var _rest := Vector3.ZERO
var _normal := Vector3.ZERO
var _step := 0.5
var _size := Vector3.ONE
var _middle := Vector3.ZERO
var _steepest := 0.7
var _speed := 0.0
var _jump := 0.0
var _gravity := 9.8
var _deepest := 300.0
var _stop_ms := 0

var _directions: Array[Vector3] = []
var _places := PackedVector3Array()
var _known := {}
var _steps_away := PackedInt32Array()
var _next: Array[PackedInt32Array] = []
var _jumped := {}
var _blocked := {}
var _touched := {}
var _exits: Array[Dictionary] = []
var _to_walk := PackedInt32Array()
var _targets: Array[Dictionary] = []


func _at_end() -> void:
	_stop_ms = Time.get_ticks_msec() + int(_job.work_ms)
	facts = {"scene": _job.scene, "print": _fingerprint()}
	_body = _find_player()
	if _body != null and _prepare_body():
		_find_targets()
		_explore()
	else: facts.no_player = true
	_check_props()
	_check_navigation()
	_extra = {"findings": findings, "facts": facts}
	_finish("passed", {})


func _add(id: String, values: Array, node: Node, place, extra := {}) -> void:
	var finding := {"id": id, "file": _job.scene, "line": 0, "values": values, "node": str(current_scene.get_path_to(node)) if node != null and current_scene.is_ancestor_of(node) else ""}
	if place != null: finding.place = _shown(place)
	findings.append(finding.merged(extra))


# In the coordinates of the game.
func _shown(place: Vector3) -> Array:
	return [snappedf(place.x, 1), snappedf(-place.y, 1)] if _flat else [snappedf(place.x, 0.1), snappedf(place.y, 0.1), snappedf(place.z, 0.1)]


func _length(value: float) -> String:
	return "%d px" % roundi(value) if _flat else "%.1f m" % value


# Two seeds that build the same world need not both be explored.
func _fingerprint() -> int:
	var parts := PackedStringArray()
	for node in root.find_children("*", "", true, false):
		if node is Node3D and not node is CharacterBody3D and not node is RigidBody3D and not node is Camera3D: parts.append("%s %s" % [node.get_class(), node.global_position.snappedf(0.5)])
		elif node is TileMapLayer: parts.append(str(hash(node.tile_map_data)))
		elif node is StaticBody2D or node is Sprite2D: parts.append("%s %s" % [node.get_class(), node.global_position.snappedf(4.0)])
		elif node is GridMap: parts.append(str(hash(node.get_used_cells())))
	parts.sort()
	return hash(parts)


# --- The player -----------------------------------------------------------------

func _find_player() -> Node:
	if not str(_job.player).is_empty():
		var wanted := _node(_job.player)
		if wanted is CharacterBody3D or wanted is CharacterBody2D: return wanted
		facts.player_problem = "%s is not a CharacterBody3D or CharacterBody2D" % _job.player
		return null
	var best: Node
	var best_score := -1
	for node in root.find_children("*", "CharacterBody3D", true, false) + root.find_children("*", "CharacterBody2D", true, false):
		var score := 0
		for word in ["player", "joueur", "hero"]:
			if word in str(node.name).to_lower(): score += 4
			if node.is_in_group(word) or node.is_in_group(word.capitalize()): score += 8
		if not node.find_children("*", "Camera3D", true, false).is_empty() or not node.find_children("*", "Camera2D", true, false).is_empty(): score += 3
		if node.find_children("*", "NavigationAgent*", true, false).is_empty(): score += 1
		if score > best_score:
			best = node
			best_score = score
	return best


func _prepare_body() -> bool:
	_flat = _body is CharacterBody2D
	_hit = KinematicCollision2D.new() if _flat else KinematicCollision3D.new()
	var box := _box_of(_body)
	if box.size == Vector3.ZERO:
		facts.player_problem = "The player has no collision shape"
		return false
	var origin := _origin_of(_body)
	_size = box.size
	_middle = box.get_center() - origin
	_basis = _body.global_transform
	_steepest = cos(_body.floor_max_angle + 0.01)
	_gravity = float(ProjectSettings.get_setting("physics/2d/default_gravity" if _flat else "physics/3d/default_gravity"))
	_deepest = 12000.0 if _flat else 300.0
	var source := _source_of(_body.get_script())
	_floats = _body.motion_mode == CharacterBody3D.MOTION_MODE_FLOATING or (_flat and not ("is_on_floor" in source or "gravity" in source.to_lower()))
	_read_abilities(source)
	# Things that move are not walls.
	for node in root.find_children("*", "PhysicsBody2D" if _flat else "PhysicsBody3D", true, false):
		if node != _body and (node is RigidBody2D or node is RigidBody3D or node is CharacterBody2D or node is CharacterBody3D or _is_ignored(node)): _body.add_collision_exception_with(node)
	var wide := _size.x if _flat else minf(_size.x, _size.z)
	_step = maxf(wide * 0.75, 4.0 if _flat else 0.25)
	var ground := _ground_size()
	_step = float(_job.step) if _job.step > 0 else maxf(_step, sqrt(ground / PLACES_WANTED))
	var turns := 8 if not _flat or _floats else 2
	for index in turns:
		var angle := TAU * index / turns
		_directions.append(Vector3(cos(angle), sin(angle), 0) if _flat else Vector3(cos(angle), 0, sin(angle)))
	facts.player = {"node": str(_body.name), "speed": snappedf(_speed, 0.01), "jump_height": snappedf(_jump * _jump / (2.0 * _gravity) if _jump > 0 else 0.0, 0.01), "guessed": facts.get("guessed", [])}
	return true


func _is_ignored(node: Node) -> bool:
	return _job.ignore.any(func(item): return node.is_in_group(item) or _node(item) == node or (_node(item) != null and _node(item).is_ancestor_of(node)))


static func _source_of(script: Script) -> String:
	var text := ""
	while script != null:
		text += script.source_code + "\n"
		script = script.get_base_script()
	return text


# How fast it runs and how high it jumps, from the names in its script.
func _read_abilities(source: String) -> void:
	var values := {}
	var script: Script = _body.get_script()
	while script != null:
		values.merge(script.get_script_constant_map())
		script = script.get_base_script()
	for property in _body.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE: values[property.name] = _body.get(property.name)
	var largest := func(pattern: String) -> float:
		var names := RegEx.create_from_string(pattern)
		var found := 0.0
		for name in values:
			if (values[name] is float or values[name] is int) and names.search(str(name)) != null: found = maxf(found, absf(values[name]))
		return found
	var guessed := []
	_speed = float(_job.speed) if _job.speed > 0 else largest.call(SPEEDS)
	if _speed <= 0:
		_speed = 200.0 if _flat else 5.0
		guessed.append("speed")
	if _floats: return
	var height: float = float(_job.jump_height) if _job.jump_height >= 0 else largest.call(JUMP_HEIGHTS)
	if height > 0: _jump = sqrt(2.0 * _gravity * height)
	elif _job.jump_height < 0:
		_jump = largest.call(JUMPS)
		if _jump <= 0 and "jump" in source.to_lower():
			_jump = sqrt(2.0 * _gravity * _size.y * 0.6)
			guessed.append("jump_height")
	facts.guessed = guessed


# --- Reading the scene ----------------------------------------------------------

func _origin_of(node: Node) -> Vector3:
	return node.global_position if node is Node3D else Vector3(node.global_position.x, -node.global_position.y, 0)


# The box around the collision shapes of a body or an area.
func _box_of(node: Node) -> AABB:
	var box := AABB()
	for child in node.find_children("*", "", true, false):
		var part := AABB()
		if child is CollisionShape3D and child.shape != null and not child.disabled: part = child.global_transform * child.shape.get_debug_mesh().get_aabb()
		elif child is CollisionShape2D and child.shape != null and not child.disabled: part = _tall(child.global_transform * child.shape.get_rect())
		elif child is CollisionPolygon2D and not child.disabled and not child.polygon.is_empty():
			var rect := Rect2(child.polygon[0], Vector2.ZERO)
			for point in child.polygon: rect = rect.expand(point)
			part = _tall(child.global_transform * rect)
		else: continue
		box = part if box.size == Vector3.ZERO else box.merge(part)
	return box


static func _tall(rect: Rect2) -> AABB:
	return AABB(Vector3(rect.position.x, -rect.end.y, -1), Vector3(rect.size.x, rect.size.y, 2))


# What there is to reach: areas that wait for the player, and what was asked for.
func _find_targets() -> void:
	var deadly := RegEx.create_from_string(DEADLY)
	var asked := []
	for item in _job.targets:
		var node := _node(item)
		asked.append_array([node] if node != null else get_nodes_in_group(item))
		if node == null and get_nodes_in_group(item).is_empty(): facts.get_or_add("targets_missing", []).append(item)
	for node in asked:
		if not (node is Node3D or node is Node2D): continue
		var box := _box_of(node)
		if box.size == Vector3.ZERO: box = _picture_box(node)
		# Close enough to use it.
		_targets.append({"node": node, "box": box.grow(_size.x if _flat else maxf(1.0, _size.x)), "asked": true})
	for area in root.find_children("*", "Area2D" if _flat else "Area3D", true, false):
		if area in asked or not area.monitoring or not (area.collision_mask & _body.collision_layer) or _body.is_ancestor_of(area): continue
		var box := _box_of(area)
		if box.size == Vector3.ZERO: continue
		var name := str(area.name) + (str(area.get_parent().name) if area.get_parent() != null else "") + " ".join(area.get_groups().map(func(group): return str(group)))
		_targets.append({"node": area, "box": box, "asked": false, "deadly": deadly.search(name) != null})
	if _targets.size() > MAX_TARGETS: _targets.resize(MAX_TARGETS)


func _picture_box(node: Node) -> AABB:
	var box := AABB(_origin_of(node), Vector3.ZERO)
	if node is Node3D:
		for child in [node] + node.find_children("*", "VisualInstance3D", true, false):
			if child is VisualInstance3D and not child is Light3D: box = box.merge(child.global_transform * child.get_aabb())
	return box


func _ground_size() -> float:
	var box := AABB()
	for node in root.find_children("*", "", true, false):
		var part := AABB()
		if node is CollisionShape3D and node.get_parent() is StaticBody3D and node.shape != null and not node.shape is WorldBoundaryShape3D: part = node.global_transform * node.shape.get_debug_mesh().get_aabb()
		elif node is CSGShape3D and node.use_collision: part = node.global_transform * node.get_aabb()
		elif node is TileMapLayer:
			var rect: Rect2 = node.get_used_rect()
			var tile: Vector2 = node.tile_set.tile_size if node.tile_set != null else Vector2.ZERO
			part = _tall(node.global_transform * Rect2(rect.position * tile, rect.size * tile))
		elif node is CollisionShape2D and node.get_parent() is StaticBody2D and node.shape != null and not node.shape is WorldBoundaryShape2D: part = _tall(node.global_transform * node.shape.get_rect())
		if part.size == Vector3.ZERO: continue
		box = part if box.size == Vector3.ZERO else box.merge(part)
	return box.size.x * box.size.y / (1.0 if _floats else 8.0) if _flat else box.size.x * box.size.z


# --- Moving ---------------------------------------------------------------------

# True when something is in the way: _travel, _rest and _normal say more.
func _move(from: Vector3, motion: Vector3) -> bool:
	if _flat:
		_basis.origin = Vector2(from.x, -from.y)
		if not _body.test_move(_basis, Vector2(motion.x, -motion.y), _hit): 
			_travel = motion
			return false
		var travel: Vector2 = _hit.get_travel()
		var rest: Vector2 = _hit.get_remainder()
		var normal: Vector2 = _hit.get_normal()
		_travel = Vector3(travel.x, -travel.y, 0)
		_rest = Vector3(rest.x, -rest.y, 0)
		_normal = Vector3(normal.x, -normal.y, 0)
		return true
	_basis.origin = from
	if not _body.test_move(_basis, motion, _hit):
		_travel = motion
		return false
	_travel = _hit.get_travel()
	_rest = _hit.get_remainder()
	_normal = _hit.get_normal()
	return true


# One step on foot. Slides along walls and follows slopes, like move_and_slide.
func _walk(from: Vector3, motion: Vector3) -> Vector3:
	var left := motion
	for turn in 5:
		if not _move(from, left): return from + left
		from += _travel
		var length := _rest.length()
		left = _rest.slide(_normal)
		if not _floats:
			if _normal.y >= _steepest: left = left.normalized() * length
			else: left.y = minf(left.y, 0.0)
		if left.length() < motion.length() * 0.05: break
	return from


# Where it lands, or null when there is nothing below.
func _land(from: Vector3):
	var length := _step * 1.5
	for turn in 8:
		if not _move(from, Vector3.DOWN * length):
			if length >= _deepest: return _land_slowly(from) if _has_ground(from) else null
			from += _travel
			length = _deepest
			continue
		from += _travel
		# A long fall is measured roughly: finish it with a short one.
		if length > _step * 4.0:
			length = maxf(length / 100.0, _step)
			continue
		if _normal.y >= _steepest: return from
		var slide := Vector3.DOWN.slide(_normal) * _step
		from = _walk(from, slide) if slide.length() > _step * 0.05 else from
	return from


# Godot sometimes misses the ground at the end of a very long move.
func _has_ground(from: Vector3) -> bool:
	from += _middle
	if _flat:
		var line := PhysicsRayQueryParameters2D.create(Vector2(from.x, -from.y), Vector2(from.x, -from.y + _deepest), _body.collision_mask, [_body.get_rid()])
		return not _body.get_world_2d().direct_space_state.intersect_ray(line).is_empty()
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * _deepest, _body.collision_mask, [_body.get_rid()])
	return not _body.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _land_slowly(from: Vector3):
	var length := _size.y * 2.0
	for turn in ceili(_deepest / length):
		var stopped := _move(from, Vector3.DOWN * length)
		from += _travel
		if stopped: return from
	return null


# A jump with the direction held, as a player does.
func _leap(from: Vector3, forward: Vector3):
	var rise := _jump
	var top := from.y
	for tick in MAX_AIR_TICKS:
		var motion := forward * TICK_S + Vector3.UP * (rise * TICK_S)
		if _move(from, motion):
			from += _travel
			if _normal.y >= _steepest and rise <= 0: return from
			if _normal.y < -0.5: rise = minf(rise, 0.0)
			if _move(from, _rest.slide(_normal)) and _normal.y >= _steepest and rise <= 0: return from + _travel
			from += _travel
		else: from += motion
		rise -= _gravity * TICK_S
		_touched[_key(from)] = true
		top = maxf(top, from.y)
		if from.y < top - _step * 40.0: break
	return _land(from)


# --- Going everywhere -----------------------------------------------------------

func _key(place: Vector3) -> Vector3i:
	return Vector3i((place / _step).round())


func _arrive(place: Vector3, depth: int) -> int:
	var key := _key(place)
	if _known.has(key): return _known[key]
	var index := _places.size()
	_known[key] = index
	_places.append(place)
	_steps_away.append(depth)
	_next.append(PackedInt32Array())
	_touched[key] = true
	_to_walk.append(index)
	return index


func _out_of_time() -> bool:
	if Time.get_ticks_msec() < _stop_ms and _places.size() < MAX_PLACES: return false
	facts.unfinished = true
	return true


func _explore() -> void:
	var origin := _origin_of(_body)
	var start = origin if _floats else _land(origin + Vector3.UP * 0.02 * _size.y)
	if start == null:
		_add("bad_start", ["falls"], _body, origin)
		return
	_arrive(start, 0)
	for item in _job.starts:
		var node := _node(item)
		if node is Node3D or node is Node2D:
			var place = _origin_of(node) if _floats else _land(_origin_of(node))
			if place != null: _arrive(place, 0)
	_flood()
	if _places.size() < 3:
		_add("bad_start", ["stuck"], _body, start)
		return
	var pits := _find_traps() if not facts.has("unfinished") else []
	_judge_targets()
	_report_exits()
	for pit in pits: _add("trap", [_length(pit.width)], null, pit.place)
	_check_walk_through()
	facts.places = _places.size()
	facts.step = snappedf(_step, 0.01)
	if _flat: facts.reached = "%d places, %d px apart" % [_places.size(), roundi(_step)]
	else: facts.reached_m2 = roundi(_places.size() * _step * _step)
	facts.jumped = _jump > 0
	if not str(_job.map).is_empty(): _draw_map(start, pits)


func _flood() -> void:
	var at := 0
	while not _out_of_time():
		if at < _to_walk.size():
			_walk_from(_to_walk[at])
			at += 1
			continue
		if _jump <= 0 or _floats or not _jump_somewhere(): return


func _walk_from(index: int) -> void:
	var from := _places[index]
	var depth := _steps_away[index] + 1
	for direction in _directions:
		var motion := direction * _step * (sqrt(2.0) if absf(direction.x * (direction.y if _flat else direction.z)) > 0.1 else 1.0)
		var there := _walk(from, motion)
		var place = there if _floats else _land(there)
		if place == null:
			_exits.append({"place": from, "direction": direction, "jump": false})
			_blocked[index] = true
			continue
		if not _floats and (place.y < from.y - _step * 1.5 or Vector2(there.x - from.x, there.z - from.z).length() < _step * 0.6): _blocked[index] = true
		_next[index].append(_arrive(place, depth))


# Jumping costs far more than walking: first where something is in the way,
# then from one place in nine, for what can only be reached through the air.
func _jump_somewhere() -> bool:
	var before := _to_walk.size()
	for index in _blocked.keys():
		if _out_of_time(): return false
		if not _jumped.has(index): _jump_from(index)
		if _to_walk.size() > before + 200: return true
	if _to_walk.size() > before: return true
	for index in _places.size():
		if _out_of_time(): return false
		var key := _key(_places[index])
		if posmod(key.x, 3) != 0 or posmod(key.z, 3) != 0 or _jumped.has(index): continue
		_jump_from(index)
		if _to_walk.size() > before + 200: return true
	return _to_walk.size() > before


func _jump_from(index: int) -> void:
	_jumped[index] = true
	var from := _places[index]
	for direction in _directions:
		for pace in [1.0, 0.45]:
			var place = _leap(from, direction * _speed * pace)
			if place == null: _exits.append({"place": from, "direction": direction, "jump": true})
			else: _next[index].append(_arrive(place, _steps_away[index] + maxi(1, roundi(from.distance_to(place) / _step))))


# --- What it found --------------------------------------------------------------

# Places without any way back to the start.
func _find_traps() -> Array:
	if _floats: return []
	var stuck := {}
	for turn in 3:
		stuck = _without_return()
		if stuck.is_empty() or stuck.size() > _places.size() * 0.2: return []
		var before := _to_walk.size()
		# Before saying so, try every jump from there.
		if _jump > 0:
			for index in stuck:
				if not _jumped.has(index): _jump_from(index)
		if _to_walk.size() == before and turn > 0: break
		_flood()
	var pits := []
	for group in _groups(stuck.keys().map(func(index): return _places[index]), _step * 2.1):
		var box := AABB(group[0], Vector3.ZERO)
		for place in group: box = box.expand(place)
		# A place that does something to the player may be the end of the level.
		var waits := _targets.any(func(target): return target.box.grow(_step).intersects(box.grow(_size.x / 2.0)))
		if not waits: pits.append({"place": box.get_center(), "width": maxf(box.size.x, box.size.z) + _step, "places": group})
	return pits.slice(0, 20)


func _without_return() -> Dictionary:
	var back := {}
	for index in _next.size():
		for other in _next[index]: back.get_or_add(other, []).append(index)
	var seen := {0: true}
	var open := [0]
	while not open.is_empty():
		for index in back.get(open.pop_back(), []):
			if seen.has(index): continue
			seen[index] = true
			open.append(index)
	var stuck := {}
	for index in _places.size():
		if not seen.has(index): stuck[index] = true
	return stuck


static func _groups(places: Array, reach: float) -> Array:
	var cells := {}
	for place: Vector3 in places: cells.get_or_add(Vector3i((place / reach).floor()), []).append(place)
	var found := []
	while not cells.is_empty():
		var first: Vector3i = cells.keys()[0]
		var open := [first]
		var group: Array = cells[first]
		cells.erase(first)
		while not open.is_empty():
			var cell: Vector3i = open.pop_back()
			for x in range(-1, 2):
				for y in range(-1, 2):
					for z in range(-1, 2):
						var near := cell + Vector3i(x, y, z)
						if not cells.has(near): continue
						group.append_array(cells[near])
						cells.erase(near)
						open.append(near)
		found.append(group)
	return found


func _is_touched(box: AABB) -> bool:
	# The middle of the body, not its feet.
	var low := _key(box.position - _size / 2.0 - _middle)
	var high := _key(box.end + _size / 2.0 - _middle)
	if (high.x - low.x + 1) * (high.y - low.y + 1) * (high.z - low.z + 1) > _touched.size():
		return _touched.keys().any(func(key): return key.x >= low.x and key.x <= high.x and key.y >= low.y and key.y <= high.y and key.z >= low.z and key.z <= high.z)
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for z in range(low.z, high.z + 1):
				if _touched.has(Vector3i(x, y, z)): return true
	return false


func _judge_targets() -> void:
	var shown := []
	for target in _targets:
		target.reached = _is_touched(target.box)
		if not target.reached and _jump > 0 and not target.get("deadly", false):
			# One last try, with every jump around it.
			var far := _speed * 2.0 * _jump / _gravity + _step * 2.0
			for index in _places.size():
				if _out_of_time() or target.reached: break
				if _jumped.has(index) or _places[index].distance_to(target.box.get_center()) > far + target.box.size.length() / 2.0: continue
				_jump_from(index)
			_flood()
			target.reached = _is_touched(target.box)
		if target.get("deadly", false): continue
		var value := {"node": str(current_scene.get_path_to(target.node)) if current_scene.is_ancestor_of(target.node) else str(target.node.name), "reached": target.reached}
		if target.reached: value.seconds_away = _seconds_to(target.box)
		shown.append(value)
		if not target.reached and not facts.has("unfinished"): _add("unreachable", [str(target.node.name)], target.node, target.box.get_center(), {"severity": "error"} if target.asked else {})
	facts.targets = shown.slice(0, 40)
	facts.targets_reached = "%d/%d" % [shown.filter(func(item): return item.reached).size(), shown.size()]


# At least this long on foot from the start.
func _seconds_to(box: AABB) -> float:
	var least := INF
	var near := box.grow(maxf(_size.x, _size.y))
	for index in _places.size():
		if near.has_point(_places[index]): least = minf(least, _steps_away[index])
	return snappedf(least * _step / _speed, 0.1) if least < INF else -1.0


func _report_exits() -> void:
	if _exits.is_empty(): return
	for by_jump in [false, true]:
		var places := {}
		for exit in _exits:
			if exit.jump == by_jump: places[exit.place + exit.direction * _step] = true
		if by_jump: places = places if findings.filter(func(finding): return finding.id == "fall_out").is_empty() else {}
		if places.is_empty(): continue
		var groups := _groups(places.keys(), _step * 2.1)
		groups.sort_custom(func(left, right): return left.size() < right.size())
		for group in groups.slice(0, 20):
			var box := AABB(group[0], Vector3.ZERO)
			for place in group: box = box.expand(place)
			var width := maxf(box.size.x, maxf(box.size.y, box.size.z)) + _step
			var middle: Vector3 = group[0]
			for place in group:
				if place.distance_to(box.get_center()) < middle.distance_to(box.get_center()): middle = place
			var expected: bool = _job.falls_handled or _targets.any(func(target): return target.get("deadly", false) or not target.asked and target.box.end.y < middle.y and Rect2(target.box.position.x, target.box.position.z, target.box.size.x, target.box.size.z).has_point(Vector2(middle.x, middle.z)))
			# A crack in the floor is a mistake; an open edge may be the game itself.
			var severity := "info" if expected else ("error" if width < _step * 6.0 and not by_jump else "warning")
			_add("jump_out" if by_jump else "fall_out", [_length(width)], null, middle, {"severity": severity})


# --- Objects --------------------------------------------------------------------

func _check_walk_through() -> void:
	if _flat: return
	var soft := RegEx.create_from_string(SOFT)
	var columns := {}
	for index in _places.size():
		var key := _key(_places[index])
		columns.get_or_add(Vector2i(key.x, key.z), PackedInt32Array()).append(index)
	var kinds := {}
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if Time.get_ticks_msec() > _stop_ms + 5000: return
		if node.mesh == null or not node.is_visible_in_tree() or _body.is_ancestor_of(node) or _moves(node) or soft.search(str(node.name) + str(node.get_parent().name)) != null: continue
		var box := node.global_transform * node.get_aabb()
		if box.size.y < _size.y * 0.35 or maxf(box.size.x, box.size.z) < _size.x * 0.6 or _is_see_through(node): continue
		if not _crosses(node, box, columns): continue
		if kinds.has(node.mesh): kinds[node.mesh].count += 1
		else: kinds[node.mesh] = {"node": node, "count": 1, "place": box.get_center()}
	for mesh in kinds: _add("walk_through", [str(kinds[mesh].node.name), kinds[mesh].count], kinds[mesh].node, kinds[mesh].place)


func _moves(node: Node) -> bool:
	while node != null and node != current_scene:
		if node is CharacterBody3D or node is RigidBody3D or node is Area3D: return true
		node = node.get_parent()
	return false


static func _is_see_through(node: MeshInstance3D) -> bool:
	for index in node.mesh.get_surface_count():
		var material := node.get_active_material(index)
		if material is BaseMaterial3D and material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED or material == null: return false
	return true


# Do the ways of the player go through its surface?
func _crosses(node: MeshInstance3D, box: AABB, columns: Dictionary) -> bool:
	var low := _key(box.position)
	var high := _key(box.end)
	if (high.x - low.x + 1) * (high.z - low.z + 1) > 4000: return false
	var surface: TriangleMesh
	var into := node.global_transform.affine_inverse()
	var crossed := 0
	for x in range(low.x, high.x + 1):
		for z in range(low.z, high.z + 1):
			for index in columns.get(Vector2i(x, z), PackedInt32Array()):
				var from: Vector3 = _places[index] + _middle
				if from.y < box.position.y or from.y > box.end.y: continue
				if surface == null:
					if node.mesh.get_faces().size() > MAX_MESH_TRIANGLES * 3: return false
					surface = node.mesh.generate_triangle_mesh()
					if surface == null or not surface.has_method("intersect_segment"): return false
				for other in _next[index]:
					var to: Vector3 = _places[other] + _middle
					if to.distance_to(from) > _step * 2.5: continue
					if not surface.call("intersect_segment", into * from, into * to).is_empty(): crossed += 1
					if crossed >= 3: return true
	return false


# Among copies of the same object, the one that floats or sinks unlike the rest.
func _check_props() -> void:
	if _flat or current_scene == null or not current_scene is Node: return
	var kinds := {}
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or not node.is_visible_in_tree() or _moves(node): continue
		kinds.get_or_add(node.mesh, []).append(node)
	for mesh in kinds:
		var nodes: Array = kinds[mesh]
		if nodes.size() < 4 or nodes.size() > 3000: continue
		var gaps := []
		for node in nodes: gaps.append(_gap_below(node))
		var known := gaps.filter(func(gap): return gap != null)
		if known.size() < 4: continue
		known.sort()
		@warning_ignore("integer_division")
		var usual: float = known[known.size() / 2]
		var apart: Array = known.map(func(gap): return absf(gap - usual))
		apart.sort()
		@warning_ignore("integer_division")
		var spread: float = apart[apart.size() / 2]
		for index in nodes.size():
			if gaps[index] == null: continue
			var height: float = (nodes[index].global_transform * nodes[index].get_aabb()).size.y
			var gap: float = gaps[index] - usual
			if gap > maxf(maxf(0.15, height * 0.15), spread * 5.0): _add("floating", [str(nodes[index].name), "%.1f m" % gap, nodes.size() - 1], nodes[index], nodes[index].global_position)
			elif -gap > maxf(maxf(0.3, height * 0.6), spread * 5.0): _add("buried", [str(nodes[index].name), "%.1f m" % -gap, nodes.size() - 1], nodes[index], nodes[index].global_position)
			if findings.size() > 300: return


# From the bottom of the object to the ground: negative when it is sunk in.
func _gap_below(node: MeshInstance3D):
	var box := node.global_transform * node.get_aabb()
	var query := PhysicsRayQueryParameters3D.new()
	var own: Array[RID] = []
	var holder: Node = node
	for turn in 3:
		if holder == null or holder == current_scene: break
		if holder is CollisionObject3D: own.append(holder.get_rid())
		for child in holder.get_children():
			if child is CollisionObject3D: own.append(child.get_rid())
		holder = holder.get_parent()
		if holder != null and holder.get_child_count() > 12: break
	if _body is CharacterBody3D: own.append(_body.get_rid())
	query.exclude = own
	var middle := box.get_center()
	var least = null
	for corner in [Vector2.ZERO, Vector2(0.3, 0.3), Vector2(-0.3, 0.3), Vector2(0.3, -0.3), Vector2(-0.3, -0.3)]:
		query.from = Vector3(middle.x + corner.x * box.size.x, box.end.y, middle.z + corner.y * box.size.z)
		query.to = query.from + Vector3.DOWN * (box.size.y + 50.0)
		var hit := node.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty(): continue
		var gap: float = box.position.y - hit.position.y
		least = gap if least == null else minf(least, gap)
	return least


func _check_navigation() -> void:
	for agent in root.find_children("*", "NavigationAgent3D", true, false) + root.find_children("*", "NavigationAgent2D", true, false):
		var holder: Node = agent.get_parent()
		if not (holder is Node3D or holder is Node2D): continue
		var server = NavigationServer3D if agent is NavigationAgent3D else NavigationServer2D
		var map: RID = agent.get_navigation_map()
		if server.map_get_regions(map).is_empty():
			_add("no_navmesh", [str(holder.name)], holder, null)
			continue
		var gap: float = holder.global_position.distance_to(server.map_get_closest_point(map, holder.global_position))
		if gap > (1.5 if agent is NavigationAgent3D else 48.0): _add("off_navmesh", [str(holder.name), "%.1f m" % gap if agent is NavigationAgent3D else "%d px" % gap], holder, _origin_of(holder))


# --- The map --------------------------------------------------------------------

func _on_map(place: Vector3) -> Vector2:
	return Vector2(place.x, -place.y) if _flat else Vector2(place.x, place.z)


func _draw_map(start: Vector3, pits: Array) -> void:
	var area := Rect2(_on_map(start), Vector2.ZERO)
	for place in _places: area = area.expand(_on_map(place))
	for target in _targets:
		if not target.get("deadly", false): area = area.expand(_on_map(target.box.get_center()))
	area = area.grow(maxf(area.size.length() * 0.06, _step * 3.0))
	var scale := MAP_SIDE / maxf(area.size.x, area.size.y)
	var picture := Image.create(maxi(1, ceili(area.size.x * scale)), maxi(1, ceili(area.size.y * scale)), false, Image.FORMAT_RGB8)
	picture.fill(Color("1d2229"))
	_draw_ground(picture, area, scale)
	var low := INF
	var high := -INF
	for place in _places:
		low = minf(low, place.y)
		high = maxf(high, place.y)
	var side := maxi(2, ceili(_step * scale) + 1)
	for place in _places:
		var share := 0.4 if _flat or high - low < 0.5 else (place.y - low) / (high - low)
		_dot(picture, area, scale, place, side, Color("1f6f8b").lerp(Color("bfe9d2"), share))
	for pit in pits:
		for place in pit.places: _dot(picture, area, scale, place, side, Color("d94f4f"))
	for exit in _exits:
		if not exit.jump: _dot(picture, area, scale, exit.place, maxi(3, side), Color("f0a030"))
	for target in _targets:
		if target.get("deadly", false): continue
		_dot(picture, area, scale, target.box.get_center(), 13, Color.WHITE)
		_dot(picture, area, scale, target.box.get_center(), 9, Color("35b36a") if target.reached else Color("e02d2d"))
	_dot(picture, area, scale, start, 13, Color.BLACK)
	_dot(picture, area, scale, start, 9, Color("ffe14d"))
	if picture.save_png(_job.map) == OK: facts.map = _job.map


func _draw_ground(picture: Image, area: Rect2, scale: float) -> void:
	var cell := 4
	var solid := Color("39424f")
	if _flat:
		var spots := PhysicsPointQueryParameters2D.new()
		spots.collision_mask = _body.collision_mask
		spots.exclude = [_body.get_rid()]
		var space: PhysicsDirectSpaceState2D = _body.get_world_2d().direct_space_state
		for y in range(0, picture.get_height(), cell):
			for x in range(0, picture.get_width(), cell):
				spots.position = area.position + Vector2(x + cell / 2.0, y + cell / 2.0) / scale
				if not space.intersect_point(spots, 1).is_empty(): picture.fill_rect(Rect2i(x, y, cell, cell), solid)
		return
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = _body.collision_mask
	query.exclude = [_body.get_rid()]
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	for y in range(0, picture.get_height(), cell):
		for x in range(0, picture.get_width(), cell):
			var spot := area.position + Vector2(x + cell / 2.0, y + cell / 2.0) / scale
			query.from = Vector3(spot.x, 1000, spot.y)
			query.to = Vector3(spot.x, -1000, spot.y)
			var hit := space.intersect_ray(query)
			if not hit.is_empty(): picture.fill_rect(Rect2i(x, y, cell, cell), solid.lightened(0.12 * hit.normal.y))


func _dot(picture: Image, area: Rect2, scale: float, place: Vector3, side: int, color: Color) -> void:
	var spot := (_on_map(place) - area.position) * scale
	@warning_ignore("integer_division")
	picture.fill_rect(Rect2i(Vector2i(spot) - Vector2i(side / 2, side / 2), Vector2i(side, side)), color)
