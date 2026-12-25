@tool
extends "res://addons/dcc_mcp_godot/plugin.gd"
# Runs the real editor plugin without a bridge: requests enter where a socket
# message would and replies are collected instead of being sent.

var _replies := {}
var _request := 0
var _checks := 0
var _failures := 0
var _studio_checks


func _connect_bridge() -> void:
	pass


func _send_json(value: Dictionary) -> void:
	super(value)
	if value.get("type") == "response": _replies[value.get("id")] = value


func _bridge_is_open() -> bool:
	return true


func _enter_tree() -> void:
	super()
	match OS.get_environment("DCC_RELIABILITY_SUITE"):
		"editor": _run_editor.call_deferred()
		"play": _run_play.call_deferred()
		"studio", "lab", "check", "world", "screens", "tune", "bricks", "receipt":
			_studio_checks = load("res://addons/reliability/%s_checks.gd" % OS.get_environment("DCC_RELIABILITY_SUITE")).new()
			_studio_checks.run.call_deferred(self)


func check(name: String, ok: bool, detail = "") -> void:
	_checks += 1
	if not ok: _failures += 1
	print("CHECK|%s|%s|%s" % ["ok" if ok else "FAIL", name, str(detail).replace("\n", " / ")])


func done() -> void:
	print("DONE|%d|%d" % [_checks, _failures])
	get_tree().quit()


func frames(count: int) -> void:
	for index in count: await get_tree().process_frame


func files_ready() -> void:
	var deadline := Time.get_ticks_msec() + 15000
	await frames(3)
	while EditorInterface.get_resource_filesystem().is_scanning() and Time.get_ticks_msec() < deadline: await frames(5)


