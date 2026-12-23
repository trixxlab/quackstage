extends SceneTree
# Drives the in-game peer the way the debugger does and checks what the game
# really received. Run through tests/test_reliability_live.py.

class Peer extends "res://addons/dcc_mcp_godot/runtime_peer.gd":
	var replies := {}

	func _send_debugger_response(request_id, result: Dictionary) -> void:
		replies[request_id] = result


class Listener extends Node:
	var held_physics := 0
	var held_process := 0
	var just := 0
	var actions: Array[bool] = []
	var keys: Array[bool] = []
	var relatives: Array[Vector2] = []

	func _input(event: InputEvent) -> void:
		if event is InputEventAction and event.is_action("jump"): actions.append(event.pressed)
		if event is InputEventKey: keys.append(event.pressed)
		if event is InputEventMouseMotion: relatives.append(event.relative)

	func _physics_process(_delta: float) -> void:
		if Input.is_action_pressed("jump"): held_physics += 1

	func _process(_delta: float) -> void:
		if Input.is_action_pressed("jump"): held_process += 1
		if Input.is_action_just_pressed("jump"): just += 1

	func reset() -> void:
		held_physics = 0; held_process = 0; just = 0
		actions.clear(); keys.clear(); relatives.clear()


var peer: Peer
var scene: Node2D
var listener: Listener
var checks := 0
var failures := 0
var _request := 0


func check(name: String, ok: bool, detail = "") -> void:
	checks += 1
	if not ok: failures += 1
	print("CHECK|%s|%s|%s" % ["ok" if ok else "FAIL", name, detail])


func frames(count: int) -> void:
	for index in count: await process_frame


func ask(action: String, params := {}, limit := 1500) -> Dictionary:
	_request += 1
	var id := _request
	peer._capture("request", [{"id": id, "action": action, "params": params}])
	var waited := 0
	while not peer.replies.has(id) and waited < limit:
		await process_frame
		waited += 1
	return peer.replies.get(id, {"__error__": "no reply"})


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	Engine.max_fps = 120
	root.size = Vector2i(640, 360)
	InputMap.add_action("jump")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	InputMap.action_add_event("jump", space)
	scene = Node2D.new()
	scene.name = "Main"
	root.add_child(scene)
	current_scene = scene
	listener = Listener.new()
	scene.add_child(listener)
	peer = Peer.new()
	root.add_child(peer)
	await frames(3)
	await _check_input()
	await _check_waiting()
	await _check_properties()
	await _check_buttons()
	await _check_recording()
	await _check_director_replay()
	await _check_paused_game()
	print("DONE|%d|%d" % [checks, failures])
	quit(int(failures > 0))


func _check_input() -> void:
	listener.reset()
	await ask("simulate_action", {"action": "jump", "pressed": true})
	await frames(4)
	check("simulate_action reaches _input", listener.actions == [true], listener.actions)
	check("simulate_action holds the action", Input.is_action_pressed("jump"))
	await ask("simulate_action", {"action": "jump", "pressed": false})
	await frames(4)
	check("simulate_action releases the action", not Input.is_action_pressed("jump") and listener.actions == [true, false], listener.actions)

	listener.reset()
	var tap := [{"type": "action", "action": "jump", "pressed": true}, {"type": "action", "action": "jump", "pressed": false}]
	var played := await ask("simulate_sequence", {"events": tap})
	check("a tap is seen by _physics_process", listener.held_physics >= 1, listener.held_physics)
	check("a tap is seen by _process", listener.held_process >= 1 and listener.just == 1, [listener.held_process, listener.just])
	check("sequence reports every event", played.get("count") == 2, played)
	check("sequence ends released", not Input.is_action_pressed("jump"))

	listener.reset()
	tap[1]["delay_ms"] = 300
	var started := Time.get_ticks_msec()
	await ask("simulate_sequence", {"events": tap})
	var elapsed := Time.get_ticks_msec() - started
	check("delay_ms holds the input", elapsed >= 300 and listener.held_physics >= 10, [elapsed, listener.held_physics])
	tap[1].erase("delay_ms")
	tap[1]["delay_frames"] = 20
	listener.reset()
	await ask("simulate_sequence", {"events": tap})
	check("delay_frames holds the input", listener.held_process >= 19 and listener.held_process <= 23, listener.held_process)

	listener.reset()
	var refused := await ask("simulate_sequence", {"events": [tap[0], {"type": "action", "action": "missing"}]})
	await frames(3)
	check("an invalid sequence sends nothing", refused.has("__error__") and listener.actions.is_empty(), refused)
	refused = await ask("simulate_sequence", {"events": [{"type": "teleport"}]})
	check("an unknown event type is refused by name", "teleport" in str(refused.get("__error__", "")), refused)


