extends Node
## Changes the rules for a laugh, in any game and without touching its code:
## big heads, googly eyes on everybody, a rain of rubber ducks, a silent movie.
## Each one goes away by itself and leaves the game as it was.
##
## [codeblock]
## Party.start("googly_eyes")          # until Party.stop("googly_eyes")
## Party.surprise()                    # draws one, for `lasts` seconds
## Party.vote()                        # players or viewers choose between three
## [/codeblock]

signal started(effect: StringName)
signal ended(effect: StringName)
## The effect that won, and how many voted for each choice.
signal voted(effect: StringName, counts: Array)

const EFFECTS := {
	"big_heads": ["Big heads", "Grosses têtes"], "googly_eyes": ["Googly eyes", "Yeux qui roulent"], "party_hats": ["Party hats", "Chapeaux de fête"],
	"tiny": ["Tiny folk", "Tout petits"], "giant": ["Giants", "Géants"], "jelly": ["Made of jelly", "En gelée"], "dance": ["Everybody dances", "Tout le monde danse"],
	"moon": ["On the moon", "Sur la lune"], "slow_motion": ["Slow motion", "Au ralenti"], "turbo": ["Turbo", "Turbo"],
	"duck_rain": ["Rain of ducks", "Pluie de canards"], "confetti": ["Confetti", "Confettis"],
	"upside_down": ["Upside down", "La tête en bas"], "mirror": ["Mirror world", "Monde miroir"], "dizzy": ["Dizzy", "Tête qui tourne"],
	"disco": ["Disco", "Disco"], "silent_movie": ["Silent movie", "Film muet"], "pixels": ["Big pixels", "Gros pixels"], "old_tv": ["Old television", "Vieille télé"],
	"chipmunk": ["Chipmunk voices", "Voix d'écureuil"], "deep_voice": ["Deep voices", "Grosse voix"], "documentary": ["Wildlife documentary", "Documentaire animalier"],
}
const SCREEN := {"upside_down": "flip", "mirror": "mirror", "dizzy": "dizzy", "disco": "disco", "silent_movie": "movie", "pixels": "pixels", "old_tv": "tv"}
const ON_BODIES := ["big_heads", "googly_eyes", "party_hats", "tiny", "giant", "jelly", "dance"]
# Two of a kind at once would fight each other.
const RIVALS := [["tiny", "giant"], ["slow_motion", "turbo"], ["chipmunk", "deep_voice"], ["silent_movie", "documentary"], ["silent_movie", "disco"], ["jelly", "dance"], ["pixels", "old_tv"]]
const CARDS := {
	"en": ["“Heavens! What is that?”", "“Our hero presses on, against all reason.”", "“Meanwhile, far away...”", "“This changes everything!”", "“She said nothing. It is a silent movie.”", "“And then, a noise nobody could hear.”"],
	"fr": ["« Ciel ! Qu'est-ce donc ? »", "« Notre héros continue, contre toute raison. »", "« Pendant ce temps, au loin... »", "« Cela change tout ! »", "« Personne ne dit rien. C'est un film muet. »", "« Soudain, un bruit que nul n'entendit. »"],
}
const NARRATOR := {
	"en": {
		"idle": ["Here we observe the player in their natural habitat.", "It stops. Perhaps it is thinking. We may never know.", "Notice how it goes in circles. Nobody knows why."],
		"jump": ["It jumps. For no reason at all.", "A leap! It must have seen something.", "It jumps again. Science has no explanation."],
		"land": ["The landing: graceful, by its own standards.", "It has met the ground. They already knew each other."],
		"hurt": ["Nature is cruel. The player, a little clumsy.", "It did not see that coming. We did."],
		"coin": ["It hoards shiny things. It cannot spend them.", "One more for the nest."],
		"hit": ["A territorial dispute. Loud, and quite pointless.", "The other one was only passing by."],
		"death": ["And so the cycle begins again. In about three seconds.", "It will be missed. Briefly."],
		"win": ["Against all odds, the species survives."],
	},
	"fr": {
		"idle": ["Nous observons ici le joueur dans son habitat naturel.", "Il s'arrête. Il réfléchit, peut-être. Nul ne le saura.", "Remarquez comme il tourne en rond. On ignore pourquoi."],
		"jump": ["Il saute. Sans aucune raison.", "Un bond ! Il a dû voir quelque chose.", "Il saute encore. La science n'a pas d'explication."],
		"land": ["L'atterrissage : gracieux, selon ses propres critères.", "Il a rencontré le sol. Ils se connaissaient déjà."],
		"hurt": ["La nature est cruelle. Le joueur, un peu maladroit.", "Il ne l'a pas vu venir. Nous, si."],
		"coin": ["Il amasse ce qui brille. Il ne pourra pas le dépenser.", "Encore une pour le nid."],
		"hit": ["Un conflit de territoire. Bruyant, et bien inutile.", "L'autre ne faisait que passer."],
		"death": ["Et le cycle recommence. Dans trois secondes environ.", "Il nous manquera. Brièvement."],
		"win": ["Contre toute attente, l'espèce survit."],
	},
}