func pause(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func post(action: String, params := {}) -> String:
	_request += 1
	var id := "check-%d" % _request
	_execute_bridge_request({"id": id, "method": action if "." in action else "capability." + action, "params": params})
	return id


func reply(id: String, limit_ms := 9000) -> Dictionary:
	var deadline := Time.get_ticks_msec() + limit_ms
	while not _replies.has(id) and Time.get_ticks_msec() < deadline: await get_tree().process_frame
	if not _replies.has(id): return {"__error__": "no reply"}
	var value: Dictionary = _replies[id]
	return value.result if value.has("result") else {"__error__": value.error.message}


func ask(action: String, params := {}, limit_ms := 9000) -> Dictionary:
	return await reply(post(action, params), limit_ms)


func entry(result: Dictionary, text: String) -> Dictionary:
	for item in result.get("messages", []):
		if text in str(item.get("message", "")): return item
	return {}


func node(path: String) -> Node:
	return EditorInterface.get_edited_scene_root().get_node_or_null(path)


# --- Editor suite ------------------------------------------------------------

func _run_editor() -> void:
	# The first scan imports dot.png; before that it is not a texture yet.
	var deadline := Time.get_ticks_msec() + 20000
	while not ResourceLoader.exists("res://dot.png") and Time.get_ticks_msec() < deadline: await frames(5)
	await _check_editor_errors()
	await _check_validate_script()
	EditorInterface.open_scene_from_path("res://edit.tscn")
	await frames(10)
	await _check_property_writes()
	await _check_domain_writes()
	await _check_cross_scene()
	done()


func _check_editor_errors() -> void:
	push_error("editor failure 42")
	push_warning("editor warning 43")
	print("editor print 44")
	var errors := await ask("get_editor_errors")
	var item := entry(errors, "editor failure 42")
	check("editor push_error is reported", item.get("level") == "error" and item.get("source") == "editor", errors)
	if Engine.get_version_info().hex >= 0x040500:
		check("editor error names its script line", str(item.get("file")).ends_with("plugin.gd") and int(item.get("line", 0)) > 0, item)
	check("editor warning is reported", entry(errors, "editor warning 43").get("level") == "warning", errors)
	check("prints stay out of the error list", entry(errors, "editor print 44").is_empty())
	var log := await ask("get_output_log")
	check("prints are in the output log", not entry(log, "editor print 44").is_empty(), log)
	push_warning("Missing .uid file for path \"res://addons/dcc_mcp_godot/lab.gd\". The file was re-created from cache.")
	push_warning("Missing .uid file for path \"res://hero.gd\". The file was re-created from cache.")
	errors = await ask("get_editor_errors")
	check("only the uid warnings of the project are reported", entry(errors, "dcc_mcp_godot/lab.gd").is_empty() and not entry(errors, "res://hero.gd").is_empty(), errors)
	# An action of the addon that breaks must answer at once, with the reason.
	var commands = _commands
	_commands = Broken.new(commands)
	var started := Time.get_ticks_msec()
	var broken := await ask("get_scene_tree")
	_commands = commands
	check("a broken action answers at once", "stopped on an error of its own" in str(broken.get("__error__")) and Time.get_ticks_msec() - started < 1000, broken)
	if Engine.get_version_info().hex >= 0x040500: check("it names the faulty line", "plugin.gd:" in str(broken.get("__error__")), broken)
	push_error("editor failure 45")
	var newer := await ask("get_editor_errors", {"since": errors.get("next_since", -1)})
	check("since returns only newer entries", entry(newer, "failure 42").is_empty() and not entry(newer, "failure 45").is_empty(), newer)
	for index in 50: push_error("same failure")
	errors = await ask("get_editor_errors")
	check("repeated errors are counted, not listed", entry(errors, "same failure").get("count") == 50, entry(errors, "same failure"))
	await ask("clear_output")
	errors = await ask("get_editor_errors")
	check("clear_output clears the list", errors.get("messages", [0]).is_empty(), errors)


func _check_validate_script() -> void:
	var source := "extends Node\n\nfunc _ready():\n\tvar x: int = \"text\"\n\tfoo.bar()\n"
	var report := await ask("validate_script", {"source": source})
	var lines: Array = report.get("errors", []).map(func(item): return int(item.line))
	check("validate_script reports each faulty line", report.get("valid") == false and lines.has(4) and lines.has(5), report)
	report = await ask("validate_script", {"path": "res://hero.gd"})
	check("a valid class_name script is valid", report.get("valid") == true and report.get("errors", [0]).is_empty(), report)
	report = await ask("validate_script", {"path": "res://hero.gd", "source": FileAccess.get_file_as_string("res://hero.gd") + "\nfunc broken():\n\tnope()\n"})
	check("a broken edit of a class_name script is located", report.get("valid") == false and report.get("errors", []).size() == 1, report)
	check("validation leaves the loaded class alone", load("res://hero.gd").new() is Node2D)
	var errors := await ask("get_editor_errors")
	check("validation does not pollute the error list", errors.get("messages", [0]).is_empty(), errors)


func _check_property_writes() -> void:
	var refused := await ask("add_node", {"type": "Node2D", "name": "Stray", "position": [50, 60]})
	check("add_node refuses a stray parameter", "position" in str(refused.get("__error__", "")) and node("Stray") == null, refused)
	refused = await ask("add_node", {"type": "Node2D", "name": "Bad", "properties": {"position": "nowhere"}})
	check("add_node refuses an impossible value", refused.has("__error__") and node("Bad") == null, refused)
	var made := await ask("add_node", {"type": "Sprite2D", "name": "Pic", "properties": {"position": [50, 60], "texture": "res://dot.png"}})
	var pic := node("Pic") as Sprite2D
	check("add_node applies properties", pic != null and pic.position == Vector2(50, 60) and pic.texture != null, made)
	pic.texture = null
	var writes := [
		["texture", "res://dot.png", func(): return pic.texture is Texture2D],
		["modulate", [1, 0, 0, 1], func(): return pic.modulate == Color(1, 0, 0, 1)],
		["modulate", "#00ff00", func(): return pic.modulate == Color(0, 1, 0, 1)],
		["modulate", "red", func(): return pic.modulate == Color.RED],
		["region_rect", [1, 2, 3, 4], func(): return pic.region_rect == Rect2(1, 2, 3, 4)],
		["region_rect", {"position": [5, 6], "size": [7, 8]}, func(): return pic.region_rect == Rect2(5, 6, 7, 8)],
		["position", "Vector2(7, 8)", func(): return pic.position == Vector2(7, 8)],
		["position", {"x": 9, "y": 10}, func(): return pic.position == Vector2(9, 10)],
		["texture_filter", "Nearest", func(): return pic.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST],
		["z_index", 5.0, func(): return pic.z_index == 5],
		["texture", null, func(): return pic.texture == null],
	]
	for write in writes:
		var written := await ask("update_property", {"node_path": "Pic", "property": write[0], "value": write[1]})
		check("update_property %s = %s" % [write[0], write[1]], written.get("updated") == true and write[2].call(), [written, pic.get(write[0])])
	var before := pic.modulate
	await ask("update_property", {"node_path": "Pic", "property": "modulate", "value": [0, 0, 1]})
	var manager := get_undo_redo()
	manager.get_history_undo_redo(manager.get_object_history_id(pic)).undo()
	check("a corrected write is still undoable", pic.modulate == before, pic.modulate)
	for bad in [["texture", "res://missing.png"], ["texture", "res://hero.gd"], ["modulate", "not a color"], ["position", [1]], ["z_index", "high"], ["visible", "maybe"], ["texture", {"any": 1}]]:
		var previous = pic.get(bad[0])
		var result := await ask("update_property", {"node_path": "Pic", "property": bad[0], "value": bad[1]})
		check("update_property refuses %s = %s" % bad, result.has("__error__") and pic.get(bad[0]) == previous, [result, pic.get(bad[0])])
	await ask("add_node", {"type": "Polygon2D", "name": "Poly"})
	await ask("update_property", {"node_path": "Poly", "property": "polygon", "value": [[0, 0], [10, 0], [10, 10]]})
	check("a point list is converted", node("Poly").polygon == PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)]), node("Poly").polygon)
	await ask("add_node", {"type": "Timer", "name": "Clock"})
	var kept := await ask("update_property", {"node_path": "Clock", "property": "wait_time", "value": 0})
	check("a value the node rejects is not reported as set", kept.get("updated") == false and kept.get("value") == 1.0 and kept.has("warning"), kept)
	await ask("clear_output")
	var legacy := await ask("scene.set_property", {"node_path": "Pic", "property": "modulate", "value": [1, 1, 0, 1]})
	check("scene.set_property converts too", node("Pic").modulate == Color(1, 1, 0, 1), [legacy, node("Pic").modulate])
	var many := await ask("batch_set_property", {"type": "Timer", "property": "wait_time", "value": "soon"})
	check("batch_set_property lists its failures", many.get("count") == 0 and many.get("failed", []).size() == 1, many)
	var batch := await ask("batch_execute", {"commands": [{"command": "add_node", "params": {"type": "Node2D", "name": "Temp"}}, {"command": "update_property", "params": {"node_path": "Temp", "property": "position", "value": "bad"}}]})
	check("a refused write rolls the batch back", batch.get("rolled_back") == true and node("Temp") == null, batch)