func _check_waiting() -> void:
	var add_later := func() -> void:
		await create_timer(0.25).timeout
		var late := Node.new()
		late.name = "Late"
		scene.add_child(late)
	add_later.call()
	var started := Time.get_ticks_msec()
	var waited := await ask("wait_for_node", {"node_path": "Late", "timeout_ms": 3000})
	var elapsed := Time.get_ticks_msec() - started
	check("wait_for_node waits for the node", waited.get("found") == true and elapsed >= 200 and elapsed < 2000, [waited, elapsed])
	started = Time.get_ticks_msec()
	waited = await ask("wait_for_node", {"node_path": "Never", "timeout_ms": 200})
	elapsed = Time.get_ticks_msec() - started
	check("wait_for_node reports a timeout", waited.get("found") == false and waited.get("timed_out") == true and elapsed >= 200, [waited, elapsed])
	waited = await ask("wait_for_node", {"node_path": "Never", "timeout_ms": 0})
	check("timeout_ms 0 checks the current frame", waited.get("found") == false, waited)
	var steps := [{"action": "wait_for_node", "params": {"node_path": ".", "timeout_ms": 100}}, {"action": "simulate_sequence", "params": {"events": [{"type": "action", "action": "jump"}, {"type": "action", "action": "jump", "pressed": false}]}}, {"action": "assert_node_state", "params": {"node_path": "Late", "equals": {"name": "Late"}}}]
	listener.reset()
	var scenario := await ask("run_test_scenario", {"steps": steps})
	check("a scenario runs its steps one after the other", scenario.get("status") == "passed" and listener.held_physics >= 1, scenario)
	steps[2].params.equals.name = "Early"
	scenario = await ask("run_test_scenario", {"steps": steps})
	check("a scenario fails on a wrong state", scenario.get("status") == "failed", scenario)


func _check_properties() -> void:
	var actor := Sprite2D.new()
	actor.name = "Actor"
	actor.position = Vector2(10, 20)
	scene.add_child(actor)
	check("scene-relative paths resolve", (await ask("get_game_node_properties", {"node_path": "Actor"})).get("type") == "Sprite2D")
	check("scene name prefix resolves", (await ask("get_game_node_properties", {"node_path": "Main/Actor"})).get("type") == "Sprite2D")
	check("absolute paths still resolve", (await ask("get_game_node_properties", {"node_path": "/root/Main/Actor"})).get("type") == "Sprite2D")
	var state := await ask("assert_node_state", {"node_path": "Actor", "equals": {"position": [10, 20], "visible": true, "modulate": "#ffffff"}})
	check("assert compares vectors and colors", state.get("passed") == true, state)
	state = await ask("assert_node_state", {"node_path": "Actor", "equals": {"position": [10, 21]}})
	check("assert explains a mismatch", state.get("passed") == false and "20" in str(state.get("failures")), state)
	var written := await ask("set_game_node_property", {"node_path": "Actor", "property": "modulate", "value": [1, 0, 0, 1]})
	check("runtime color from array", actor.modulate == Color(1, 0, 0, 1) and written.get("updated") == true, [written, actor.modulate])
	written = await ask("set_game_node_property", {"node_path": "Actor", "property": "region_rect", "value": [1, 2, 3, 4]})
	check("runtime rect from array", actor.region_rect == Rect2(1, 2, 3, 4), [written, actor.region_rect])
	written = await ask("set_game_node_property", {"node_path": "Actor", "property": "position", "value": "far away"})
	check("runtime refuses an impossible value", written.has("__error__") and actor.position == Vector2(10, 20), written)
	var watched := await ask("monitor_properties", {"targets": [{"node_path": "Actor", "property": "position"}], "frames": 10})
	var seen := {}
	for sample in watched.get("samples", []): seen[sample.get("frame")] = true
	check("monitor samples distinct frames", watched.get("samples", []).size() == 10 and seen.size() == 10, watched.get("samples", []).size())
	watched = await ask("monitor_properties", {"targets": [{"node_path": "Actor", "property": "position"}]})
	check("monitor keeps one sample by default", watched.get("samples", []).size() == 1, watched)