## Seconds between two surprises. 0: only when asked.
@export_range(0.0, 600.0, 1.0) var every := 0.0
## Seconds a surprise lasts.
@export_range(2.0, 300.0, 1.0) var lasts := 20.0
## Ask players to choose between three instead of drawing one.
@export var by_vote := false
## Draw only among these. Empty: all of them.
@export var only: Array[StringName] = []
## Never draw these. Some players get sick when the image moves.
@export var never: Array[StringName] = []
## A key for a surprise while testing. KEY_NONE for none.
@export var hotkey := KEY_F9
## Show the name of the effect, the draw and the votes.
@export var banner := true
@export_range(5.0, 120.0, 1.0) var vote_time := 15.0
## Name of a Twitch channel whose viewers vote by typing 1, 2 or 3. The game only
## reads the public chat: no account, no password, and nothing is sent.
@export var twitch_channel := ""
## Same number, same surprises. 0 changes each time.
@export var fixed_seed := 0

var active := {}

var _random := RandomNumberGenerator.new()
var _wait := 0.0
var _clock := 0.0
var _screen: ColorRect
var _screen_values := {}
var _ui: CanvasLayer
var _title: Label
var _caption: Label
var _bar: ColorRect
var _choices: VBoxContainer
var _spin := {}
var _vote := {}
var _bodies := {}
var _last_drawn := ""
var _caption_left := 0.0
var _next_line := 0.0
var _said := {}
var _chat: WebSocketPeer
var _chat_wait := 0.0
var _chat_joined := false
var _chat_address := "wss://irc-ws.chat.twitch.tv:443"
const Parts := preload("res://bricks/party/party_parts.gd")
const Things := preload("res://bricks/party/party_things.gd")


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = 900
	if fixed_seed != 0: _random.seed = fixed_seed
	_wait = every
	var layer := CanvasLayer.new()
	layer.layer = 80
	add_child(layer)
	_screen = ColorRect.new()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.material = ShaderMaterial.new()
	_screen.material.shader = preload("res://bricks/party/party_screen.gdshader")
	_screen.hide()
	layer.add_child(_screen)
	_build_ui()
	get_tree().node_added.connect(_on_node_added)
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.played.connect(func(moment: StringName, _power: float, _target: Node) -> void: _narrate(str(moment)))


func _exit_tree() -> void:
	stop_all()


func _unhandled_key_input(event: InputEvent) -> void:
	if hotkey != KEY_NONE and event is InputEventKey and event.pressed and not event.echo and event.keycode == hotkey: surprise()
	elif not _vote.is_empty() and event is InputEventKey and event.pressed and not event.echo and event.keycode >= KEY_1 and event.keycode < KEY_1 + _vote.choices.size(): count_vote("keyboard", event.keycode - KEY_1 + 1)


# --- What a game calls ----------------------------------------------------------

## Start an effect, for [param seconds] or until [method stop].
func start(effect: StringName, seconds := 0.0) -> bool:
	var name := str(effect)
	if not EFFECTS.has(name):
		push_warning("Party: no effect named %s. There are: %s" % [name, ", ".join(EFFECTS.keys())])
		return false
	for pair in RIVALS:
		if name in pair: stop(pair[1 - pair.find(name)])
	if active.has(name):
		active[name].left = seconds if seconds > 0.0 else INF
		return true
	active[name] = {"left": seconds if seconds > 0.0 else INF, "total": seconds, "undo": []}
	if SCREEN.has(name): _screen_values[SCREEN[name]] = _screen_values.get(SCREEN[name], 0.0)
	match name:
		"moon": _pull(name, 0.28)
		"slow_motion": _speed(name, 0.6)
		"turbo": _speed(name, 1.45)
		"chipmunk": _pitch(name, 1.55)
		"deep_voice": _pitch(name, 0.68)
		"confetti": _add_to_ui(name, Things.confetti(get_viewport().get_visible_rect().size))
		"duck_rain": active[name].drop = 0.0
		"documentary": _next_line = 0.3
		"silent_movie": _next_line = 1.0
	if name in ON_BODIES:
		for body in _characters(): _dress(name, body)
	started.emit(effect)
	return true


