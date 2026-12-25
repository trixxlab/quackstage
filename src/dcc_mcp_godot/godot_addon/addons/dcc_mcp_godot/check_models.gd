extends "res://addons/dcc_mcp_godot/check_base.gd"
# Holds each 3D model against the technical budget of the game, then against
# the other models of the project: the one that does not look like the rest is
# the one a player will notice.

const Measure = preload("res://addons/dcc_mcp_godot/check_mesh.gd")
const MODELS := ["glb", "gltf", "fbx", "obj", "blend", "dae"]
# {renderer: [triangles, side of a texture, materials]}
const BUDGETS := {
	"forward_plus": [100000, 4096, 8],
	"mobile": [30000, 2048, 5],
	"gl_compatibility": [20000, 2048, 4],
}
const SMALLEST := 0.01
const LARGEST := 500.0
const DENSE := 5000
const MIN_FOR_STYLE := 6
const STYLE := {"detail": 8.0, "texture": 6.0}


func run() -> void:
	var renderer := str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	var usual: Array = BUDGETS.get(renderer, BUDGETS.forward_plus)
	var budget := {"triangles": usual[0], "texture": usual[1], "materials": usual[2]}
	budget.merge(job.budget, true)
	facts.budget = budget
	var models := []
	# A single file, inside the project or not, read without importing it.
	for path in [job.raw] if job.has("raw") else files_of(MODELS):
		if not job.paths.is_empty() and not job.paths.any(func(wanted): return path == wanted or path.begins_with(wanted.trim_suffix("/") + "/")): continue
		if out_of_time(): break
		if not job.has("raw") and _is_waiting(path):
			add("import_pending", path)
			continue
		var root := Measure.open(path)
		if root == null:
			add("not_imported", path)
			continue
		var value := Measure.measure(root)
		root.free()
		value.file = path
		value.bytes = FileAccess.open(path, FileAccess.READ).get_length()
		if value.triangles == 0: continue
		var before := findings.size()
		_judge(path, value, budget)
		value.ready = findings.slice(before).all(func(finding): return finding.id == "no_lod" or finding.get("severity") == "info")
		models.append(value)
	if job.paths.is_empty() and not job.has("raw"): _compare(models)
	facts.models = models


func _judge(path: String, value: Dictionary, budget: Dictionary) -> void:
	if value.triangles > int(budget.triangles): add("many_triangles", path, 0, [value.triangles, int(budget.triangles)])
	if value.texture_side > int(budget.texture): add("big_texture", path, 0, [value.texture_side, int(budget.texture)])
	if value.surfaces > int(budget.materials): add("many_materials", path, 0, [value.surfaces, int(budget.materials)])
	# Hand-made simple models often leave out the faces nobody sees.
	if value.holes > 0: add("holes", path, 0, [value.holes], "", "info" if value.triangles < DENSE else "")
	if value.inside_out > 0: add("inside_out", path, 0, [value.inside_out])
	if value.crumbs > 0: add("crumbs", path, 0, [value.crumbs])
	if value.no_uv > 0: add("no_uv", path)
	if value.no_normals > 0: add("no_normals", path)
	if value.fake_alpha > 0: add("fake_alpha", path)
	if value.pivot_distance > maxf(0.05, value.longest * 0.25): add("far_pivot", path, 0, ["%.2f" % value.pivot_distance])
	if value.longest < SMALLEST or value.longest > LARGEST: add("odd_size", path, 0, ["%.3f" % value.longest])
	if value.uneven_scale: add("uneven_scale", path)
	if value.triangles > DENSE:
		var settings := ConfigFile.new()
		if settings.load(path + ".import") == OK and not settings.get_value("params", "meshes/generate_lods", true): add("no_lod", path, 0, [value.triangles])


# Copied into the project, but the editor has not read it yet.
static func _is_waiting(path: String) -> bool:
	if path.get_extension().to_lower() in ["tres", "res", "tscn", "scn", "mesh"]: return false
	var settings := ConfigFile.new()
	if settings.load(path + ".import") != OK: return true
	var made := str(settings.get_value("remap", "path", ""))
	return bool(settings.get_value("remap", "valid", true)) and not made.is_empty() and not FileAccess.file_exists(made)


# --- One model against the others -----------------------------------------------

func _compare(models: Array) -> void:
	for aspect in STYLE:
		var measured := {}
		for value in models:
			if value.area <= 0.0001: continue
			if aspect == "detail": measured[value.file] = value.triangles / value.area
			elif value.texture_side > 0: measured[value.file] = value.texture_side / sqrt(value.area)
		if measured.size() < MIN_FOR_STYLE: continue
		var middle := _middle(measured.values())
		# The usual distance to the middle, so that a varied project is not nagged.
		var spread := _middle(measured.values().map(func(item): return absf(log(item / middle))))
		for file in measured:
			var gap := log(measured[file] / middle)
			if absf(gap) > maxf(log(STYLE[aspect]), spread * 4.0): add("odd_" + aspect, file, 0, ["%.0f" % exp(absf(gap)), "+" if gap > 0 else "-"])


static func _middle(values: Array) -> float:
	values = values.duplicate()
	values.sort()
	@warning_ignore("integer_division")
	return values[values.size() / 2]