func _tap(point: Array) -> void:
	await ask("simulate_mouse_move", {"position": point})
	await frames(2)
	await ask("simulate_mouse_click", {"position": point, "pressed": true})
	await frames(2)
	await ask("simulate_mouse_click", {"position": point, "pressed": false})
	await frames(2)


func _check_buttons() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UI"
	scene.add_child(layer)
	var button := Button.new()
	button.name = "Buy"
	button.text = "Buy"
	button.position = Vector2(300, 200)
	button.size = Vector2(80, 40)
	layer.add_child(button)
	var hits := [0]
	button.pressed.connect(func() -> void: hits[0] += 1)
	await frames(2)
	var clicked := await ask("click_button_by_text", {"text": "Buy"})
	check("a reachable button is clicked once", clicked.get("clicked") == true and hits[0] == 1, [clicked, hits])
	var modal := ColorRect.new()
	modal.name = "Modal"
	modal.size = Vector2(640, 360)
	layer.add_child(modal)
	await frames(2)
	hits[0] = 0
	clicked = await ask("click_button_by_text", {"text": "Buy"})
	check("a covered button is not clicked", clicked.has("__error__") and hits[0] == 0, [clicked, hits])
	check("the covering control is named", "Modal" in str(clicked.get("__error__", "")), clicked)
	modal.free()
	button.disabled = true
	clicked = await ask("click_button_by_text", {"text": "Buy"})
	check("a disabled button is refused", clicked.has("__error__") and hits[0] == 0, clicked)
	button.disabled = false

	await _check_button_captions(layer, button)

	root.content_scale_size = Vector2i(640, 360)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.size = Vector2i(1280, 720)
	await frames(4)
	var found := await ask("find_ui_elements", {"text": "Buy"})
	var element: Dictionary = found.elements[0]
	check("find_ui_elements gives window coordinates", element.get("click_position") == [680.0, 440.0], element)
	hits[0] = 0
	if element.has("click_position"): await _tap(element.click_position)
	check("click_position is clickable on a stretched window", hits[0] == 1, hits)
	hits[0] = 0
	clicked = await ask("click_button_by_text", {"text": "Buy"})
	check("click_button_by_text works on a stretched window", hits[0] == 1, clicked)

	var dialog := AcceptDialog.new()
	dialog.name = "Dialog"
	dialog.dialog_text = "Sure?"
	dialog.ok_button_text = "Confirm"
	scene.add_child(dialog)
	dialog.popup_centered(Vector2i(200, 100))
	await frames(4)
	hits[0] = 0
	dialog.confirmed.connect(func() -> void: hits[0] += 1)
	var internal := dialog.get_ok_button()
	internal.reparent(dialog)
	await frames(2)
	clicked = await ask("click_button_by_text", {"text": "Confirm"})
	check("a button inside a dialog is reachable", hits[0] == 1, [clicked, hits])
	dialog.free()

	var holder := SubViewportContainer.new()
	holder.position = Vector2(20, 30)
	holder.size = Vector2(200, 100)
	holder.stretch = true
	var viewport := SubViewport.new()
	holder.add_child(viewport)
	var nested := Button.new()
	nested.text = "Nested"
	nested.position = Vector2(40, 20)
	nested.size = Vector2(80, 30)
	viewport.add_child(nested)
	layer.add_child(holder)
	await frames(4)
	hits[0] = 0
	nested.pressed.connect(func() -> void: hits[0] += 1)
	clicked = await ask("click_button_by_text", {"text": "Nested"})
	check("a button inside a SubViewport is reachable", hits[0] == 1, [clicked, hits])
	holder.free()
	layer.free()
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(640, 360)
	await frames(3)


