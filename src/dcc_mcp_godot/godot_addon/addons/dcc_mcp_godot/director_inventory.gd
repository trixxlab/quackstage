extends RefCounted
## Explicit read-only scene inventory. Do not retain Nodes, RIDs, scripts or shader source.
const SURFACES := 16
const OWNERS := 32
var _root: Node
var _examples: int
var _bodies := {"total": 0, "areas": 0, "shapes": 0, "disabled_shapes": 0, "without_shape": 0,
	"no_layers": 0, "rigid": 0, "sleeping": 0, "frozen": 0, "classes": {}, "layers": {},
	"max_speed_2d": 0.0, "max_speed_3d": 0.0, "examples": []}
var _effects := {"total": 0, "emitting": 0, "configured": 0, "emitting_capacity": 0,
	"gpu": 0, "cpu": 0, "one_shot": 0, "classes": {}, "examples": []}
var _visuals := {"mesh_nodes": 0, "multimesh_instances": 0, "material_slots": 0,
	"materials": 0, "shaders": 0, "shader_materials": 0, "material_types": {},
	"material_examples": [], "shader_examples": []}
var _cut := {"surface_lists": 0, "shape_owner_lists": 0}
var _materials := {}
var _shaders := {}

func scan(root: Node, limit: int, examples: int, budget_ms: int) -> Dictionary:
	_root = root
	_examples = examples
	var start := Time.get_ticks_usec()
	var deadline := start + budget_ms * 1000
	var queue: Array[Node] = [root]
	var i := 0
	var clipped := false
	var expired := false
	while i < queue.size():
		if Time.get_ticks_usec() >= deadline:
			expired = true
			break
		var node := queue[i]
		i += 1
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if node is CollisionObject3D or node is CollisionObject2D:
			_physics(node)
		if node is GPUParticles3D or node is GPUParticles2D or node is CPUParticles3D or node is CPUParticles2D:
			_particles(node)
		_graphics(node)
		var count := node.get_child_count()
		var accepted := mini(limit - queue.size(), count)
		if accepted < count:
			clipped = true
		for k in accepted:
			queue.append(node.get_child(k))
	var elapsed := (Time.get_ticks_usec() - start) * .001
	_root = null
	return {"schema": "director.inventory.v1", "visited": i, "node_limit": limit,
		"node_limit_hit": clipped, "truncated": clipped or expired or _cut.surface_lists > 0 or _cut.shape_owner_lists > 0,
		"budget_ms": budget_ms, "elapsed_ms": elapsed, "budget_exceeded": elapsed >= budget_ms,
		"partial_lists": _cut, "physics": _bodies, "particles": _effects, "render": _visuals}

func _where(node: Node) -> String:
	return str(_root.get_path_to(node)).left(128)

func _physics(node: Node) -> void:
	var type := node.get_class()
	var area := node is Area3D or node is Area2D
	_bodies.total += 1
	_bodies.areas += int(area)
	_bodies.classes[type] = _bodies.classes.get(type, 0) + 1
	var layer: int = node.collision_layer
	if layer == 0:
		_bodies.no_layers += 1
	for bit in 32:
		if layer & (1 << bit):
			var key := str(bit + 1)
			_bodies.layers[key] = _bodies.layers.get(key, 0) + 1
	var owners: Array = node.get_shape_owners()
	if owners.size() > OWNERS:
		_cut.shape_owner_lists += 1
	var shapes := 0
	var disabled := 0
	for k in mini(OWNERS, owners.size()):
		var amount: int = node.shape_owner_get_shape_count(owners[k])
		shapes += amount
		if node.is_shape_owner_disabled(owners[k]):
			disabled += amount
	_bodies.shapes += shapes
	_bodies.disabled_shapes += disabled
	if shapes == 0 and owners.size() <= OWNERS:
		_bodies.without_shape += 1
	var speed := 0.0
	if node is RigidBody2D or node is RigidBody3D:
		_bodies.rigid += 1
		_bodies.sleeping += int(node.sleeping)
		_bodies.frozen += int(node.freeze)
		speed = node.linear_velocity.length()
	elif node is CharacterBody2D or node is CharacterBody3D:
		speed = node.velocity.length()
	if node is CollisionObject3D:
		_bodies.max_speed_3d = maxf(_bodies.max_speed_3d, speed)
	else:
		_bodies.max_speed_2d = maxf(_bodies.max_speed_2d, speed)
	if _bodies.examples.size() < _examples:
		_bodies.examples.append({"path": _where(node), "type": type, "layer": layer,
			"mask": node.collision_mask, "shapes": shapes, "disabled": disabled, "speed": speed})

