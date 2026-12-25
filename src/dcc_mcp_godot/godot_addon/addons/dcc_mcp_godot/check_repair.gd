@tool
extends RefCounted
# Mends a 3D model: a hidden Blender works on a copy (check_repair.py), then the
# result is measured like any other model. Nothing enters the project until
# somebody asks to keep it.


const Texts = preload("res://addons/dcc_mcp_godot/check_text.gd")
const SCRIPT := "res://addons/dcc_mcp_godot/check_repair.py"
const WORKER := "res://addons/dcc_mcp_godot/check_worker.gd"
const KINDS := ["glb", "gltf", "obj", "fbx", "blend"]
const COLLISIONS := ["none", "convex"]
const LIMIT_MS := 600000
# A piece smaller than this share of the model is a crumb.
const CRUMB_SIZE := 0.01
# The shape may move by this share of its size, in percent.
const LARGEST_SHIFT := 1.5


static func parse(params: Dictionary) -> Dictionary:
	var save_as := str(params.get("save_as", ""))
	if not save_as.is_empty():
		if save_as.get_extension() != "glb" or not save_as.begins_with("res://") or save_as != save_as.simplify_path() or save_as.begins_with("res://addons/dcc_mcp_godot/"): return {"error": "save_as must be a .glb file of the project"}
	if params.has("job"): return {"job": str(params.job), "save_as": save_as} if not save_as.is_empty() else {"error": "Give save_as to keep the model of this job"}
	var path := str(params.get("path", ""))
	if path.get_extension().to_lower() not in KINDS: return {"error": "path must be a 3D model: %s" % ", ".join(KINDS)}
	if not FileAccess.file_exists(path): return {"error": "%s does not exist" % path}
	if not path.begins_with("res://") and not path.is_absolute_path(): return {"error": "path must start with res:// or be a complete path"}
	var collision := str(params.get("collision", "none"))
	if collision not in COLLISIONS: return {"error": "collision must be none or convex"}
	for name in ["triangles", "texture", "height"]:
		if params.has(name) and (not (params[name] is float or params[name] is int) or params[name] <= 0): return {"error": "%s must be a number above 0" % name}
	return {
		"path": path, "save_as": save_as, "collision": collision, "height": float(params.get("height", 0.0)),
		"triangles": int(params.get("triangles", 0)), "texture": int(params.get("texture", 0)),
		"pivot": params.get("pivot"), "repaint": bool(params.get("repaint", true)),
	}


static func run(lab, current: Dictionary) -> Dictionary:
	var wanted: Dictionary = current.scenario
	if wanted.has("job"): return _keep(lab, str(wanted.job), wanted.save_as)
	var blender := find_blender()
	if blender.is_empty(): return {"problem": "Blender was not found. Install it, or give its path in the editor settings: FileSystem > Import > Blender."}
	var source: String = ProjectSettings.globalize_path(wanted.path)
	lab._step(current, "measure")
	var before := await _measure(lab, current, source, wanted)
	if before.has("problem"): return before
	var budget: Dictionary = before.budget
	var wrong: Array = before.findings.map(func(finding): return finding.id)
	var folder: String = lab._runner.new_folder()
	if folder.is_empty(): return {"problem": "The temporary folder cannot be written"}
	var job := {
		"input": source, "folder": folder, "crumb_size": CRUMB_SIZE, "largest_shift": LARGEST_SHIFT, "pictures": true,
		"crumbs": "crumbs" in wrong, "holes": "holes" in wrong, "turn": "inside_out" in wrong, "normals": "no_normals" in wrong,
		"triangles": wanted.triangles if wanted.triangles > 0 else (int(budget.triangles) if "many_triangles" in wrong else 0),
		"texture": wanted.texture if wanted.texture > 0 else (int(budget.texture) if "big_texture" in wrong else 0),
		"opaque": "fake_alpha" in wrong, "height": wanted.height, "collision": wanted.collision == "convex", "repaint": wanted.repaint,
		"pivot": wanted.pivot if wanted.pivot is bool else "far_pivot" in wrong,
	}
	FileAccess.open(folder.path_join("job.json"), FileAccess.WRITE).store_string(JSON.stringify(job))
	lab._step(current, "repair")
	var command := [blender, "--background", "--factory-startup", "--disable-autoexec", "--python", ProjectSettings.globalize_path(SCRIPT), "--", folder.path_join("job.json")]
	var result: Dictionary = (await lab._games(current, [{"command": command, "answer": folder.path_join("result.json"), "limit_ms": LIMIT_MS}]))[0]
	if current.status != "running" or result.status != "passed":
		lab._runner.remove_folder(folder)
		return {} if current.status != "running" else {"problem": "Blender could not repair it: %s" % result.failure.message}
	lab._step(current, "measure")
	var after := await _measure(lab, current, folder.path_join("repaired.glb"), wanted)
	if after.has("problem"): return after
	var value := {
		"verdict": "repaired", "path": wanted.path, "before": describe(before), "after": describe(after),
		"still_wrong": after.findings.map(func(finding): return Texts.problem(finding)), "report": result.report, "blender": result.blender,
		"pictures": {"before": folder.path_join("before.png"), "after": folder.path_join("after.png")},
	}
	if result.report.get("budget_too_low", false): value.advice = "Fewer triangles would have changed the shape by more than %s %% of its size." % LARGEST_SHIFT
	# The files stay until the editor closes, so that the model can still be kept.
	current.repaired = folder.path_join("repaired.glb")
	for finding in after.findings: finding.level = Texts.level_of(finding)
	current.findings = after.findings
	if wanted.save_as.is_empty(): value.note = "Nothing was changed in the project. To keep this model, call repair_model with this job and save_as."
	else: value.merge(_save(current, wanted.save_as))
	return value


