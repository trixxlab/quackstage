extends Node
# Plays with the bricks inside a real game, without the addon: what they promise
# is measured, and what they change must come back as it was.

var _checks := 0
var _failures := 0


func check(name: String, ok: bool, detail = "") -> void:
	_checks += 1
	if not ok: _failures += 1
	print("CHECK|%s|%s|%s" % ["ok" if ok else "FAIL", name, str(detail).replace("\n", " / ")])


func _ready() -> void:
	# Without a screen, a window is 64 pixels wide.
	get_window().size = Vector2i(1152, 648)
	await ticks(2)
	# Each part stands alone, so that several games can share them.
	var wanted := OS.get_cmdline_user_args()
	for part: Callable in [_movement_2d, _movement_3d, _feel, _party, _chat, _music, _voices, _challenge, _clips]:
		if not wanted.is_empty() and str(part.get_method()).trim_prefix("_") not in wanted: continue
		await part.call()
		for child in get_children(): child.queue_free()
		await ticks(3)
	# The engine complains about sounds that still play when it ends.
	for player in get_tree().root.find_children("*", "AudioStreamPlayer", true, false): player.stop()
	for index in 10:
		await get_tree().process_frame
		OS.delay_msec(20)
	print("GAMEDONE|%d|%d" % [_checks, _failures])
	get_tree().quit()


func ticks(count: int) -> void:
	for index in count: await get_tree().physics_frame


func brick(name: String) -> Node:
	return get_node("/root/" + name)


func press(action: String, down := true) -> void:
	if down: Input.action_press(action)
	else: Input.action_release(action)


func floor_2d(at: Rect2) -> StaticBody2D:
	var body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = at.size
	body.position = at.get_center()
	body.add_child(shape)
	add_child(body)
	return body


