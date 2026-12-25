@tool
extends RefCounted
# Bricks, music and sounds added to a real project, played there, then removed.

const GAME := """[gd_scene load_steps=2 format=3]

[ext_resource type=\"Script\" path=\"res://addons/reliability/brick_games_checks.gd\" id=\"1\"]

[node name=\"Checks\" type=\"Node\"]
script = ExtResource(\"1\")
"""
const ALL := ["music", "feel", "movement", "party", "clips", "challenge", "voices", "playground"]

# Played at the same time, in games of their own.
const SHARES := [["movement_2d", "movement_3d"], ["feel", "party", "chat"], ["music", "voices", "challenge", "clips"]]

var t


func run(test) -> void:
	t = test
	await t.files_ready()
	await _check_adding()
	await _check_music()
	await _check_sounds()
	await _check_playing()
	await _check_project()
	await _check_removing()
	t.done()


func _ask(name: String, params := {}) -> Dictionary:
	return await t.ask(name, params, 60000)


func _check_adding() -> void:
	var project := FileAccess.get_file_as_string("res://project.godot")
	var listed := await _ask("list_bricks")
	t.check("every brick is listed with what to write", listed.get("bricks", []).map(func(brick): return brick.brick) == ALL and listed.bricks.all(func(brick): return not brick.how.is_empty() and not brick.added), listed)
	t.check("settings tell their values", "cartoon" in str(listed.bricks[1].settings.get("look")) and listed.bricks[1].settings.has("strength"), listed.bricks[1].settings)
	var refused := await _ask("add_brick", {"brick": "feel", "settings": {"colour": 3}})
	t.check("an unknown setting is refused before anything is written", "no setting named colour" in str(refused.get("__error__")) and not DirAccess.dir_exists_absolute("res://bricks") and FileAccess.get_file_as_string("res://project.godot") == project, refused)
	ProjectSettings.set_setting("autoload/Party", "*res://hero.gd")
	refused = await _ask("add_brick", {"brick": "party"})
	t.check("an autoload of the same name is not replaced", "already has an autoload named Party" in str(refused.get("__error__")) and ProjectSettings.get_setting("autoload/Party") == "*res://hero.gd", refused)
	ProjectSettings.set_setting("autoload/Party", null)
	var started := Time.get_ticks_msec()
	var added := await _ask("add_brick", {"brick": "feel", "settings": {"look": "cartoon", "volume": -12}})
	t.check("a brick is added with its sounds", added.get("added") == ["feel"] and FileAccess.file_exists("res://bricks/feel/sounds/boing.res") and Time.get_ticks_msec() - started < 30000, [added, Time.get_ticks_msec() - started])
	await t.files_ready()
	t.check("its settings can be read in its scene", "look = \"cartoon\"" in FileAccess.get_file_as_string("res://bricks/feel/feel.tscn") and "volume = -12.0" in FileAccess.get_file_as_string("res://bricks/feel/feel.tscn"), FileAccess.get_file_as_string("res://bricks/feel/feel.tscn"))
	t.check("the project starts it", "feel.tscn" in str(ProjectSettings.get_setting("autoload/Feel", "")) and "Feel=" in FileAccess.get_file_as_string("res://project.godot"), ProjectSettings.get_setting("autoload/Feel", ""))
	var before := FileAccess.get_sha256("res://bricks/feel/sounds/hit.res")
	FileAccess.open("res://bricks/feel/feel.gd", FileAccess.READ_WRITE).store_string("# mine   ")
	added = await _ask("add_brick", {"brick": "feel", "settings": {"strength": 0.5}})
	t.check("adding it again keeps what a person changed", added.get("kept_as_you_changed_them") == ["res://bricks/feel/feel.gd"] and FileAccess.get_sha256("res://bricks/feel/sounds/hit.res") == before, added)
	var scene := FileAccess.get_file_as_string("res://bricks/feel/feel.tscn")
	t.check("and the settings chosen before", "look = \"cartoon\"" in scene and "strength = 0.5" in scene, scene)
	added = await _ask("add_brick", {"brick": "feel", "overwrite": true, "settings": {"look": "punchy", "strength": 1, "volume": -6}})
	t.check("unless they ask for the original", FileAccess.get_file_as_string("res://bricks/feel/feel.gd").begins_with("extends Node") and not added.has("kept_as_you_changed_them"), added)
	added = await _ask("add_brick", {"brick": "playground"})
	t.check("a brick comes with those it needs", added.get("added") == ["movement", "playground"], added)
	t.check("the actions are added with keys and a gamepad", ProjectSettings.get_setting("input/move_left", {}).get("events", []).size() == 4 and "move_left=" in FileAccess.get_file_as_string("res://project.godot"), ProjectSettings.get_setting("input/move_left", {}))
	for name in ["music", "party", "clips", "challenge", "voices"]:
		added = await _ask("add_brick", {"brick": name})
		t.check("%s is added" % name, added.get("added") == [name], added)
	await t.files_ready()