func stop(effect: StringName) -> void:
	var name := str(effect)
	if not active.has(name): return
	var ending: Dictionary = active[name]
	active.erase(name)
	ending.undo.reverse()
	for undo: Callable in ending.undo: undo.call()
	if name in ["documentary", "silent_movie"]: _caption_left = 0.0
	ended.emit(effect)


func stop_all() -> void:
	for name in active.keys(): stop(name)


## Draw an effect, with a small drum roll.
func surprise(seconds := 0.0) -> void:
	var choices := _draw(1)
	if choices.is_empty(): return
	if not banner: return _begin(choices[0], seconds)
	_spin = {"left": 1.1, "to": choices[0], "seconds": seconds, "next": 0.0}


## Let players choose. Call [method count_vote] for each vote, or use the keys 1
## to 3, or fill [member twitch_channel].
func vote(count := 3, seconds := 0.0) -> Array:
	var choices := _draw(count)
	if choices.size() < 2: return []
	_vote = {"choices": choices, "left": seconds if seconds > 0.0 else vote_time, "who": {}, "counts": choices.map(func(_choice): return 0)}
	_show_choices()
	return choices


## One voice each: the last choice of a person counts.
func count_vote(who: String, number: int) -> void:
	if _vote.is_empty() or number < 1 or number > _vote.choices.size(): return
	if _vote.who.has(who): _vote.counts[_vote.who[who] - 1] -= 1
	_vote.who[who] = number
	_vote.counts[number - 1] += 1
	_show_choices()


## The name of an effect in the language of the player.
func title(effect: StringName) -> String:
	return EFFECTS[str(effect)][1 if _french() else 0]


# --- Every frame ----------------------------------------------------------------

func _process(delta: float) -> void:
	var real := delta / maxf(0.001, Engine.time_scale)
	if not get_tree().paused:
		_clock += real
		for name in active.keys():
			active[name].left -= real
			if active[name].left <= 0.0: stop(name)
		_run_schedule(real)
	_run_spin(real)
	_run_vote(real)
	_run_chat(real)
	_run_bodies(real)
	if active.has("duck_rain"): _rain(real)
	_run_captions(real)
	var changed := false
	for name in SCREEN:
		var key: String = SCREEN[name]
		if not _screen_values.has(key): continue
		_screen_values[key] = move_toward(_screen_values[key], 1.0 if active.has(name) else 0.0, real * 3.0)
		_screen.material.set_shader_parameter(key, _screen_values[key])
		if _screen_values[key] <= 0.0 and not active.has(name): _screen_values.erase(key)
		changed = true
	if changed: _screen.material.set_shader_parameter("beat", _phase())
	_screen.visible = not _screen_values.is_empty()
	_show_title()


func _run_schedule(real: float) -> void:
	if every <= 0.0 or not _vote.is_empty() or not _spin.is_empty(): return
	_wait -= real
	if _wait > 0.0: return
	_wait = every + lasts
	if by_vote: vote()
	else: surprise()


func _run_spin(real: float) -> void:
	if _spin.is_empty(): return
	_spin.left -= real
	_spin.next -= real
	if _spin.next <= 0.0:
		_spin.next = lerpf(0.16, 0.05, clampf(_spin.left, 0.0, 1.0))
		_title.text = title(EFFECTS.keys()[_random.randi() % EFFECTS.size()])
		_sound("hover")
	if _spin.left > 0.0: return
	var chosen: Dictionary = _spin
	_spin = {}
	_begin(chosen.to, chosen.seconds)


func _begin(effect: String, seconds: float) -> void:
	_last_drawn = effect
	_sound("power_up")
	start(effect, seconds if seconds > 0.0 else lasts)


func _run_vote(real: float) -> void:
	if _vote.is_empty(): return
	_vote.left -= real
	if _vote.left > 0.0: return
	var best: int = _vote.counts.max()
	var first := range(_vote.choices.size()).filter(func(index): return _vote.counts[index] == best)
	var winner: String = _vote.choices[first[_random.randi() % first.size()]]
	var counts: Array = _vote.counts
	_vote = {}
	_choices.hide()
	_begin(winner, 0.0)
	voted.emit(StringName(winner), counts)