# Games often leave Button.text empty and draw the caption with Labels.
func _check_button_captions(layer: CanvasLayer, button: Button) -> void:
	var filler := Node.new()
	layer.add_child(filler)
	for index in 200: filler.add_child(Node.new())
	var custom := Button.new()
	custom.name = "Custom"
	custom.position = Vector2(100, 200)
	custom.size = Vector2(80, 40)
	layer.add_child(custom)
	for caption in ["Build", "12 cr"]:
		var label := Label.new()
		label.text = caption
		custom.add_child(label)
	var hidden := Label.new()
	hidden.text = "Secret"
	hidden.hide()
	custom.add_child(hidden)
	var inner := Button.new()
	inner.text = "Inner"
	inner.position = Vector2(60, 0)
	inner.size = Vector2(20, 20)
	custom.add_child(inner)
	var hits := [0, 0]
	custom.pressed.connect(func() -> void: hits[0] += 1)
	inner.pressed.connect(func() -> void: hits[1] += 1)
	await frames(2)
	var clicked := await ask("click_button_by_text", {"text": "Build"})
	check("a button is found by its Label child, past the first page", clicked.get("clicked") == true and hits == [1, 0], [clicked, hits])
	clicked = await ask("click_button_by_text", {"text": "Build 12 cr"})
	check("the captions of a button can be given together", hits == [2, 0], [clicked, hits])
	clicked = await ask("click_button_by_text", {"text": "Inner"})
	check("a nested button keeps its own caption", hits == [2, 1], [clicked, hits])
	clicked = await ask("click_button_by_text", {"text": "Secret"})
	check("a hidden caption is not clickable", clicked.has("__error__") and hits == [2, 1], [clicked, hits])
	clicked = await ask("click_button_by_text", {"text": ""})
	check("an empty caption is refused", clicked.has("__error__") and hits == [2, 1], [clicked, hits])
	var found := await ask("find_ui_elements", {"text": "build", "max_nodes": 128})
	while found.elements.is_empty() and found.next_cursor != null:
		found = await ask("find_ui_elements", {"text": "build", "max_nodes": 128, "cursor": found.next_cursor})
	var labels: Array = [] if found.elements.is_empty() else found.elements[0].get("labels", [])
	check("find_ui_elements lists the captions of a button", labels == ["Build", "12 cr"], found)
	var translation := Translation.new()
	translation.locale = "fr"
	translation.add_message("Build", "Construire")
	TranslationServer.add_translation(translation)
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("fr")
	await frames(2)
	clicked = await ask("click_button_by_text", {"text": "Construire"})
	check("the text shown on screen matches after translation", hits[0] == 3, [clicked, hits])
	TranslationServer.set_locale(locale)
	TranslationServer.remove_translation(translation)
	custom.free()
	filler.free()
	check("the first button is untouched", is_instance_valid(button) and button.is_visible_in_tree(), button)


func _player_event(event: InputEvent) -> void:
	Input.parse_input_event(event)
	await frames(2)