func _check_music() -> void:
	var made := await _ask("compose_music", {"name": "test_theme", "style": "party", "seed": 7, "bars": 4})
	var stream: AudioStreamSynchronized = load("res://music/test_theme/test_theme.tres") if FileAccess.file_exists("res://music/test_theme/test_theme.tres") else null
	t.check("a music is composed in layers", stream != null and stream.stream_count == 5 and made.measures.problems.is_empty(), made)
	if stream == null: return
	var beats: int = stream.get_meta("beats")
	var layers := range(5).map(func(index): return stream.get_sync_stream(index))
	t.check("every layer loops at the same point", layers.all(func(layer): return layer.loop_mode == AudioStreamWAV.LOOP_FORWARD and layer.loop_end == layers[0].loop_end and absf(layer.loop_end / float(layer.mix_rate) - beats * 60.0 / stream.get_meta("tempo")) < 0.01), layers.map(func(layer): return [layer.loop_mode, layer.loop_end]))
	t.check("it lives in files of its own", layers.all(func(layer): return layer.resource_path.begins_with("res://music/test_theme/")) and FileAccess.get_file_as_string("res://music/test_theme/test_theme.tres").length() < 3000, layers.map(func(layer): return layer.resource_path))
	t.check("the phrases do not loop", ["win", "lose", "surprise"].all(func(name): return load("res://music/test_theme/%s.res" % name).loop_mode == AudioStreamWAV.LOOP_DISABLED))
	t.check("the notes can be opened elsewhere", FileAccess.get_file_as_bytes("res://music/test_theme/test_theme.mid").slice(0, 4).get_string_from_ascii() == "MThd")
	# Heard by the engine itself, not only by our own mixing.
	var playback := stream.instantiate_playback()
	playback.start()
	var heard := playback.mix_audio(1.0, 44100 * 2)
	var loudest := 0.0
	for frame in heard: loudest = maxf(loudest, maxf(absf(frame.x), absf(frame.y)))
	t.check("the engine plays it, loud enough and without clipping", loudest > 0.2 and loudest <= 1.0, loudest)
	var again := await _ask("compose_music", {"name": "twin", "style": "party", "seed": 7, "bars": 4})
	t.check("the same seed gives the same music", load("res://music/twin/melody.res").data == load("res://music/test_theme/melody.res").data, again)
	var refused := await _ask("compose_music", {"name": "test_theme", "style": "horror"})
	t.check("a music is not replaced by surprise", "already exists" in str(refused.get("__error__")), refused)
	for bad in [{"style": "polka"}, {"bars": 5}, {"tempo": 900}, {"key": "H"}, {"name": "../x"}]:
		refused = await _ask("compose_music", {"name": "bad"}.merged(bad, true))
		t.check("%s is refused" % str(bad), refused.has("__error__") and not DirAccess.dir_exists_absolute("res://music/bad"), refused)