func _draw(count: int) -> Array:
	var bag: Array = (EFFECTS.keys() if only.is_empty() else only.map(func(item): return str(item))).filter(func(name): return EFFECTS.has(name) and StringName(name) not in never and not active.has(name) and name != _last_drawn and _makes_sense(name))
	var chosen := []
	while chosen.size() < count and not bag.is_empty(): chosen.append(bag.pop_at(_random.randi() % bag.size()))
	return chosen


# Big heads need heads, and a dance needs somebody.
func _makes_sense(name: String) -> bool:
	if name not in ON_BODIES: return name != "duck_rain" or _view() != null
	var bodies := _characters()
	return not bodies.is_empty() and (name != "big_heads" or bodies.any(func(body): return Parts.has_head(body)))


# --- Characters -----------------------------------------------------------------

func _characters() -> Array:
	var root: Node = get_tree().root
	var found := root.find_children("*", "CharacterBody2D", true, false) + root.find_children("*", "CharacterBody3D", true, false)
	for group in ["player", "enemy", "enemies", "npc", "party"]:
		for node in get_tree().get_nodes_in_group(group):
			if (node is Node2D or node is Node3D) and node not in found: found.append(node)
	return found.filter(func(node): return not node.has_meta("no_party")).slice(0, 80)


func _on_node_added(node: Node) -> void:
	if not (node is CharacterBody2D or node is CharacterBody3D) or node.has_meta("no_party"): return
	# Its own children arrive after it.
	_dress_later.call_deferred(node.get_instance_id())


func _dress_later(id: int) -> void:
	var node := instance_from_id(id) as Node
	if node == null or not node.is_inside_tree(): return
	for name in active:
		if name in ON_BODIES: _dress(name, node)


func _dress(name: String, body: Node) -> void:
	var seen := Parts.visual(body)
	if seen == null: return
	var undo: Array = active[name].undo
	match name:
		"tiny", "giant": undo.append(Parts.resize(seen, 0.45 if name == "tiny" else 1.9))
		"big_heads": undo.append_array(Parts.swell_heads(body, 2.3))
		"googly_eyes", "party_hats":
			var worn: Node = Things.eyes(body, seen) if name == "googly_eyes" else Things.hat(body, seen)
			if worn != null: undo.append(func() -> void:
				if is_instance_valid(worn): worn.queue_free())
		"jelly", "dance":
			_bodies[seen.get_instance_id()] = {"node": seen, "kind": name, "factor": Vector2.ONE, "tilt": 0.0, "bottom": Parts.bottom(seen), "offset": _random.randf() * TAU}
			undo.append(_calm.bind(seen.get_instance_id()))


func _calm(id: int) -> void:
	if not _bodies.has(id): return
	_shape(_bodies[id], Vector2.ONE, 0.0)
	_bodies.erase(id)


func _run_bodies(_real: float) -> void:
	for id in _bodies.keys():
		var body: Dictionary = _bodies[id]
		if not is_instance_valid(body.node):
			_bodies.erase(id)
			continue
		if body.kind == "jelly":
			var wave := sin(_clock * 11.0 + body.offset) * 0.22
			_shape(body, Vector2(1.0 + wave, 1.0 - wave), sin(_clock * 7.0 + body.offset) * 0.08)
			continue
		var phase := _phase()
		var bounce := pow(1.0 - phase, 2.0)
		var side := 1.0 if int(_beat_number()) % 2 == 0 else -1.0
		_shape(body, Vector2(1.0 + bounce * 0.2, 1.0 - bounce * 0.2), side * 0.2 * sin(phase * PI))


# Only the difference with the last frame is applied, so that the game may go on
# moving, turning and scaling its own nodes.
func _shape(body: Dictionary, factor: Vector2, tilt: float) -> void:
	var node: Node = body.node
	var change: Vector2 = factor / body.factor
	# The feet stay on the ground.
	node.position.y += body.bottom * node.scale.y * (1.0 - change.y)
	if node is Node3D:
		node.scale *= Vector3(change.x, change.y, change.x)
		node.rotation.z += tilt - body.tilt
	else:
		node.scale *= change
		node.rotation += tilt - body.tilt
	body.factor = factor
	body.tilt = tilt


# --- Rules ----------------------------------------------------------------------

