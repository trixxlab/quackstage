extends Node
## Everybody talks and nobody says a word: a voice of small syllables that follows
## the letters, higher for a question, louder for a shout. Each name has its own
## voice, always the same, without a recording.
##
## [codeblock]
## Voices.say("Bonjour ! Tu as vu mon canard ?", "Marcel", $Label)   # types it
## Voices.bubble($Marcel, "Il était là hier.")                       # over his head
## await Voices.finished
## [/codeblock]

signal finished(who: String)
## Each syllable: to open a mouth, or to shake a letter.
signal syllable(who: String, vowel: String)

const VOWELS := {"a": "aàâäáãå", "e": "eéèêëœæ", "i": "iîïíy", "o": "oôöóõ", "u": "uùûüú"}
const PAUSES := {",": 0.16, ";": 0.22, ":": 0.22, ".": 0.3, "!": 0.3, "?": 0.32, "…": 0.45, "\n": 0.3}
const PLAYERS := 6

## Letters each second.
@export_range(5.0, 80.0, 1.0) var speed := 26.0
@export_range(-40.0, 6.0, 0.5) var volume := -9.0
@export var bus := &"Master"
@export_dir var sound_folder := "res://bricks/voices/sounds"
## Any of these skips to the end of the sentence.
@export var skip_action := &"ui_accept"
@export_group("Bubble")
@export var bubble_color := Color("fffdf5")
@export var text_color := Color("201430")
@export var font_size := 22

var _voices := {}
var _players: Array[AudioStreamPlayer] = []
var _sounds := {}
var _talks := {}
var _layer: CanvasLayer
var _random := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for index in PLAYERS:
		var player := AudioStreamPlayer.new()
		player.bus = bus
		add_child(player)
		_players.append(player)
	for vowel in VOWELS:
		for start in ["", "b", "m"]:
			var path := sound_folder.path_join("%s%s.res" % [start, vowel])
			if ResourceLoader.exists(path): _sounds[start + vowel] = load(path)
	_layer = CanvasLayer.new()
	_layer.layer = 70
	add_child(_layer)


## Choose a voice instead of the one the name gives. [param pitch] 1 is an adult,
## 1.6 a mouse, 0.6 a troll.
func set_voice(who: String, pitch: float, tempo := 1.0) -> void:
	_voices[who] = {"pitch": pitch, "tempo": tempo, "lilt": 1.0}


## Say a text aloud. When [param label] is a Label or a RichTextLabel, the letters
## appear with the voice.
func say(text: String, who := "", label: Control = null) -> void:
	stop(who)
	var shown := text
	if label != null:
		label.text = text
		label.visible_characters = 0
		if label is RichTextLabel: shown = label.get_parsed_text()
	_talks[who] = {"text": shown, "label": label, "at": 0.0, "next": 0, "wait": 0.0, "voice": _voice(who), "last": -10}