func _check_domain_writes() -> void:
	var camera := await ask("setup_camera_3d", {"name": "Eye", "properties": {"fov": 40, "position": [0, 1, 5]}})
	check("setup_camera_3d creates a camera", node("Eye") is Camera3D and is_equal_approx(node("Eye").fov, 40.0) and node("Eye").position == Vector3(0, 1, 5), camera)
	camera = await ask("setup_camera_3d", {"node_path": "Eye", "fov": 55})
	check("setup_camera_3d configures a camera", is_equal_approx(node("Eye").fov, 55.0), camera)
	camera = await ask("setup_camera_3d", {"node_path": "Typo", "properties": {"fov": 40}})
	check("setup_camera_3d refuses an unknown node_path", "Typo" in str(camera.get("__error__", "")) and node("Camera3D") == null, camera)
	camera = await ask("setup_camera_3d", {"name": "Second", "properties": {"fob": 40}})
	check("setup_camera_3d refuses an unknown property", "fob" in str(camera.get("__error__", "")) and node("Second") == null, camera)
	var world := await ask("setup_environment", {"name": "World", "properties": {"glow_enabled": true}})
	check("setup_environment creates an environment", node("World") is WorldEnvironment and node("World").environment.glow_enabled, world)
	world = await ask("setup_navigation_agent", {"name": "Agent", "is_3d": false, "properties": {"radius": 12}})
	check("setup_navigation_agent creates an agent", node("Agent") is NavigationAgent2D and is_equal_approx(node("Agent").radius, 12.0), world)
	await ask("add_node", {"type": "MeshInstance3D", "name": "Mesh"})
	var material := await ask("set_material_3d", {"node_path": "Mesh", "properties": {"albedo_color": [0, 1, 0, 1], "metallic": 0.5}})
	check("set_material_3d converts colors", node("Mesh").material_override.albedo_color == Color(0, 1, 0, 1), material)
	material = await ask("set_material_3d", {"node_path": "Mesh", "properties": {"metallic": 0.9, "shininess": 3}})
	check("a refused property leaves the others untouched", "shininess" in str(material.get("__error__", "")) and is_equal_approx(node("Mesh").material_override.metallic, 0.5), material)
	await ask("add_node", {"type": "GPUParticles2D", "name": "Sparks"})
	for preset in ["fire", "smoke", "sparks"]:
		var applied := await ask("apply_particle_preset", {"node_path": "Sparks", "preset": preset})
		check("particle preset %s applies" % preset, applied.get("applied") == true, applied)
	await ask("create_particles", {"is_3d": true, "name": "Smoke"})
	check("3D particles have a shape to draw", node("Smoke").draw_pass_1 is QuadMesh and node("Smoke").draw_pass_1.material.vertex_color_use_as_albedo, node("Smoke").draw_pass_1)
	await ask("apply_particle_preset", {"node_path": "Smoke", "preset": "fire"})
	var rising: Vector3 = node("Smoke").process_material.direction * node("Smoke").process_material.initial_velocity_max
	check("a 3D fire rises at the speed of a fire", rising.y > 0.5 and rising.y < 5.0, rising)
	await ask("apply_particle_preset", {"node_path": "Sparks", "preset": "fire"})
	rising = node("Sparks").process_material.direction * node("Sparks").process_material.initial_velocity_max
	check("a 2D fire rises on the screen", rising.y < -50 and rising.y > -200, rising)
	var unknown := await ask("apply_particle_preset", {"node_path": "Smoke", "preset": "lava"})
	check("an unknown preset names the others", "confetti" in str(unknown.get("__error__", "")), unknown)
	var ramp := await ask("set_particle_color_gradient", {"node_path": "Sparks", "colors": [[1, 0, 0, 1], "blue"], "offsets": [0, 1]})
	check("a gradient accepts lists and names", node("Sparks").process_material.color_ramp.gradient.colors == PackedColorArray([Color.RED, Color.BLUE]), ramp)
	ramp = await ask("set_particle_color_gradient", {"node_path": "Sparks", "colors": ["red", "nope"], "offsets": [0, 1]})
	check("a gradient refuses an unknown color", ramp.has("__error__"), ramp)
	var blend := AnimationTree.new()
	blend.name = "Blend"
	blend.tree_root = AnimationNodeBlendSpace2D.new()
	EditorInterface.get_edited_scene_root().add_child(blend)
	var mixed := await ask("set_tree_parameter", {"node_path": "Blend", "parameter": "blend_position", "value": [0.5, -0.5]})
	check("set_tree_parameter converts vectors", blend.get("parameters/blend_position") == Vector2(0.5, -0.5), mixed)
	mixed = await ask("set_tree_parameter", {"node_path": "Blend", "parameter": "blend_positon", "value": 1})
	check("set_tree_parameter refuses an unknown parameter", mixed.has("__error__"), mixed)
	await ask("add_node", {"type": "CollisionShape2D", "name": "Shape"})
	var shape := await ask("add_resource", {"node_path": "Shape", "property": "shape", "resource_type": "RectangleShape2D", "properties": {"size": [30, 40]}})
	check("add_resource converts sizes", node("Shape").shape is RectangleShape2D and node("Shape").shape.size == Vector2(30, 40), shape)
	shape = await ask("add_resource", {"node_path": "Shape", "property": "shape", "resource_type": "StandardMaterial3D"})
	check("add_resource refuses the wrong type", shape.has("__error__") and node("Shape").shape is RectangleShape2D, shape)


