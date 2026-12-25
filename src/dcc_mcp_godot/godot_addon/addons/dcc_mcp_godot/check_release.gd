extends "res://addons/dcc_mcp_godot/check_base.gd"
# Finds what must not leave with the game, and what will be missing from it.

const TEXT_FILES := ["gd", "cs", "tscn", "tres", "cfg", "json", "txt", "csv", "gdshader", "godot", "xml", "yaml", "yml", "ini", "env"]
const WORK_FILES := ["psd", "kra", "xcf", "ase", "aseprite", "bak", "tmp", "log", "zip", "7z", "rar", "exe", "blend1", "orig", "rej"]
const WORK_FOLDERS := ["test", "tests", "debug", "tmp", "temp", "old", "backup", "backups", "wip", "sandbox"]
const NEEDS_LICENSE := {"font": ["ttf", "otf", "woff", "woff2"], "sound": ["ogg", "mp3", "wav"], "model": ["glb", "gltf", "fbx", "blend", "obj"]}
const LICENSE_NAMES := ["license", "licence", "copying", "credits", "attribution", "ofl", "readme", "notice"]
# The name is all that may ever be shown: a report must not leak the key again.
const SECRETS := {
	"OpenAI / Anthropic": "\\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{24,}",
	"Amazon": "\\bAKIA[0-9A-Z]{16}\\b",
	"GitHub": "\\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})",
	"Google": "\\bAIza[0-9A-Za-z_-]{35}\\b",
	"Slack": "\\bxox[baprs]-[0-9A-Za-z-]{12,}",
	"Discord": "discord(?:app)?\\.com/api/webhooks/\\d+/[\\w-]{20,}",
	"private key": "-----BEGIN [A-Z ]*PRIVATE KEY-----",
}
const MAYBE_SECRET := "(?i)\\b\\w*(?:password|passwd|secret|api_?key|access_?token|auth_?token)\\w*\"?\\s*(?::\\s*\\w+\\s*)?(?::=|=|:)\\s*\"([^\"\\s]{12,})\""
const LOCAL_ADDRESS := "https?://(?:localhost|127\\.0\\.0\\.1|192\\.168\\.\\d+\\.\\d+|10\\.\\d+\\.\\d+\\.\\d+)"
const SENSITIVE := ["access_fine_location", "access_coarse_location", "access_background_location", "camera", "record_audio", "read_contacts", "write_contacts", "read_sms", "send_sms", "read_phone_state", "call_phone", "read_calendar", "write_calendar", "read_external_storage", "write_external_storage", "manage_external_storage", "system_alert_window", "request_install_packages"]

var _references := {}


func run() -> void:
	_check_identity()
	_check_secrets()
	_check_presets()
	_check_leftovers()
	_check_licenses()
	_check_unused()


func _check_identity() -> void:
	if str(ProjectSettings.get_setting("application/run/main_scene", "")).is_empty(): add("no_main_scene", "res://project.godot")
	if str(ProjectSettings.get_setting("application/config/name", "")).is_empty(): add("no_name", "res://project.godot")
	if str(ProjectSettings.get_setting("application/config/version", "")).is_empty(): add("no_version", "res://project.godot")
	if str(ProjectSettings.get_setting("application/config/icon", "")).is_empty(): add("no_icon", "res://project.godot")


func _check_secrets() -> void:
	var patterns := {}
	for name in SECRETS: patterns[name] = RegEx.create_from_string(SECRETS[name])
	var maybe := RegEx.create_from_string(MAYBE_SECRET)
	var local := RegEx.create_from_string(LOCAL_ADDRESS)
	var prints := 0
	var print_call := RegEx.create_from_string("(?m)^\\s*(?:print|prints|print_debug|printt)\\(")
	for path in files_of(TEXT_FILES):
		if out_of_time(): return
		var text := text_of(path)
		var starts := line_starts(text)
		var found := false
		for name in patterns:
			for item in patterns[name].search_all(text):
				found = true
				add("secret", path, line_at(starts, item.get_start()), [name])
		if path.get_extension() not in ["gd", "cs", "json", "cfg", "env"]: continue
		if not found:
			for item in maybe.search_all(text):
				if _looks_random(item.get_string(1)): add("maybe_secret", path, line_at(starts, item.get_start()))
		var code := without_comments(text) if path.get_extension() == "gd" else text
		for item in local.search_all(code): add("local_address", path, line_at(starts, item.get_start()), [item.get_string()])
		if path.get_extension() == "gd": prints += print_call.search_all(code).size()
	if prints > 0: add("prints", "", 0, [prints])


static func _looks_random(value: String) -> bool:
	if value.begins_with("res://") or value.begins_with("user://") or value.begins_with("http"): return false
	var digits := 0
	var letters := 0
	for index in value.length():
		if value[index].is_valid_int(): digits += 1
		elif value[index].to_lower() != value[index].to_upper(): letters += 1
	return digits >= 3 and letters >= 3