func _particles(node: Node) -> void:
	var gpu := node is GPUParticles3D or node is GPUParticles2D
	var type := node.get_class()
	var amount: int = node.amount
	var ratio: float = node.amount_ratio if gpu else 1.0
	_effects.total += 1
	_effects.classes[type] = _effects.classes.get(type, 0) + 1
	_effects.gpu += int(gpu)
	_effects.cpu += int(not gpu)
	_effects.one_shot += int(node.one_shot)
	_effects.configured += amount
	if node.emitting:
		_effects.emitting += 1
		_effects.emitting_capacity += roundi(amount * ratio)
	if gpu:
		_material(node.process_material)
	if node is GPUParticles3D:
		for i in node.draw_passes:
			_mesh(node.get_draw_pass_mesh(i))
	elif node is CPUParticles3D:
		_mesh(node.mesh)
	if _effects.examples.size() < _examples:
		_effects.examples.append({"path": _where(node), "type": type, "amount": amount,
			"ratio": ratio, "emitting": node.emitting, "one_shot": node.one_shot,
			"lifetime": node.lifetime, "local": node.local_coords})

func _graphics(node: Node) -> void:
	if node is CanvasItem:
		_material(node.material)
	if node is GeometryInstance3D:
		_material(node.material_override)
		_material(node.material_overlay)
	if node is MeshInstance3D and node.mesh:
		_visuals.mesh_nodes += 1
		if not node.material_override:
			_mesh(node.mesh, node)
	if (node is MultiMeshInstance3D or node is MultiMeshInstance2D) and node.multimesh:
		var instances: MultiMesh = node.multimesh
		_visuals.mesh_nodes += 1
		_visuals.multimesh_instances += instances.instance_count if instances.visible_instance_count < 0 else instances.visible_instance_count
		if node is MultiMeshInstance2D or not node.material_override:
			_mesh(instances.mesh)

func _mesh(mesh: Mesh, owner: MeshInstance3D = null) -> void:
	if not mesh:
		return
	var count := mesh.get_surface_count()
	if count > SURFACES:
		_cut.surface_lists += 1
	for i in mini(SURFACES, count):
		_material(owner.get_active_material(i) if owner else mesh.surface_get_material(i))

func _material(mat: Material) -> void:
	if not mat:
		return
	_visuals.material_slots += 1
	var id := mat.get_instance_id()
	if _materials.has(id):
		var example: int = _materials[id]
		if example >= 0:
			_visuals.material_examples[example].refs += 1
		return
	var type := mat.get_class()
	_visuals.materials += 1
	_visuals.material_types[type] = _visuals.material_types.get(type, 0) + 1
	_materials[id] = -1
	var shader_tag := 0
	if mat is ShaderMaterial:
		_visuals.shader_materials += 1
		var shader: Shader = mat.shader
		if shader:
			var sid := shader.get_instance_id()
			if not _shaders.has(sid):
				_visuals.shaders += 1
				_shaders[sid] = _visuals.shaders
				if _visuals.shader_examples.size() < _examples:
					_visuals.shader_examples.append({"tag": _shaders[sid], "mode": shader.get_mode(), "asset": _asset(shader)})
			shader_tag = _shaders[sid]
	if _visuals.material_examples.size() < _examples:
		_materials[id] = _visuals.material_examples.size()
		_visuals.material_examples.append({"type": type, "asset": _asset(mat), "shader": shader_tag, "refs": 1})

static func _asset(asset: Resource) -> String:
	return asset.resource_path.left(128) if asset.resource_path.begins_with("res://") else "<embedded>"