func _check_cross_scene() -> void:
	var refused := await ask("cross_scene_set_property", {"type": "Timer", "property": "wait_time", "value": "soon"})
	check("cross_scene refuses an impossible value", refused.has("__error__") and "wait_time" not in FileAccess.get_file_as_string("res://base.tscn"), refused)
	var changed := await ask("cross_scene_set_property", {"type": "Timer", "property": "wait_time", "value": 7})
	var base := FileAccess.get_file_as_string("res://base.tscn")
	var inherited := FileAccess.get_file_as_string("res://inherited.tscn")
	var container := FileAccess.get_file_as_string("res://container.tscn")
	check("cross_scene updates the base scene", "wait_time = 7.0" in base, base)
	check("cross_scene keeps scene inheritance", "instance=ExtResource" in inherited and 'type="Node2D"' not in inherited, inherited)
	check("cross_scene updates nodes added by the child scene", "wait_time = 7.0" in inherited, inherited)
	check("cross_scene keeps instances", container.count("instance=ExtResource") == 2 and "[editable path=\"Second\"]" in container, container)
	var root: Node = ResourceLoader.load("res://container.tscn", "", ResourceLoader.CACHE_MODE_IGNORE_DEEP).instantiate()
	check("cross_scene reaches every timer", root.get_node("First/Clock").wait_time == 7.0 and root.get_node("Second/Clock").wait_time == 7.0, changed)
	root.free()
	changed = await ask("cross_scene_set_property", {"type": "Timer", "property": "wait_time", "value": 7})
	check("cross_scene leaves up-to-date scenes alone", changed.get("count") == 0, changed)


