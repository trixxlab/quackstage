@tool
extends RefCounted
# Measures a 3D model: its weight, its size, and the defects that generated and
# scanned models bring along. Used on imported files and on repaired ones.

const MAX_TOPOLOGY_TRIANGLES := 400000
# A separate piece smaller than this share of the model is a crumb. Judged by
# size, not by triangles: a button or a pupil is no crumb.
const CRUMB_SIZE := 0.01
# With more of its edges on the border, a piece is a sheet, not a torn volume.
const OPEN_SHARE := 0.12
# An opening as wide as its piece was left on purpose, like the bottom of a vase.
const HOLE_SIZE := 0.35


static func open(path: String) -> Node:
	if not path.begins_with("res://"):
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		if document.append_from_file(path, state) != OK: return null
		return document.generate_scene(state)
	var resource := ResourceLoader.load(path)
	if resource is PackedScene: return resource.instantiate()
	if resource is Mesh:
		var node := MeshInstance3D.new()
		node.mesh = resource
		return node
	return null


static func measure(root: Node) -> Dictionary:
	var value := {
		"triangles": 0, "vertices": 0, "surfaces": 0, "meshes": 0, "bones": 0, "area": 0.0,
		"holes": 0, "crossings": 0, "crumbs": 0, "flat": 0, "pieces": 0, "inside_out": 0, "unread": 0,
		"no_uv": 0, "no_normals": 0, "fake_alpha": 0, "uneven_scale": false, "collision": false,
		"texture_side": 0, "texture_bytes": 0, "saturation": -1.0, "size": Vector3.ZERO, "center": Vector3.ZERO, "bottom": 0.0,
	}
	var box := {"set": false, "aabb": AABB()}
	var textures := {}
	var materials := {}
	_visit(root, Transform3D(), value, box, textures, materials)
	value.materials = materials.size()
	var colors := []
	for texture: Texture2D in textures:
		value.texture_side = maxi(value.texture_side, maxi(texture.get_width(), texture.get_height()))
		var image := texture.get_image()
		value.texture_bytes += image.get_data_size() if image != null else texture.get_width() * texture.get_height() * 4
		if textures[texture] and image != null: colors.append(_saturation(image))
	if not colors.is_empty(): value.saturation = colors.reduce(func(sum, item): return sum + item) / colors.size()
	var aabb: AABB = box.aabb
	value.size = aabb.size
	value.center = aabb.get_center()
	value.bottom = aabb.position.y
	# How far the origin is from the model, compared with the size of the model.
	var nearest := Vector3.ZERO.clamp(aabb.position, aabb.end)
	value.pivot_distance = nearest.length()
	value.longest = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	return value


static func _visit(node: Node, above: Transform3D, value: Dictionary, box: Dictionary, textures: Dictionary, materials: Dictionary) -> void:
	var here := above
	if node is Node3D:
		here = above * node.transform
		var scale := here.basis.get_scale().abs()
		if maxf(scale.x, maxf(scale.y, scale.z)) > 1.02 * minf(scale.x, minf(scale.y, scale.z)) and node is MeshInstance3D: value.uneven_scale = true
	if node is CollisionShape3D: value.collision = true
	if node is Skeleton3D: value.bones += node.get_bone_count()
	var mesh = node.get("mesh") if node is MeshInstance3D or node.get_class() == "ImporterMeshInstance3D" else null
	# These endings make a collision shape on import: nothing is drawn.
	if mesh != null and str(node.name).ends_with("colonly"):
		value.collision = true
		mesh = null
	if mesh != null:
		value.meshes += 1
		var aabb: AABB = here * (mesh.get_aabb() if mesh is Mesh else _aabb_of(mesh))
		box.aabb = box.aabb.merge(aabb) if box.set else aabb
		box.set = true
		_measure_mesh(mesh, here, value)
		for index in mesh.get_surface_count():
			var material = node.get_surface_override_material(index) if node is MeshInstance3D else null
			if material == null: material = mesh.surface_get_material(index) if mesh is Mesh else mesh.get_surface_material(index)
			_read_material(material, _arrays(mesh, index), value, textures, materials)
	for child in node.get_children(): _visit(child, here, value, box, textures, materials)


static func _aabb_of(mesh) -> AABB:
	var box := AABB()
	for index in mesh.get_surface_count():
		for point in mesh.get_surface_arrays(index)[Mesh.ARRAY_VERTEX]: box = AABB(point, Vector3.ZERO) if box == AABB() else box.expand(point)
	return box


static func _arrays(mesh, index: int) -> Array:
	return mesh.surface_get_arrays(index) if mesh is Mesh else mesh.get_surface_arrays(index)


static func _read_material(material, arrays: Array, value: Dictionary, textures: Dictionary, materials: Dictionary) -> void:
	if material != null: materials[material] = true
	if not material is BaseMaterial3D: return
	for slot in BaseMaterial3D.TEXTURE_MAX:
		var texture: Texture2D = material.get_texture(slot)
		if texture != null: textures[texture] = textures.get(texture, false) or slot == BaseMaterial3D.TEXTURE_ALBEDO
	var albedo: Texture2D = material.albedo_texture
	if albedo == null: return
	if arrays[Mesh.ARRAY_TEX_UV] == null: value.no_uv += 1
	if material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and material.albedo_color.a > 0.99:
		var image := albedo.get_image()
		if image != null and _is_opaque(image): value.fake_alpha += 1


static func _is_opaque(image: Image) -> bool:
	var small := _small(image)
	if small == null: return false
	for y in small.get_height():
		for x in small.get_width():
			if small.get_pixel(x, y).a < 0.97: return false
	return true