func floor_3d(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.position = at
	body.add_child(shape)
	add_child(body)
	return body


# --- Movement -------------------------------------------------------------------

# The highest point of one long jump, and the time to reach it.
func _jump(body: Node, up: float) -> Array:
	var start: float = body.position.y
	var top := 0.0
	var time := 0
	press("jump")
	for index in 90:
		await ticks(1)
		var height: float = (body.position.y - start) * up
		if height > top + 0.0001:
			top = height
			time = index + 1
	press("jump", false)
	await ticks(60)
	return [top, time / 60.0]


func _movement_2d() -> void:
	floor_2d(Rect2(-500, 100, 1000, 50))
	var hero: CharacterBody2D = load("res://bricks/movement/mover_2d.tscn").instantiate()
	hero.position = Vector2(0, 60)
	add_child(hero)
	await ticks(20)
	for preset in ["tight", "floaty", "heavy", "slippery"]:
		hero.preset = preset
		var got := await _jump(hero, -1.0)
		check("a %s 2D jump is as high and as long as asked" % preset, absf(got[0] / hero.jump_height - 1.0) < 0.05 and absf(got[1] - hero.jump_time) < 0.07, [got, hero.jump_height, hero.jump_time])
	hero.preset = "tight"
	press("jump")
	await ticks(3)
	press("jump", false)
	var low := 0.0
	for index in 60:
		await ticks(1)
		low = maxf(low, 64.0 - hero.position.y)
	check("letting go early makes a small jump", low > 20.0 and low < 100.0, low)
	press("move_right")
	await ticks(30)
	check("the speed asked is reached", absf(hero.velocity.x - hero.speed) < 1.0, hero.velocity.x)
	press("move_right", false)
	await ticks(20)
	# Off the edge, then a jump that comes late.
	for late: Array in [[4, true], [14, false]]:
		hero.position = Vector2(470, 64)
		hero.velocity = Vector2.ZERO
		await ticks(5)
		press("move_right")
		while hero.is_on_floor(): await ticks(1)
		await ticks(late[0])
		press("jump")
		await ticks(2)
		check("a jump %d steps after the edge %s" % [late[0], "still counts" if late[1] else "is too late"], (hero.velocity.y < -200.0) == late[1], hero.velocity.y)
		press("jump", false)
		press("move_right", false)
	hero.position = Vector2(0, -60)
	hero.velocity = Vector2.ZERO
	while hero.position.y < 40.0: await ticks(1)
	press("jump")
	await ticks(1)
	press("jump", false)
	var bounced := false
	for index in 12:
		await ticks(1)
		bounced = bounced or hero.velocity.y < -100.0
	check("a jump pressed just before the ground is remembered", bounced)
	await ticks(60)
	hero.jumps = 2
	press("jump")
	await ticks(18)
	press("jump", false)
	await ticks(1)
	press("jump")
	await ticks(2)
	check("a second jump works in the air", hero.velocity.y < -400.0, hero.velocity.y)
	press("jump", false)
	await ticks(1)
	press("jump")
	await ticks(2)
	check("and there is no third", hero.velocity.y > -400.0, hero.velocity.y)
	press("jump", false)
	await ticks(80)
	hero.dash_length = 260.0
	var from: float = hero.position.x
	press("dash")
	await ticks(2)
	press("dash", false)
	while hero._dash_left > 0.0: await ticks(1)
	check("a dash goes as far as asked", absf(absf(hero.position.x - from) - 260.0) < 40.0, hero.position.x - from)
	await ticks(30)
	# A ceiling that the head catches by eight pixels.
	hero.position = Vector2(0, 64)
	hero.velocity = Vector2.ZERO
	floor_2d(Rect2(12, -40, 200, 20))
	await ticks(5)
	var top := (await _jump(hero, -1.0))[0] as float
	check("the head slides around a corner", top > 140.0, top)


func _movement_3d() -> void:
	floor_3d(Vector3(0, -0.5, 0), Vector3(60, 1, 60))
	floor_3d(Vector3(0, 0.15, -6), Vector3(6, 0.3, 4))
	floor_3d(Vector3(10, 0.4, -6), Vector3(6, 0.8, 4))
	var hero: CharacterBody3D = load("res://bricks/movement/mover_3d.tscn").instantiate()
	hero.position = Vector3(0, 0.2, 0)
	add_child(hero)
	await ticks(20)
	for preset in ["tight", "floaty", "heavy"]:
		hero.preset = preset
		var got := await _jump(hero, 1.0)
		check("a %s 3D jump is as high and as long as asked" % preset, absf(got[0] / hero.jump_height - 1.0) < 0.05 and absf(got[1] - hero.jump_time) < 0.07, [got, hero.jump_height])
	hero.preset = "tight"
	press("move_up")
	await ticks(60)
	press("move_up", false)
	check("a low step is climbed without jumping", hero.position.y > 0.25 and hero.position.z < -4.5, hero.position)
	hero.position = Vector3(10, 0.05, 0)
	await ticks(5)
	press("move_up")
	await ticks(60)
	press("move_up", false)
	check("a high one is not", hero.position.y < 0.1 and hero.position.z > -3.7, hero.position)
	hero.position = Vector3(-10, 0.1, 0)
	await ticks(20)
	var moon := Area3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(8, 40, 8)
	moon.add_child(shape)
	moon.position = Vector3(-10, 0, 0)
	moon.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	moon.gravity = 4.9
	add_child(moon)
	await ticks(5)
	var high := (await _jump(hero, 1.0))[0] as float
	check("an area with half the gravity doubles the jump", absf(high / hero.jump_height - 2.0) < 0.2, high)
	await ticks(60)
	check("the camera follows", get_viewport().get_camera_3d().global_position.distance_to(hero.global_position) < 8.0, get_viewport().get_camera_3d().global_position)


# --- Feel -----------------------------------------------------------------------

func _feel() -> void:
	var feel := brick("Feel")
	var hero := CharacterBody2D.new()
	hero.set_meta("no_party", true)
	var picture := Sprite2D.new()
	picture.texture = ImageTexture.create_from_image(Image.create_empty(32, 64, false, Image.FORMAT_RGBA8))
	picture.scale = Vector2(2, 1.5)
	picture.position = Vector2(3, 7)
	picture.modulate = Color(0.9, 0.8, 0.7)
	hero.add_child(picture)
	var camera := Camera2D.new()
	camera.offset = Vector2(10, 20)
	camera.zoom = Vector2(1.5, 1.5)
	add_child(camera)
	add_child(hero)
	await ticks(3)
	var moved := {"camera": 0.0, "scale": 0.0, "slow": 1.0, "feet": 0.0, "flash": false}
	for moment in ["explosion", "death", "hit", "power_up"]:
		feel.play(moment, hero)
		for index in 40:
			await get_tree().process_frame
			moved.camera = maxf(moved.camera, camera.offset.distance_to(Vector2(10, 20)))
			moved.scale = maxf(moved.scale, picture.scale.distance_to(Vector2(2, 1.5)))
			moved.slow = minf(moved.slow, Engine.time_scale)
			moved.feet = maxf(moved.feet, absf(picture.position.y + 32.0 * picture.scale.y - (7.0 + 48.0)))
			moved.flash = moved.flash or picture.modulate.r > 2.0
	check("hits shake, squash, flash and stop the game", moved.camera > 3.0 and moved.scale > 0.1 and moved.slow < 0.05 and moved.flash, moved)
	check("the feet stay on the ground while it squashes", moved.feet < 0.5, moved.feet)
	for index in 200: await get_tree().process_frame
	check("the camera comes back exactly", camera.offset.is_equal_approx(Vector2(10, 20)) and camera.zoom.is_equal_approx(Vector2(1.5, 1.5)), [camera.offset, camera.zoom])
	check("the character comes back exactly", picture.scale.is_equal_approx(Vector2(2, 1.5)) and picture.position.is_equal_approx(Vector2(3, 7)) and picture.modulate.is_equal_approx(Color(0.9, 0.8, 0.7)), [picture.scale, picture.position, picture.modulate])
	check("time comes back", Engine.time_scale == 1.0, Engine.time_scale)
	# The game turns its character round in the middle of a squash.
	feel.squash(hero, Vector2(0.5, -0.4))
	await ticks(3)
	picture.scale.x *= -1.0
	for index in 120: await get_tree().process_frame
	check("a turn made by the game during a squash is kept", picture.scale.is_equal_approx(Vector2(-2, 1.5)), picture.scale)
	Engine.time_scale = 0.5
	feel.freeze(0.05)
	for index in 60: await get_tree().process_frame
	check("the speed chosen by the game is given back", is_equal_approx(Engine.time_scale, 0.5), Engine.time_scale)
	Engine.time_scale = 1.0
	var pitches := []
	for index in 4:
		feel.play("coin", hero)
		await ticks(6)
		pitches.append(snappedf(feel._voices.filter(func(player): return player.stream == feel._stream("coin")).map(func(player): return player.pitch_scale).max(), 0.01))
	check("coins in a row climb a scale", pitches[0] < pitches[1] and pitches[1] < pitches[2] and pitches[2] < pitches[3], pitches)
	var missing: Array = feel.MOMENTS.keys().filter(func(moment): return feel._stream(feel.MOMENTS[moment].sound) == null)
	for look in feel.LOOKS: missing += feel.LOOKS[look].get("sounds", {}).values().filter(func(sound): return feel._stream(sound) == null)
	check("every moment has its sound", missing.is_empty(), missing)
	feel.strength = 0.0
	feel.play("explosion", hero)
	var calm := true
	for index in 20:
		await get_tree().process_frame
		calm = calm and Engine.time_scale == 1.0 and camera.offset.is_equal_approx(Vector2(10, 20)) and not feel._screen.visible
	check("a strength of 0 keeps only the sounds", calm)
	feel.strength = 1.0
	var heard := []
	var listen := func(moment: StringName, _power: float, _target: Node) -> void: heard.append(str(moment))
	feel.played.connect(listen)
	var button := Button.new()
	add_child(button)
	button.pressed.emit()
	check("a button is heard without any code", heard == ["click"], heard)
	heard.clear()
	var ground := floor_2d(Rect2(-300, 200, 600, 40))
	hero.add_child(CollisionShape2D.new())
	hero.get_child(1).shape = CircleShape2D.new()
	hero.position = Vector2(0, 185)
	for index in 80:
		hero.velocity.y += 20.0
		if index == 20: hero.velocity.y = -400.0
		hero.move_and_slide()
		await ticks(1)
	check("a jump and a landing are found by themselves", heard == ["jump", "land"], heard)
	feel.played.disconnect(listen)
	ground.queue_free()
	camera.queue_free()
	await ticks(1)
	# The same in 3D.
	var body := CharacterBody3D.new()
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.position.y = 0.5
	body.add_child(mesh)
	add_child(body)
	var eye := Camera3D.new()
	eye.position.z = 5
	add_child(eye)
	eye.make_current()
	await ticks(3)
	var before := [eye.h_offset, eye.v_offset, eye.rotation, eye.fov, mesh.transform]
	feel.play("hit", body, 1.5)
	# Drawn frames: the game itself is almost stopped.
	for index in 6: await get_tree().process_frame
	var changed: bool = eye.h_offset != before[0] and mesh.transform != before[4]
	for index in 200: await get_tree().process_frame
	check("in 3D too, everything moves and comes back", changed and absf(eye.h_offset) < 0.0001 and eye.rotation.is_equal_approx(before[2]) and absf(eye.fov - before[3]) < 0.001 and mesh.transform.is_equal_approx(before[4]), [changed, eye.h_offset, eye.rotation, eye.fov, mesh.transform])


# --- Party ----------------------------------------------------------------------

func _state(nodes: Array) -> Array:
	var state := []
	for node in nodes: state.append([node.scale, node.position, node.rotation, node.get_child_count(), node.modulate if node is CanvasItem else null])
	state.append([snappedf(Engine.time_scale, 0.0001), AudioServer.get_bus_effect_count(0), PhysicsServer2D.area_get_param(get_viewport().find_world_2d().space, PhysicsServer2D.AREA_PARAM_GRAVITY), PhysicsServer3D.area_get_param(get_viewport().find_world_3d().space, PhysicsServer3D.AREA_PARAM_GRAVITY)])
	return state


func _same(a: Array, b: Array) -> bool:
	for row in a.size():
		for index in a[row].size():
			var x = a[row][index]
			var y = b[row][index]
			if x is Vector2 or x is Vector3 or x is Color:
				if not x.is_equal_approx(y) and x.distance_to(y) > 0.001 if not x is Color else not x.is_equal_approx(y): return false
			elif x is float:
				if absf(x - y) > 0.001: return false
			elif x != y: return false
	return true


func _party() -> void:
	var party := brick("Party")
	var flat := CharacterBody2D.new()
	var picture := Polygon2D.new()
	picture.polygon = PackedVector2Array([Vector2(-20, -70), Vector2(20, -70), Vector2(20, 0), Vector2(-20, 0)])
	flat.add_child(picture)
	flat.position = Vector2(300, 300)
	add_child(flat)
	var deep := CharacterBody3D.new()
	var body := MeshInstance3D.new()
	body.mesh = CapsuleMesh.new()
	body.position.y = 1.0
	var head := MeshInstance3D.new()
	head.name = "Head"
	head.mesh = SphereMesh.new()
	head.position.y = 1.2
	body.add_child(head)
	deep.add_child(body)
	add_child(deep)
	var eye := Camera3D.new()
	eye.position = Vector3(0, 2, 8)
	add_child(eye)
	floor_3d(Vector3(0, -0.5, 0), Vector3(40, 1, 40))
	await ticks(3)
	var nodes := [picture, body, head]
	var quiet := []
	var spoiled := []
	for name in party.EFFECTS:
		var before := _state(nodes)
		party.start(name)
		await ticks(25)
		var seen: bool = not _same(before, _state(nodes)) or not party._screen_values.is_empty() or not get_tree().get_nodes_in_group("party_ducks").is_empty() or party._caption_left > 0.0 or name == "confetti"
		if not seen: quiet.append(name)
		party.stop(name)
		for index in 45: await get_tree().process_frame
		if not _same(before, _state(nodes)): spoiled.append([name, before, _state(nodes)])
	check("each of the %d effects does something" % party.EFFECTS.size(), quiet.is_empty() and party.EFFECTS.size() == 22, quiet)
	check("and leaves the game as it was", spoiled.is_empty(), spoiled)
	party.start("tiny")
	party.start("giant")
	check("rivals replace each other", party.active.keys() == ["giant"], party.active.keys())
	party.stop_all()
	party.start("party_hats")
	var late := CharacterBody2D.new()
	late.add_child(Polygon2D.new())
	add_child(late)
	await ticks(3)
	check("who arrives later is dressed too", late.get_child(0).get_child_count() == 1, late.get_child(0).get_child_count())
	party.stop_all()
	party.surprise(1.0)
	await ticks(75)
	var drawn: Array = party.active.keys()
	await ticks(75)
	check("a surprise starts and ends by itself", drawn.size() == 1 and party.active.is_empty(), [drawn, party.active.keys()])
	var draws := []
	for turn in 2:
		party._random.seed = 5
		party._last_drawn = ""
		draws.append(party._draw(3))
	check("the same seed draws the same surprises", draws[0] == draws[1], draws)
	party.never.assign(party.EFFECTS.keys().filter(func(name): return name not in ["disco", "moon"]))
	check("what must never come is never drawn", party._draw(5).all(func(name): return name in ["disco", "moon"]))
	party.never.clear()
	var won := []
	party.voted.connect(func(effect: StringName, counts: Array) -> void: won.append_array([str(effect), counts]), CONNECT_ONE_SHOT)
	var choices: Array = party.vote(3, 0.5)
	party.count_vote("a", 1)
	party.count_vote("a", 2)
	party.count_vote("b", 2)
	party.count_vote("c", 3)
	party.count_vote("c", 9)
	await ticks(45)
	check("each person has one voice, the last one", won == [choices[1], [0, 2, 1]], [won, choices])
	party.stop_all()
	await ticks(45)


# A chat server of our own, on this computer: nothing goes to the network.
func _chat() -> void:
	var party := brick("Party")
	var server := TCPServer.new()
	var port := 0
	for wanted in range(38471, 38490):
		if server.listen(wanted, "127.0.0.1") == OK:
			port = wanted
			break
	check("the test chat listens", port > 0)
	party._chat_address = "ws://127.0.0.1:%d" % port
	party.twitch_channel = "#MaChaine"
	var peer: WebSocketPeer = null
	var heard := []
	party.vote(3, 60.0)
	var told := false
	for index in 600:
		if server.is_connection_available():
			peer = WebSocketPeer.new()
			peer.accept_stream(server.take_connection())
		if peer != null:
			peer.poll()
			while peer.get_available_packet_count() > 0: heard.append(peer.get_packet().get_string_from_utf8())
			if heard.size() >= 2 and not told:
				told = true
				peer.send_text("PING :tmi.twitch.tv\r\n:lea!lea@lea.tmi.twitch.tv PRIVMSG #machaine :2\r\n:max!max@max.tmi.twitch.tv PRIVMSG #machaine :hello 1 there\r\n:zoe!zoe@zoe.tmi.twitch.tv PRIVMSG #machaine :3\r\n")
			if heard.size() >= 3: break
		await get_tree().process_frame
		OS.delay_msec(2)
	check("the chat is joined without an account", heard.size() >= 2 and heard[0].begins_with("NICK justinfan") and heard[1] == "JOIN #machaine", heard)
	check("viewers vote, sentences do not", not party._vote.is_empty() and party._vote.counts == [0, 1, 1], party._vote.get("counts"))
	check("nothing else is sent than the answer to PING", heard.slice(2).map(func(line): return line.strip_edges()) == ["PONG :tmi.twitch.tv"], heard)
	party.twitch_channel = ""
	party._vote = {}
	party._choices.hide()
	await ticks(2)
	server.stop()


# --- Music ----------------------------------------------------------------------

func _music() -> void:
	var music := brick("Music")
	var path := "res://music/test_theme/test_theme.tres"
	var beats := []
	var bars := []
	var on_beat := func(number: int) -> void: beats.append(number)
	var on_bar := func(number: int) -> void: bars.append(number)
	music.beat.connect(on_beat)
	music.bar.connect(on_bar)
	music.intensity = 0.0
	music.play(path)
	var tempo: float = load(path).get_meta("tempo")
	for index in 240: await get_tree().process_frame
	check("beats come at the tempo of the music", absf(beats.size() - tempo / 60.0 * 4.0) <= 1.5 and beats[0] == 0, [beats.size(), tempo])
	check("a bar has four of them", bars.size() == ceili(beats.size() / 4.0), [bars, beats.size()])
	var stream: AudioStreamSynchronized = music._player.stream
	var levels := func() -> int: return range(stream.stream_count).filter(func(index): return stream.get_sync_stream_volume(index) > -3.0).size()
	var calm: int = levels.call()
	music.intensity = 1.0
	for index in 120: await get_tree().process_frame
	check("danger brings the layers in", calm == 1 and levels.call() == stream.stream_count, [calm, levels.call()])
	check("the file itself is not changed", load(path).get_sync_stream_volume(3) == 0.0)
	var before: int = beats.size()
	var length: int = load(path).get_meta("beats")
	for index in int(60.0 * 60.0 / tempo * length): await get_tree().process_frame
	check("the count goes on when the music starts again", beats[-1] >= length and absi(beats.size() - before - length) <= 1, [beats[-1], beats.size() - before, length])
	music.stinger("win")
	for index in 60: await get_tree().process_frame
	check("a phrase is played over a softer music", music._voice.stream == load("res://music/test_theme/win.res") and music._player.volume_db < music.volume - 5.0, music._player.volume_db)
	for index in 240: await get_tree().process_frame
	check("and the music comes back", absf(music._player.volume_db - music.volume) < 0.5, music._player.volume_db)
	music.danger_group = &"wolves"
	music.danger_count = 2
	for index in 600: await get_tree().process_frame
	var peace: float = music.intensity
	for index in 2:
		var wolf := Node3D.new()
		wolf.add_to_group("wolves")
		add_child(wolf)
	for index in 120: await get_tree().process_frame
	check("enemies make it grow without code", peace < 0.35 and music.intensity > 0.95, [peace, music.intensity])
	music.danger_group = &""
	bars.clear()
	var other: AudioStream = load(path).duplicate()
	while music.beat_phase() > 0.2 or music._last % 4 != 1: await get_tree().process_frame
	music.play(other)
	var waited: bool = not music._player.get_meta("source") == other
	for index in int(60.0 * 60.0 / tempo * 4.0): await get_tree().process_frame
	check("a new music waits for the bar", waited and music._player.get_meta("source") == other)
	music.stop(0.1)
	for index in 20: await get_tree().process_frame
	check("it stops", not music.is_playing() and not music._leaving.playing)
	music.beat.disconnect(on_beat)
	music.bar.disconnect(on_bar)


# --- Voices ---------------------------------------------------------------------

func _voices() -> void:
	var voices := brick("Voices")
	check("the syllables are there", voices._sounds.size() == 15, voices._sounds.size())
	var label := Label.new()
	add_child(label)
	var said := []
	var spoke := func(_who: String, vowel: String) -> void: said.append(vowel)
	voices.syllable.connect(spoke)
	voices.say("Bonjour, petit canard !", "Marcel", label)
	await ticks(10)
	var shown := label.visible_characters
	while voices.is_talking("Marcel"): await get_tree().process_frame
	check("letters come with the voice", shown > 0 and shown < 12 and label.visible_characters == -1, shown)
	check("the voice follows the vowels", said == ["o", "o", "e", "i", "a", "a"], said)
	voices.syllable.disconnect(spoke)
	check("a name keeps its voice", voices._voice("Marcel") == voices._voice("Marcel") and voices._voice("Marcel").pitch != voices._voice("Zoé").pitch)
	var question: String = "Tu viens avec nous ce soir ?"
	var told: String = "Tu viens avec nous ce soir ."
	var end := question.length() - 4
	check("a question goes up", voices._melody(question, end, false) > voices._melody(told, end, false) + 2.0)
	var hero := Node2D.new()
	hero.position = Vector2(400, 300)
	add_child(hero)
	voices.bubble(hero, "Coin !", "", 0.2)
	await ticks(3)
	var bubble: Control = voices._talks[str(hero.name)].panel
	check("a bubble stands above who speaks", bubble.position.y + bubble.size.y < 300.0 and absf(bubble.position.x + bubble.size.x / 2.0 - 400.0) < 2.0, [bubble.position, bubble.size])
	voices.bubble(hero, "Au revoir.", "", 0.2)
	hero.queue_free()
	await ticks(5)
	check("it goes away with them", voices._talks.is_empty(), voices._talks.keys())


# --- Challenge ------------------------------------------------------------------

func _challenge() -> void:
	var challenge := brick("Challenge")
	challenge.reset()
	challenge.first_day = "2026-01-01"
	challenge.game_name = "Canard"
	challenge._today = "2026-02-11"
	check("days are counted", challenge.number() == 42, challenge.number())
	var draw := func(what: String) -> Array: return range(4).map(func(_index): return 0) if what.is_empty() else [challenge.random(what).randi(), challenge.random(what).randi()]
	var today: Array = draw.call("level")
	check("the draw is the same for everybody, and differs by use", today[0] == today[1] and today != draw.call("color"), today)
	challenge.finish(1250, [2, 2, 1, 0, 3, 2])
	challenge.finish(9999, [])
	check("the first result counts", challenge.result().score == 1250 and challenge.is_done(), challenge.result())
	check("the text is ready to paste", "42\n🟩🟩🟨⬛🟪\n🟩\n1250" in challenge.share_text() and challenge.share_text().begins_with("Canard"), challenge.share_text())
	challenge._today = "2026-02-12"
	check("tomorrow is another draw", not challenge.is_done() and draw.call("level")[0] != today[0])
	challenge.finish(10, [])
	check("two days make a series", challenge.streak() == 2 and "🔥2" in challenge.share_text(), challenge.streak())
	challenge._today = "2026-02-20"
	check("a missed day ends it", challenge.streak() == 0, challenge.streak())
	var earned := []
	var win := func(trophy: StringName) -> void: earned.append(str(trophy))
	challenge.earned.connect(win)
	for index in 101: brick("Feel").play("jump")
	for key in challenge.SECRET:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = true
		Input.parse_input_event(event)
	await ticks(3)
	check("silly things earn trophies, once", earned == ["kangaroo", "old_school"], earned)
	challenge.earned.disconnect(win)
	challenge._data = ConfigFile.new()
	challenge._data.load(challenge.file)
	check("they are kept", challenge.has_trophy("kangaroo") and not challenge.has_trophy("moon"))
	challenge._today = ""


# --- Clips ----------------------------------------------------------------------

func _clips() -> void:
	var clips := brick("Clips")
	var reasons := []
	clips.failed.connect(func(reason: String) -> void: reasons.append(reason), CONNECT_ONE_SHOT)
	clips.save()
	check("a game that draws nothing says so", reasons.size() == 1 and "draws nothing" in reasons[0], reasons)
	# Pictures made here take the way of those of a real game.
	var start := Time.get_ticks_msec() - 5000
	for index in 60:
		var image := Image.create_empty(320, 180, false, Image.FORMAT_RGBA8)
		image.fill(Color.from_hsv(index / 60.0, 0.8, 0.9))
		image.fill_rect(Rect2i(index * 4, 60, 40, 40), Color.WHITE)
		clips._pack(image.get_data(), start + index * 66, Vector2i(320, 180), Image.FORMAT_RGBA8)
	var tone := PackedVector2Array()
	for index in int(AudioServer.get_mix_rate() * 4.2): tone.append(Vector2.ONE * 0.3 * sin(index * 0.06))
	clips._sound = [{"at": start + 4000, "samples": tone}] as Array[Dictionary]
	clips.recording = false
	clips.height = 180
	clips.format = "webp"
	clips.shape = "tall"
	clips._marked = start + 2500
	var files := []
	clips.saved.connect(func(list: PackedStringArray) -> void: files.append_array(list))
	clips.save("Test")
	for index in 2000:
		if not files.is_empty(): break
		await get_tree().process_frame
		OS.delay_msec(2)
	check("an animated picture is written", files.size() == 1 and files[0].ends_with(".webp"), files)
	if files.is_empty(): return
	var data := FileAccess.get_file_as_bytes(files[0])
	var shots := 0
	var lasts := 0
	var at := 12
	while at + 8 <= data.size():
		if data.slice(at, at + 4).get_string_from_ascii() == "ANMF":
			shots += 1
			lasts += data[at + 20] | data[at + 21] << 8 | data[at + 22] << 16
		at += 8 + data.decode_u32(at + 4) + (data.decode_u32(at + 4) & 1)
	# 3.9 seconds, then 1.5 seconds at four tenths of the speed.
	check("it lasts the moment and its slow replay", at == data.size() and absi(lasts - 7644) < 150 and shots > 100, [at, data.size(), shots, lasts])
	check("it is as tall as a phone", data.decode_u16(24) + 1 == 180 and data.decode_u16(27) + 1 == 320, [data.decode_u16(24), data.decode_u16(27)])
	files.clear()
	clips.format = "avi"
	await ticks(70)
	clips.save("Test")
	for index in 2000:
		if not files.is_empty(): break
		await get_tree().process_frame
		OS.delay_msec(2)
	check("a film with sound is written", files.size() == 1 and files[0].ends_with(".avi") and FileAccess.get_file_as_bytes(files[0]).slice(8, 12).get_string_from_ascii() == "AVI ", files)
	for name in files: print("CLIP|", ProjectSettings.globalize_path(name))