static func _measure(lab, current: Dictionary, file: String, wanted: Dictionary) -> Dictionary:
	var budget := {}
	if wanted.triangles > 0: budget.triangles = wanted.triangles
	if wanted.texture > 0: budget.texture = wanted.texture
	var job := {
		"script": WORKER, "area": "models", "raw": file, "files": PackedStringArray(), "paths": [], "budget": budget, "addons": false, "packs": [], "settings": {},
		"work_ms": 60000, "limit_ms": 90000, "seed": 1, "frames": 0, "compare": false, "may_quit": false,
	}
	var result: Dictionary = (await lab._games(current, [job]))[0]
	if result.status != "passed": return {"problem": "This model could not be measured: %s" % result.get("failure", {}).get("message", result.status)}
	if result.facts.models.is_empty(): return {"problem": "This model has no surface, or cannot be opened"}
	return {"model": result.facts.models[0], "findings": result.findings, "budget": result.facts.budget}


static func describe(measured: Dictionary) -> Dictionary:
	var model: Dictionary = measured.model
	return {
		"triangles": model.triangles, "surfaces": model.surfaces, "texture": model.texture_side, "bones": model.bones, "holes": model.holes, "crumbs": model.crumbs,
		"size_m": [snappedf(model.size.x, 0.001), snappedf(model.size.y, 0.001), snappedf(model.size.z, 0.001)], "megabytes": snappedf(model.bytes / 1048576.0, 0.01),
	}


static func _keep(lab, id: String, save_as: String) -> Dictionary:
	var job: Dictionary = lab._jobs.get(id, {})
	if not FileAccess.file_exists(job.get("repaired", "")): return {"problem": "No repaired model is left for this job. Repair it again."}
	return {"verdict": "kept"}.merged(_save(job, save_as))


static func _save(job: Dictionary, save_as: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(save_as.get_base_dir())
	var error := DirAccess.copy_absolute(job.repaired, ProjectSettings.globalize_path(save_as))
	if error != OK: return {"problem": "%s could not be written: %s" % [save_as, error_string(error)]}
	var files := EditorInterface.get_resource_filesystem()
	if ResourceLoader.exists(save_as): files.reimport_files([save_as])
	elif not files.is_scanning(): files.scan()
	return {"saved": save_as}


# --- Blender --------------------------------------------------------------------

static func find_blender() -> String:
	var settings := EditorInterface.get_editor_settings()
	var windows := OS.get_name() == "Windows"
	var name := "blender.exe" if windows else "blender"
	for setting in ["filesystem/import/blender/blender_path", "filesystem/import/blender/blender3_path"]:
		if not settings.has_setting(setting): continue
		var given := str(settings.get_setting(setting))
		for path in [given, given.path_join(name)]:
			if not given.is_empty() and FileAccess.file_exists(path): return path
	for folder in OS.get_environment("PATH").split(";" if windows else ":", false):
		if FileAccess.file_exists(folder.path_join(name)): return folder.path_join(name)
	if not windows:
		for path in ["/snap/bin/blender", "/var/lib/flatpak/exports/bin/org.blender.Blender"]:
			if FileAccess.file_exists(path): return path
		return ""
	var home := OS.get_environment("ProgramFiles").path_join("Blender Foundation")
	var versions := Array(DirAccess.get_directories_at(home)) if DirAccess.dir_exists_absolute(home) else []
	versions.sort_custom(func(left, right): return left.naturalnocasecmp_to(right) > 0)
	for version in versions:
		if FileAccess.file_exists(home.path_join(version).path_join(name)): return home.path_join(version).path_join(name)
	return ""