func _pull(name: String, factor: float) -> void:
	for flat in [true, false]:
		var setting := "physics/%s/default_gravity" % ("2d" if flat else "3d")
		var usual: float = ProjectSettings.get_setting(setting, 980.0 if flat else 9.8)
		var space: RID = get_viewport().find_world_2d().space if flat else get_viewport().find_world_3d().space
		var change := func(value: float) -> void:
			if flat: PhysicsServer2D.area_set_param(space, PhysicsServer2D.AREA_PARAM_GRAVITY, value)
			else: PhysicsServer3D.area_set_param(space, PhysicsServer3D.AREA_PARAM_GRAVITY, value)
		change.call(usual * factor)
		active[name].undo.append(change.bind(usual))


func _speed(name: String, factor: float) -> void:
	Engine.time_scale *= factor
	active[name].undo.append(func() -> void: Engine.time_scale /= factor)


func _pitch(name: String, factor: float) -> void:
	var effect := AudioEffectPitchShift.new()
	effect.pitch_scale = factor
	AudioServer.add_bus_effect(0, effect)
	active[name].undo.append(func() -> void:
		for index in range(AudioServer.get_bus_effect_count(0) - 1, -1, -1):
			if AudioServer.get_bus_effect(0, index) == effect: AudioServer.remove_bus_effect(0, index))


func _rain(real: float) -> void:
	var rain: Dictionary = active.duck_rain
	rain.drop -= real
	if rain.drop > 0.0: return
	rain.drop = 0.16
	var ducks := get_tree().get_nodes_in_group("party_ducks")
	if ducks.size() >= 70: ducks[0].queue_free()
	var view := _view()
	if view == null: return
	var duck: Node
	if view is Camera3D:
		var ahead: Vector3 = -view.global_basis.z
		ahead.y = 0.0
		var middle: Vector3 = view.global_position + (ahead.normalized() if ahead.length() > 0.01 else Vector3.ZERO) * _random.randf_range(3.0, 14.0)
		duck = Things.duck_3d(_random)
		_scene().add_child(duck)
		duck.global_position = middle + Vector3(_random.randf_range(-6, 6), _random.randf_range(5, 8), _random.randf_range(-4, 4))
	else:
		var box: Rect2 = get_viewport().get_canvas_transform().affine_inverse() * get_viewport().get_visible_rect()
		duck = Things.duck_2d(_random, box.size.y / 648.0)
		_scene().add_child(duck)
		duck.global_position = Vector2(_random.randf_range(box.position.x, box.end.x), box.position.y - 40.0)
	duck.add_to_group("party_ducks")
	duck.landed.connect(func() -> void: _sound("squeak", 0.35))
	if rain.undo.is_empty(): rain.undo.append(func() -> void:
		if is_inside_tree():
			for left in get_tree().get_nodes_in_group("party_ducks"): left.leave())


# --- What is written on the screen ----------------------------------------------

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 95
	add_child(_ui)
	_title = _label(38, HORIZONTAL_ALIGNMENT_CENTER)
	_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_title.offset_top = 26
	_bar = ColorRect.new()
	_bar.color = Color("ffd23e")
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_bar)
	_caption = _label(24, HORIZONTAL_ALIGNMENT_CENTER)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_caption.offset_left = 60
	_caption.offset_right = -60
	_caption.offset_top = -110
	_caption.offset_bottom = -34
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_choices = VBoxContainer.new()
	_choices.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_choices.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_choices.grow_vertical = Control.GROW_DIRECTION_BOTH
	_choices.offset_right = -30
	_choices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_choices)
	for control in [_title, _bar, _caption, _choices]: control.hide()