## The same in a bubble above a node, 2D or 3D, that follows it. It goes away
## [param stay] seconds after the last word.
func bubble(target: Node, text: String, who := "", stay := 1.6) -> void:
	var name := who if not who.is_empty() else str(target.name)
	stop(name)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bubble_color
	style.set_corner_radius_all(14)
	style.set_content_margin_all(12)
	style.set_border_width_all(3)
	style.border_color = text_color
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", text_color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = minf(320.0, font_size * 0.56 * text.length() + 8.0)
	# The bubble has its final size at once: letters fill it.
	label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	panel.add_child(label)
	var tail := Polygon2D.new()
	tail.color = text_color
	tail.polygon = PackedVector2Array([Vector2(-11, 0), Vector2(11, 0), Vector2(0, 17)])
	panel.add_child(tail)
	var inside := Polygon2D.new()
	inside.color = bubble_color
	inside.polygon = PackedVector2Array([Vector2(-8, -4), Vector2(8, -4), Vector2(0, 11)])
	tail.add_child(inside)
	_layer.add_child(panel)
	say(text, name, label)
	_talks[name].merge({"panel": panel, "tail": tail, "target": target, "stay": stay})
	_place(_talks[name])
	panel.pivot_offset = panel.size / 2.0
	panel.scale = Vector2.ONE * 0.3
	panel.create_tween().tween_property(panel, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func is_talking(who := "") -> bool:
	return _talks.has(who)


## Show the end of the sentence at once.
func skip(who := "") -> void:
	if _talks.has(who): _talks[who].next = _talks[who].text.length()


func stop(who := "") -> void:
	if not _talks.has(who): return
	var talk: Dictionary = _talks[who]
	_talks.erase(who)
	if is_instance_valid(talk.label) and not talk.has("panel"): talk.label.visible_characters = -1
	if talk.has("panel") and is_instance_valid(talk.panel): talk.panel.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if _talks.is_empty() or skip_action.is_empty() or not InputMap.has_action(skip_action) or not event.is_action_pressed(skip_action): return
	for who in _talks: skip(who)


func _process(delta: float) -> void:
	var real := delta / maxf(0.001, Engine.time_scale)
	for who in _talks.keys():
		var talk: Dictionary = _talks[who]
		if talk.has("target"):
			if not is_instance_valid(talk.target) or not talk.target.is_inside_tree():
				stop(who)
				continue
			_place(talk)
		talk.wait -= real
		if talk.next >= talk.text.length():
			if is_instance_valid(talk.label): talk.label.visible_characters = -1
			if not talk.has("done"):
				talk.done = true
				talk.wait = talk.get("stay", 0.0)
				finished.emit(who)
			if talk.wait <= 0.0 and _talks.get(who) == talk: stop(who)
			continue
		while talk.wait <= 0.0 and talk.next < talk.text.length(): _letter(who, talk)


func _letter(who: String, talk: Dictionary) -> void:
	var text: String = talk.text
	var index: int = talk.next
	var letter := text[index]
	talk.next += 1
	talk.wait += 1.0 / (speed * talk.voice.tempo)
	if is_instance_valid(talk.label) and talk.label != null: talk.label.visible_characters = talk.next
	var after := text[index + 1] if index + 1 < text.length() else ""
	if PAUSES.has(letter) and after != letter:
		talk.wait += PAUSES[letter]
		return
	var small := letter.to_lower()
	for vowel in VOWELS:
		if small not in VOWELS[vowel]: continue
		# Two letters that make one sound are one syllable.
		if index - talk.last < 2: return
		talk.last = index
		var before := text[index - 1].to_lower() if index > 0 else " "
		var start := "b" if before in "bpdtgkcqv" else ("m" if before in "mnlrjwz" else "")
		_speak(who, talk, start + vowel, _melody(text, index, letter != small))
		syllable.emit(who, vowel)
		return


# How high this syllable is, in semitones: down along a sentence, up for a question.
func _melody(text: String, index: int, capital: bool) -> float:
	var end := index
	while end < text.length() and text[end] not in ".!?…\n": end += 1
	var start := index
	while start > 0 and text[start - 1] not in ".!?…\n": start -= 1
	var along := (index - start) / float(maxi(1, end - start))
	var height := lerpf(1.5, -2.0, along)
	if end < text.length() and text[end] == "?": height = lerpf(-1.0, 1.0, along) + (5.0 if along > 0.75 else 0.0)
	if end < text.length() and text[end] == "!": height += 2.5
	if capital and index > start: height += 3.0
	return height + _random.randf_range(-1.1, 1.1)


func _speak(who: String, talk: Dictionary, sound: String, height: float) -> void:
	if not _sounds.has(sound): return
	var free := _players.filter(func(player): return not player.playing)
	var player: AudioStreamPlayer = free[0] if not free.is_empty() else _players[0]
	player.stream = _sounds[sound]
	player.pitch_scale = clampf(talk.voice.pitch * pow(2.0, height * talk.voice.lilt / 12.0), 0.2, 4.0)
	player.volume_db = volume
	player.play()


# The same name always has the same voice.
func _voice(who: String) -> Dictionary:
	if not _voices.has(who):
		var chance := RandomNumberGenerator.new()
		chance.seed = who.hash()
		_voices[who] = {"pitch": 1.0 if who.is_empty() else chance.randf_range(0.7, 1.55), "tempo": 1.0 if who.is_empty() else chance.randf_range(0.85, 1.2), "lilt": chance.randf_range(0.7, 1.4)}
		if who == "narrator": _voices[who] = {"pitch": 0.72, "tempo": 0.85, "lilt": 0.6}
	return _voices[who]


func _place(talk: Dictionary) -> void:
	var target: Node = talk.target
	var panel: Control = talk.panel
	var at := Vector2.ZERO
	var seen := true
	if target is Node3D:
		var camera := get_viewport().get_camera_3d()
		if camera == null: return
		var over: Vector3 = target.global_position + Vector3.UP * _height(target)
		seen = not camera.is_position_behind(over)
		if seen: at = camera.unproject_position(over)
	elif target is CanvasItem: at = target.get_global_transform_with_canvas() * Vector2(target.size.x / 2.0 if target is Control else 0.0, 0.0 if target is Control else -_height(target))
	panel.visible = seen
	var screen := get_viewport().get_visible_rect().size
	panel.reset_size()
	var corner := Vector2(at.x - panel.size.x / 2.0, at.y - panel.size.y - 20.0)
	panel.position = corner.clamp(Vector2(8, 8), (screen - panel.size - Vector2(8, 26)).max(Vector2(8, 8)))
	talk.tail.position = Vector2(clampf(at.x - panel.position.x, 24.0, maxf(24.0, panel.size.x - 24.0)), panel.size.y - 2.0)


# Where the head ends, from the shape that touches the world.
func _height(target: Node) -> float:
	if target.has_meta("bubble_height"): return target.get_meta("bubble_height")
	var height := 2.0 if target is Node3D else 48.0
	for child in target.get_children():
		if child is CollisionShape3D and child.shape != null: height = child.position.y + child.shape.get_debug_mesh().get_aabb().end.y + 0.25
		elif child is CollisionShape2D and child.shape != null: height = -child.position.y - child.shape.get_rect().position.y + 10.0
	target.set_meta("bubble_height", height)
	return height