static func _saturation(image: Image) -> float:
	var small := _small(image)
	if small == null: return 0.0
	var sum := 0.0
	for y in small.get_height():
		for x in small.get_width(): sum += small.get_pixel(x, y).s
	return sum / (small.get_width() * small.get_height())


static func _small(image: Image) -> Image:
	var copy: Image = image.duplicate()
	if copy.is_compressed() and copy.decompress() != OK: return null
	if copy.has_mipmaps(): copy.clear_mipmaps()
	copy.resize(32, 32, Image.INTERPOLATE_BILINEAR)
	return copy


# --- Shape ----------------------------------------------------------------------

static func _measure_mesh(mesh, place: Transform3D, value: Dictionary) -> void:
	var points := PackedVector3Array()
	var corners := PackedInt32Array()
	for index in mesh.get_surface_count():
		if mesh is Mesh and mesh.surface_get_primitive_type(index) != Mesh.PRIMITIVE_TRIANGLES: continue
		var arrays := _arrays(mesh, index)
		if arrays.is_empty(): continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		value.surfaces += 1
		value.vertices += vertices.size()
		if arrays[Mesh.ARRAY_NORMAL] == null: value.no_normals += 1
		var first := points.size()
		points.append_array(vertices)
		var order = arrays[Mesh.ARRAY_INDEX]
		if order == null or order.is_empty(): order = PackedInt32Array(range(vertices.size()))
		if first == 0: corners.append_array(order)
		else:
			for corner in order: corners.append(corner + first)
	@warning_ignore("integer_division")
	var triangles := corners.size() / 3
	value.triangles += triangles
	if triangles == 0: return
	if triangles > MAX_TOPOLOGY_TRIANGLES:
		value.unread += 1
		return
	_measure_shape(points, corners, place, value)


static func _measure_shape(points: PackedVector3Array, corners: PackedInt32Array, place: Transform3D, value: Dictionary) -> void:
	var box := AABB(points[0], Vector3.ZERO)
	for point in points: box = box.expand(point)
	# Points at the same place are one point: seams of UVs and normals split them.
	var grid := maxf(box.size.length() * 1e-5, 1e-7)
	var places := {}
	var welded := PackedInt32Array()
	welded.resize(points.size())
	for index in points.size():
		var key := Vector3i((points[index] / grid).round())
		if not places.has(key): places[key] = places.size()
		welded[index] = places[key]
	var count := places.size()
	var parent := PackedInt32Array(range(count))
	var edges := {}
	var volume := 0.0
	var flat := 0
	for at in range(0, corners.size() - 2, 3):
		var a := welded[corners[at]]
		var b := welded[corners[at + 1]]
		var c := welded[corners[at + 2]]
		if a == b or b == c or a == c:
			flat += 1
			continue
		var p := points[corners[at]]
		var q := points[corners[at + 1]]
		var r := points[corners[at + 2]]
		volume -= p.dot(q.cross(r))
		value.area += (place.basis * (q - p)).cross(place.basis * (r - p)).length() / 2.0
		var key := a * count + b if a < b else b * count + a
		edges[key] = edges.get(key, 0) + 1
		key = b * count + c if b < c else c * count + b
		edges[key] = edges.get(key, 0) + 1
		key = a * count + c if a < c else c * count + a
		edges[key] = edges.get(key, 0) + 1
		a = _root(parent, a)
		parent[_root(parent, b)] = a
		parent[_root(parent, c)] = a
	var pieces := {}
	for index in points.size():
		var piece := _root(parent, welded[index])
		pieces[piece] = pieces[piece].expand(points[index]) if pieces.has(piece) else AABB(points[index], Vector3.ZERO)
	var least := box.size.length() * CRUMB_SIZE
	value.pieces += pieces.size()
	if pieces.size() > 1: value.crumbs += pieces.values().filter(func(piece): return piece.size.length() < least).size()
	value.flat += flat
	var border := PackedInt64Array()
	var all := {}
	var open := {}
	for key in edges:
		@warning_ignore("integer_division")
		var piece := _root(parent, key / count)
		all[piece] = all.get(piece, 0) + 1
		if edges[key] > 2: value.crossings += 1
		if edges[key] != 1: continue
		border.append(key)
		open[piece] = open.get(piece, 0) + 1
	if border.is_empty() and volume < 0: value.inside_out += 1
	# A leaf or a cloth is open on purpose: only a nearly closed piece has holes.
	var torn := PackedInt64Array()
	for key in border:
		@warning_ignore("integer_division")
		var piece := _root(parent, key / count)
		if open[piece] < all[piece] * OPEN_SHARE: torn.append(key)
	if torn.is_empty(): return
	var spots := PackedVector3Array()
	spots.resize(count)
	for index in points.size(): spots[welded[index]] = points[index]
	for loop: Array in _loops(torn, count):
		var hole := AABB(spots[loop[0]], Vector3.ZERO)
		for index in loop: hole = hole.expand(spots[index])
		if hole.size.length() < pieces[_root(parent, loop[0])].size.length() * HOLE_SIZE: value.holes += 1


static func _root(parent: PackedInt32Array, index: int) -> int:
	while parent[index] != index:
		parent[index] = parent[parent[index]]
		index = parent[index]
	return index


# The points of each closed line made of these edges.
static func _loops(border: PackedInt64Array, count: int) -> Array:
	var parent := {}
	var find := func(index: int) -> int:
		while parent.get(index, index) != index: index = parent[index]
		return index
	for key in border:
		@warning_ignore("integer_division")
		var a: int = find.call(key / count)
		var b: int = find.call(key % count)
		parent[a] = b
		parent[b] = b
	var loops := {}
	for index in parent: loops.get_or_add(find.call(index), []).append(index)
	return loops.values()