func _label(size: int, align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_constant_override("outline_size", size / 3)
	label.add_theme_color_override("font_outline_color", Color("201430"))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(label)
	return label


func _show_title() -> void:
	var timed := active.keys().filter(func(name): return is_finite(active[name].left))
	_title.visible = banner and (not _spin.is_empty() or not timed.is_empty())
	_bar.visible = banner and _spin.is_empty() and not timed.is_empty()
	if not _title.visible or not _spin.is_empty(): return
	_title.text = title(timed[-1])
	var share: float = clampf(active[timed[-1]].left / maxf(0.01, active[timed[-1]].total), 0.0, 1.0)
	_bar.size = Vector2(220.0 * share, 5)
	_bar.position = Vector2(get_viewport().get_visible_rect().size.x / 2.0 - _bar.size.x / 2.0, _title.position.y + _title.size.y + 2)


func _show_choices() -> void:
	for child in _choices.get_children():
		_choices.remove_child(child)
		child.queue_free()
	_choices.visible = banner
	var total: int = maxi(1, _vote.who.size())
	for index in _vote.choices.size():
		var row := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color("201430", 0.82)
		style.set_corner_radius_all(8)
		style.set_content_margin_all(10)
		row.add_theme_stylebox_override("panel", style)
		var column := VBoxContainer.new()
		row.add_child(column)
		var line := Label.new()
		line.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		line.text = "%d   %s" % [index + 1, title(_vote.choices[index])]
		line.add_theme_font_size_override("font_size", 22)
		column.add_child(line)
		var share := ProgressBar.new()
		share.custom_minimum_size = Vector2(260, 8)
		share.show_percentage = false
		share.value = 100.0 * _vote.counts[index] / total
		column.add_child(share)
		_choices.add_child(row)


func _narrate(moment: String) -> void:
	if not active.has("documentary") or _caption_left > 0.6: return
	var lines: Dictionary = NARRATOR["fr" if _french() else "en"]
	if lines.has(moment): _say_line(moment, lines[moment])


func _say_line(key: String, lines: Array) -> void:
	# In order, so that a joke comes back as late as it can.
	var index: int = _said.get(key, 0)
	_said[key] = index + 1
	_caption.text = lines[index % lines.size()]
	_caption_left = 1.8 + _caption.text.length() * 0.045
	_next_line = _caption_left + 3.0
	var voices := get_node_or_null("/root/Voices")
	if voices != null and active.has("documentary"): voices.say(_caption.text, "narrator")


func _run_captions(real: float) -> void:
	_caption_left -= real
	_next_line -= real
	if _next_line <= 0.0:
		var language := "fr" if _french() else "en"
		if active.has("documentary"): _say_line("idle", NARRATOR[language].idle)
		elif active.has("silent_movie"): _say_line("card", CARDS[language])
	_caption.visible = _caption_left > 0.0
	_caption.modulate.a = clampf(_caption_left * 3.0, 0.0, 1.0)


func _add_to_ui(name: String, node: Node) -> void:
	_ui.add_child(node)
	active[name].undo.append(func() -> void:
		if is_instance_valid(node): node.leave())


# --- Chat -----------------------------------------------------------------------

func _run_chat(real: float) -> void:
	if twitch_channel.is_empty():
		if _chat != null: _chat = null
		return
	if _chat == null:
		_chat_wait -= real
		if _chat_wait > 0.0: return
		_chat_wait = 10.0
		_chat_joined = false
		_chat = WebSocketPeer.new()
		if _chat.connect_to_url(_chat_address) != OK: _chat = null
		return
	_chat.poll()
	match _chat.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _chat_joined:
				_chat_joined = true
				# The name Twitch gives to those who only read.
				_chat.send_text("NICK justinfan%d" % randi_range(10000, 99999))
				_chat.send_text("JOIN #%s" % twitch_channel.to_lower().trim_prefix("#"))
			while _chat != null and _chat.get_available_packet_count() > 0: _read_chat(_chat.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED: _chat = null


func _read_chat(text: String) -> void:
	for line in text.split("\r\n", false):
		if line.begins_with("PING"): _chat.send_text(line.replace("PING", "PONG"))
		elif " PRIVMSG " in line and line.begins_with(":"):
			var who := line.substr(1, line.find("!") - 1)
			var said := line.substr(line.find(" :", line.find(" PRIVMSG ")) + 2).strip_edges()
			if said.length() == 1 and said.is_valid_int(): count_vote("chat:" + who, int(said))


# --- Small helpers --------------------------------------------------------------

func _phase() -> float:
	var music := get_node_or_null("/root/Music")
	if music != null and music.tempo() > 0.0 and music.is_playing(): return music.beat_phase()
	return fposmod(_clock * 2.0, 1.0)


func _beat_number() -> float:
	var music := get_node_or_null("/root/Music")
	if music != null and music.tempo() > 0.0 and music.is_playing(): return music.position_in_beats()
	return _clock * 2.0


func _view() -> Node:
	var view := get_viewport()
	if view.get_camera_3d() != null: return view.get_camera_3d()
	# A menu is flat too, but it has no place where a duck could fall.
	return _scene() if view.get_camera_2d() != null or _scene() is Node2D or not _scene().find_children("*", "Node2D", true, false).is_empty() else null


func _scene() -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else get_tree().root


func _sound(name: String, power := 1.0) -> void:
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.play(name, null, power)


func _french() -> bool:
	return TranslationServer.get_locale().begins_with("fr")