func _check_recording() -> void:
	await ask("start_recording")
	await frames(2)
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	await _player_event(key)
	key = key.duplicate()
	key.pressed = false
	await _player_event(key)
	var look := InputEventMouseMotion.new()
	look.position = Vector2(100, 100)
	look.relative = Vector2(25, -5)
	await _player_event(look)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(100, 100)
	click.pressed = true
	await _player_event(click)
	click = click.duplicate()
	click.pressed = false
	await _player_event(click)
	var recorded := await ask("stop_recording")
	var kinds: Array = recorded.get("events", []).map(func(item): return item.type)
	check("the player's own input is recorded", kinds == ["key", "key", "mouse_move", "mouse_click", "mouse_click"], kinds)

	await ask("start_recording")
	await ask("simulate_key", {"keycode": KEY_SPACE, "pressed": true})
	await ask("simulate_key", {"keycode": KEY_SPACE, "pressed": false})
	recorded = await ask("stop_recording")
	check("simulated input is recorded once", recorded.get("count") == 2, recorded)

	await ask("start_recording", {"source": "tools"})
	await _player_event(look.duplicate())
	await ask("simulate_key", {"keycode": KEY_SPACE, "pressed": true})
	await _player_event(look.duplicate())
	await ask("simulate_key", {"keycode": KEY_SPACE, "pressed": false})
	var own := await ask("stop_recording")
	kinds = own.get("events", []).map(func(item): return item.type)
	check("a recording can leave the player's input out", kinds == ["key", "key"], kinds)

	listener.reset()
	var replayed := await ask("replay_recording", {"events": recorded.get("events", [])})
	check("keys replay without Director", listener.keys == [true, false], [replayed, listener.keys])
	check("replay lists event types", replayed.get("results", []).map(func(item): return item.get("type")) == ["key", "key"], replayed)

	await ask("start_recording")
	key = key.duplicate()
	key.pressed = true
	await _player_event(key)
	recorded = await ask("stop_recording")
	check("a held key is closed at the end of the recording", recorded.get("count") == 2 and recorded.events[1].params.pressed == false, recorded)
	key = key.duplicate()
	key.pressed = false
	await _player_event(key)


func _check_director_replay() -> void:
	ProjectSettings.set_setting("dcc_mcp/director/enabled", true)
	peer.queue_free()
	await frames(2)
	peer = Peer.new()
	root.add_child(peer)
	await frames(3)
	check("Director is on", peer._director != null)
	var events := [
		{"type": "key", "frame": 100, "params": {"keycode": KEY_SPACE, "pressed": true}},
		{"type": "mouse_move", "frame": 103, "params": {"position": [50, 60], "relative": [25, -5]}},
		{"type": "key", "frame": 110, "params": {"keycode": KEY_SPACE, "pressed": false}},
	]
	listener.reset()
	var scheduled := await ask("replay_recording", {"events": events})
	await frames(20)
	check("Director replays keys", listener.keys == [true, false], [scheduled, listener.keys])
	check("Director holds a key for the recorded time", listener.held_process >= 9 and listener.held_process <= 11, listener.held_process)
	check("Director keeps mouse-look motion", listener.relatives == [Vector2(25, -5)], listener.relatives)
	events.pop_back()
	listener.reset()
	await ask("replay_recording", {"events": events})
	await frames(12)
	check("Director never leaves a key held", not Input.is_action_pressed("jump") and listener.keys == [true, false], listener.keys)
	events = [
		{"type": "mouse_click", "frame": 0, "params": {"position": [5, 5], "button": 2, "pressed": true}},
		{"type": "mouse_click", "frame": 2, "params": {"position": [5, 5], "button": 1, "pressed": true}},
		{"type": "mouse_click", "frame": 4, "params": {"position": [5, 5], "button": 1, "pressed": false}},
		{"type": "mouse_click", "frame": 6, "params": {"position": [5, 5], "button": 2, "pressed": false}},
	]
	scheduled = await ask("replay_recording", {"events": events})
	check("Director accepts two buttons at once", scheduled.get("state") == "scheduled", scheduled)
	await frames(12)


func _check_paused_game() -> void:
	paused = true
	listener.reset()
	var events := [
		{"type": "key", "frame": 0, "params": {"keycode": KEY_SPACE, "pressed": true}},
		{"type": "key", "frame": 3, "params": {"keycode": KEY_SPACE, "pressed": false}},
	]
	await ask("replay_recording", {"events": events})
	await frames(12)
	check("Director keeps playing while the game is paused", peer._director.status().state == "completed", peer._director.status())
	paused = false