func _check_presets() -> void:
	var presets := ConfigFile.new()
	if not FileAccess.file_exists("res://export_presets.cfg") or presets.load("res://export_presets.cfg") != OK or not presets.has_section("preset.0"):
		add("no_preset", "res://project.godot")
		return
	var index := 0
	var read := []
	while presets.has_section("preset.%d" % index):
		var section := "preset.%d" % index
		var options := section + ".options"
		index += 1
		var name := str(presets.get_value(section, "name", section))
		var platform := str(presets.get_value(section, "platform", ""))
		read.append({"name": name, "platform": platform, "include": str(presets.get_value(section, "include_filter", "")), "exclude": str(presets.get_value(section, "exclude_filter", ""))})
		if str(presets.get_value(section, "export_path", "")).is_empty(): add("no_export_path", "res://export_presets.cfg", 0, [name])
		if platform != "Android" or not presets.has_section(options): continue
		if "example" in str(presets.get_value(options, "package/unique_name", "")): add("example_package", "res://export_presets.cfg", 0, [name, str(presets.get_value(options, "package/unique_name", ""))])
		var asked := SENSITIVE.filter(func(permission): return bool(presets.get_value(options, "permissions/" + permission, false)))
		if not asked.is_empty(): add("permissions", "res://export_presets.cfg", 0, [name, ", ".join(asked)])
	facts.presets = read


func _check_leftovers() -> void:
	var folders := {}
	for path: String in files_of(WORK_FILES): add("work_file", path, 0, [String.humanize_size(_size(path))])
	for path: String in job.files:
		if path.begins_with("res://addons/") and not job.addons: continue
		for part in path.get_base_dir().trim_prefix("res://").split("/"):
			if part.to_lower() not in WORK_FOLDERS: continue
			var folder := path.substr(0, path.find("/" + part + "/") + part.length() + 1) if ("/" + part + "/") in path else path.get_base_dir()
			folders[folder] = folders.get(folder, 0) + 1
			break
	for folder in folders: add("work_folder", folder, 0, [folders[folder]])


static func _size(path: String) -> int:
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_length() if file != null else 0


# A font, a sound or a model with no licence anywhere above it.
func _check_licenses() -> void:
	var covered := {}
	for path: String in job.files:
		var name := path.get_file().to_lower()
		if LICENSE_NAMES.any(func(word): return name.begins_with(word) or name.get_basename().ends_with(word)): covered[path.get_base_dir()] = true
	# A file at the root speaks of the game itself, unless it lists credits.
	if not Array(job.files).any(func(path): return path.get_base_dir() == "res://" and ("credit" in path.to_lower() or "attribution" in path.to_lower())): covered.erase("res://")
	var missing := {}
	for kind in NEEDS_LICENSE:
		for path: String in files_of(NEEDS_LICENSE[kind]):
			var folder := path.get_base_dir()
			var above := folder
			while not covered.has(above) and above.length() > 6: above = above.get_base_dir()
			if not covered.has(above): missing.get_or_add([folder, kind], []).append(path.get_file())
	for key in missing: add("no_license", key[0], 0, [missing[key].size(), key[1], ", ".join(missing[key].slice(0, 3))])


# --- What the game never asks for -----------------------------------------------

func _check_unused() -> void:
	var listed := {}
	for path in job.files: listed[path] = true
	var dynamic := false
	var literal := RegEx.create_from_string("(?:res|uid)://[^\"'\\s\\]]*")
	for path in files_of(["gd", "tscn", "tres", "cfg", "json", "gdshader", "gdshaderinc", "gltf"]) + ["res://project.godot"]:
		var text := text_of(path)
		var uses := {}
		for item in literal.search_all(text):
			var used := item.get_string().get_slice("::", 0).trim_suffix("/")
			if used.begins_with("uid://"): used = ResourceUID.get_id_path(ResourceUID.text_to_id(used)) if ResourceUID.has_id(ResourceUID.text_to_id(used)) else ""
			if listed.has(used): uses[used] = true
			# A folder, or a name that is put together: any file below may be used.
			elif used.length() > 6 and path.get_extension() in ["gd", "json", "cfg"]:
				var start := used.get_slice("%", 0).get_slice("{", 0)
				uses["*" + start] = true
			elif used == "res:" and path.get_extension() == "gd": dynamic = true
		_references[path] = uses
	var classes := {}
	for item in ProjectSettings.get_global_class_list(): classes[str(item["class"])] = str(item.path)
	var word := RegEx.create_from_string("\\b[A-Z]\\w+\\b")
	for path in files_of(["gd"]):
		for item in word.search_all(text_of(path)):
			if classes.has(item.get_string()): _references[path][classes[item.get_string()]] = true
	var reached := {}
	var open: Array = ["res://project.godot"] + files_of(["cs", "gdextension"])
	var prefixes := {}
	while not open.is_empty():
		var path: String = open.pop_back()
		if reached.has(path): continue
		reached[path] = true
		for used: String in _references.get(path, {}):
			if not used.begins_with("*"): open.append(used)
			elif not prefixes.has(used):
				prefixes[used] = true
				for other: String in job.files:
					if other.begins_with(used.trim_prefix("*")): open.append(other)
	var unused := []
	var bytes := 0
	for path: String in files_of(["png", "jpg", "jpeg", "webp", "svg", "hdr", "exr", "ogg", "wav", "mp3", "glb", "gltf", "fbx", "obj", "tscn", "tres", "gd", "gdshader", "ttf", "otf"]):
		if reached.has(path): continue
		unused.append([_size(path), path])
		bytes += unused.back()[0]
	unused.sort_custom(func(left, right): return left[0] > right[0])
	facts.unused = unused.slice(0, 60).map(func(item): return item[1])
	if not unused.is_empty() and not dynamic: add("unused_files", unused[0][1], 0, [unused.size(), String.humanize_size(bytes)])