func _check_sounds() -> void:
	var made := await _ask("make_sounds", {"sounds": ["interface", "quack"], "variations": 2})
	t.check("sounds are made by family and by name", made.get("files", []).size() == 9 and load("res://sounds/quack.res") is AudioStreamRandomizer, made)
	var refused := await _ask("make_sounds", {"sounds": ["click"]})
	t.check("existing sounds are not replaced", "already exist" in str(refused.get("__error__")), refused)
	refused = await _ask("make_sounds", {"sounds": ["moo"]})
	t.check("an unknown sound tells which exist", "quack" in str(refused.get("__error__")), refused)


# A game of its own, with the files that were just written and nothing else.
func _check_playing() -> void:
	FileAccess.open("res://bricks_play.tscn", FileAccess.WRITE).store_string(GAME)
	await t.files_ready()
	var games := []
	for share in SHARES:
		var log := ProjectSettings.globalize_path("res://bricks_play_%d.log" % games.size())
		games.append([OS.create_process(OS.get_executable_path(), ["--headless", "--fixed-fps", "60", "--path", ProjectSettings.globalize_path("res://"), "--log-file", log, "res://bricks_play.tscn", "--"] + share), log, share])
	var deadline := Time.get_ticks_msec() + 80000
	for game in games:
		while OS.is_process_running(game[0]) and Time.get_ticks_msec() < deadline: await t.pause(0.2)
		if OS.is_process_running(game[0]): OS.kill(game[0])
		var ended := false
		var errors := []
		for line in FileAccess.get_file_as_string(game[1]).split("\n"):
			if line.begins_with("CHECK|"):
				var parts := line.split("|", true, 3)
				t.check(parts[2], parts[1] == "ok", parts[3])
			elif line.begins_with("GAMEDONE|"): ended = true
			elif line.begins_with("CLIP|"): print(line)
			elif "SCRIPT ERROR" in line or line.begins_with("ERROR"): errors.append(line)
		t.check("the game of %s ended without an error" % ", ".join(game[2]), ended and errors.is_empty(), errors.slice(0, 6))


# What the addon says of any project must hold for the pieces it adds.
func _check_project() -> void:
	var found := await _ask("check_project", {"areas": ["code"], "wait_s": 45})
	var about: Array = found.get("findings", []).filter(func(finding): return "bricks/" in str(finding))
	t.check("our own checks find nothing wrong in the bricks", found.get("status") == "done" and about.is_empty(), about.slice(0, 5) if not about.is_empty() else found)


func _check_removing() -> void:
	var refused := await _ask("remove_brick", {"brick": "movement"})
	t.check("a brick that another needs stays", "playground needs movement" in str(refused.get("__error__")), refused)
	FileAccess.open("res://uses.gd", FileAccess.WRITE).store_string("extends Node\nfunc _ready() -> void:\n\tParty.start(\"moon\")\n")
	FileAccess.open("res://bricks/party/party_parts.gd", FileAccess.READ_WRITE).store_string("# mine          ")
	var removed := await _ask("remove_brick", {"brick": "party"})
	t.check("removing says who still uses it", removed.get("still_used_in") == ["res://uses.gd"], removed)
	t.check("and leaves what a person changed", removed.get("kept_as_you_changed_them") == ["res://bricks/party/party_parts.gd"] and DirAccess.get_files_at("res://bricks/party").has("party_parts.gd") and not FileAccess.file_exists("res://bricks/party/party.gd"), removed)
	DirAccess.remove_absolute("res://bricks/party/party_parts.gd")
	for name in ["playground", "movement", "music", "feel", "clips", "challenge", "voices"]: await _ask("remove_brick", {"brick": name})
	await t.pause(0.5)
	var left := []
	_files_under("res://bricks", left)
	t.check("nothing is left behind", left.is_empty(), left)
	var project := FileAccess.get_file_as_string("res://project.godot")
	t.check("nor in the project settings", not "bricks/" in project and not "move_left" in project, project)


func _files_under(folder: String, found: Array) -> void:
	if not DirAccess.dir_exists_absolute(folder): return
	for name in DirAccess.get_files_at(folder):
		if not name.ends_with(".uid"): found.append(folder.path_join(name))
	for name in DirAccess.get_directories_at(folder): _files_under(folder.path_join(name), found)