# --- Play suite --------------------------------------------------------------

func _start_game() -> bool:
	EditorInterface.play_main_scene()
	return await _connected()


func _connected() -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		var status := await ask("get_runtime_status", {}, 1000)
		if status.get("connected") == true: return true
		await pause(0.1)
	return false


func _run_play() -> void:
	await pause(1.0)
	check("the game connects", await _start_game())
	await ask("execute_game_script", {"node_path": ".", "method": "complain"})
	await pause(0.4)
	var errors := await ask("get_editor_errors", {"source": "game"})
	var item := entry(errors, "soft failure")
	check("a game push_error reaches the editor", item.get("level") == "error" and item.get("source") == "game", errors)
	check("it names the script line", item.get("file") == "res://main.gd" and item.get("line") == 7 and item.get("function") == "complain", item)
	var log := await ask("get_output_log", {"source": "game"})
	check("a game print reaches the output log", not entry(log, "game print").is_empty(), log)

	await ask("execute_game_script", {"node_path": ".", "method": "crash_soon"})
	var started := Time.get_ticks_msec()
	var waited := await ask("wait_for_node", {"node_path": "Never", "timeout_ms": 8000})
	var elapsed := Time.get_ticks_msec() - started
	check("a script error answers the waiting call", "Invalid access" in str(waited.get("__error__", "")) and "main.gd:20" in str(waited.get("__error__", "")) and elapsed < 4000, [waited, elapsed])
	errors = await ask("get_editor_errors", {"source": "game"})
	item = entry(errors, "Invalid access")
	var stack: Array = item.get("stack", []).map(func(frame): return "%s:%s" % [frame.function, frame.line])
	check("the script error has its call stack", item.get("level") == "script_error" and stack == ["read_lives:20", "crash:16"], item)
	started = Time.get_ticks_msec()
	var refused := await ask("simulate_action", {"action": "ui_accept"})
	check("a stopped game refuses input at once", "Invalid access" in str(refused.get("__error__", "")) and Time.get_ticks_msec() - started < 1000, refused)
	var status := await ask("get_runtime_status")
	check("the status says the game is stopped", "Invalid access" in str(status.get("debugger_paused", "")), status)
	var tree := await ask("get_game_scene_tree")
	check("a stopped game can still be read", tree.get("nodes", []).size() == 1, tree)
	await ask("stop_scene")
	await pause(0.8)

	# Asked at once, while the new game is still starting: it used to be lost, and the
	# caller waited for a whole minute.
	EditorInterface.play_main_scene()
	started = Time.get_ticks_msec()
	refused = await ask("get_game_node_properties", {"node_path": "."}, 3000)
	check("a game that starts again answers at once", "still starting" in str(refused.get("__error__", "")) and Time.get_ticks_msec() - started < 1000, refused)
	check("the game starts again", await _connected())
	status = await ask("get_runtime_status")
	check("the stop state is forgotten", not status.has("debugger_paused"), status)
	await _check_stop_in_game()
	var id := post("wait_for_node", {"node_path": "Never", "timeout_ms": 8000})
	await pause(0.3)
	started = Time.get_ticks_msec()
	await ask("stop_scene")
	waited = await reply(id)
	check("closing the game answers the waiting call", waited.has("__error__") and waited.__error__ != "no reply" and Time.get_ticks_msec() - started < 3000, waited)
	await pause(0.3)
	done()


# Stop, pressed while the AI holds a key and waits in the running game.
func _check_stop_in_game() -> void:
	await ask("simulate_key", {"keycode": KEY_SPACE, "pressed": true})
	await pause(0.2)
	var held := await ask("execute_game_script", {"node_path": ".", "method": "space_held"})
	check("the game sees the held key", held.get("result") == true, held)
	var id := post("simulate_sequence", {"events": [{"type": "key", "keycode": KEY_A, "pressed": true}, {"type": "key", "keycode": KEY_A, "pressed": false, "delay_ms": 6000}]})
	await pause(0.3)
	var started := Time.get_ticks_msec()
	_studio.stop()
	var stopped := await reply(id)
	check("Stop answers the running call at once", "stopped the AI" in str(stopped.get("__error__", "")) and Time.get_ticks_msec() - started < 500, stopped)
	await pause(0.3)
	_studio.resume()
	held = await ask("execute_game_script", {"node_path": ".", "method": "space_held"})
	check("Stop releases the keys held by tools", held.get("result") == false, held)
	var again := await ask("simulate_sequence", {"events": [{"type": "key", "keycode": KEY_A, "pressed": true}, {"type": "key", "keycode": KEY_A, "pressed": false}]})
	check("input works again after Resume", again.get("count") == 2, again)


# Stands for an action of the addon with a mistake in it.
class Broken:
	extends RefCounted
	var _real

	func _init(real) -> void: _real = real

	func capabilities(): return _real.capabilities()

	func execute(_method: String, _params: Dictionary) -> Dictionary:
		var nobody = null
		return nobody.missing()
