extends Node
## A challenge that is the same for everybody today, a result made to be pasted in
## a chat, and trophies for doing silly things. Without a server or an account.
##
## [codeblock]
## var luck := Challenge.random()              # the same draw for everybody today
## Challenge.finish(1250, [2, 2, 1, 0, 2])     # 0 missed, 1 close, 2 good, 3 perfect
## Challenge.copy()                            # Mon jeu n°42 🟩🟩🟨⬛🟩 1250 🔥3
## Challenge.count("jump")                     # trophies; the feel brick does it alone
## [/codeblock]

signal finished(result: Dictionary)
signal earned(trophy: StringName)

const MARKS := ["⬛", "🟨", "🟩", "🟪"]
const CLEAR_MARKS := ["⬛", "🟧", "🟦", "⬜"]
const COLORS := [Color("3b3548"), Color("ffcf3f"), Color("55c96b"), Color("b06bff")]
const CLEAR_COLORS := [Color("3b3548"), Color("ff9a3c"), Color("3f8cff"), Color("f4f4f4")]
# name, what was done. The number is how many times before it is earned.
const TROPHIES := {
	"kangaroo": ["jump", 100, "Kangaroo", "Kangourou", "Jump 100 times", "Sauter 100 fois"],
	"moon": ["jump", 1000, "One small step", "Un petit pas pour l'homme", "Jump 1000 times", "Sauter 1000 fois"],
	"crash_test": ["hurt", 25, "Crash test dummy", "Mannequin d'essai", "Get hurt 25 times", "Se faire mal 25 fois"],
	"cat": ["death", 9, "Nine lives were not enough", "Neuf vies n'ont pas suffi", "Lose 9 times", "Perdre 9 fois"],
	"dragon": ["coin", 100, "Dragon", "Dragon sur son tas d'or", "Pick up 100 coins", "Ramasser 100 pièces"],
	"loud": ["explosion", 20, "Fan of silence", "Ami du silence", "Blow 20 things up", "Faire exploser 20 choses"],
	"humour": ["fart", 10, "Refined humour", "Humour raffiné", "You know what you did, 10 times", "Tu sais ce que tu as fait, 10 fois"],
	"finger": ["click", 200, "Nervous finger", "Doigt nerveux", "Press 200 buttons", "Appuyer sur 200 boutons"],
	"luck": ["win", 1, "Beginner's luck", "Chance du débutant", "Win once", "Gagner une fois"],
	"statue": ["statue", 1, "Statue", "Statue", "Touch nothing for a minute", "Ne toucher à rien pendant une minute"],
	"old_school": ["secret", 1, "Old school", "À l'ancienne", "Up, up, down, down...", "Haut, haut, bas, bas..."],
	"faithful": ["day", 7, "Every single day", "Tous les jours", "Play 7 days in a row", "Jouer 7 jours de suite"],
	"star": ["clip", 1, "Camera, action!", "Silence, on tourne !", "Keep a clip", "Garder un clip"],
}
const SECRET := [KEY_UP, KEY_UP, KEY_DOWN, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_LEFT, KEY_RIGHT, KEY_B, KEY_A]

## The day of challenge number 1, as year-month-day.
@export var first_day := "2026-01-01"
## Empty: the name of the project.
@export var game_name := ""
## Something to add under the result, such as the address of the game.
@export var link := ""
## Colours that everybody can tell apart.
@export var clear_colors := false
@export var trophies := true
@export var show_messages := true
@export var file := "user://challenge.cfg"

var _data := ConfigFile.new()
var _still := 0.0
var _typed: Array[int] = []
var _layer: CanvasLayer
var _queue: Array[String] = []
var _showing := false
# A test plays another day with this one.
var _today := ""
var _dirty := false


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_data.load(file)
	_layer = CanvasLayer.new()
	_layer.layer = 97
	add_child(_layer)
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.played.connect(func(moment: StringName, _power: float, _target: Node) -> void: count(str(moment)))
	var clips := get_node_or_null("/root/Clips")
	if clips != null: clips.saved.connect(func(_files: PackedStringArray) -> void: count("clip"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_APPLICATION_PAUSED: _save()


# --- The day --------------------------------------------------------------------

func day() -> String:
	return _today if not _today.is_empty() else Time.get_date_string_from_system()


## Which challenge this is: 1 on the first day.
func number() -> int:
	return _days_since(first_day) + 1


## Numbers drawn from it are the same for everybody today. Give a name for each
## use, so that adding one does not change the others.
func random(what := "") -> RandomNumberGenerator:
	var luck := RandomNumberGenerator.new()
	luck.seed = ("%s/%d/%s" % [_name(), number(), what]).hash()
	return luck


## Has today's challenge been played?
func is_done() -> bool:
	return _data.get_value("last", "day", "") == day()


## Days in a row, today or yesterday included.
func streak() -> int:
	var last: String = _data.get_value("last", "day", "")
	return int(_data.get_value("last", "streak", 0)) if not last.is_empty() and _days_since(last) <= 1 else 0


## The end of today's challenge. The first result of the day is the one that counts.
func finish(score: int, marks: Array = []) -> Dictionary:
	if not is_done():
		_data.set_value("last", "streak", streak() + 1)
		_data.set_value("last", "day", day())
		_data.set_value("last", "score", score)
		_data.set_value("last", "marks", marks.map(func(mark): return clampi(int(mark), 0, 3)))
		_data.set_value("best", "score", maxi(score, int(_data.get_value("best", "score", score))))
		_data.set_value("best", "streak", maxi(streak(), int(_data.get_value("best", "streak", 0))))
		_dirty = true
		_save()
		if streak() >= 7: count("day", 7)
	finished.emit(result())
	return result()


func result() -> Dictionary:
	return {"number": number(), "score": _data.get_value("last", "score", 0), "marks": _data.get_value("last", "marks", []), "streak": streak(), "best": _data.get_value("best", "score", 0)}


## The result as a text to paste anywhere.
func share_text() -> String:
	var now := result()
	var out := "%s %s%d\n" % [_name(), "n°" if _french() else "#", now.number]
	for index in now.marks.size():
		out += (CLEAR_MARKS if clear_colors else MARKS)[now.marks[index]]
		if index % 5 == 4 and index < now.marks.size() - 1: out += "\n"
	if not now.marks.is_empty(): out += "\n"
	out += str(now.score)
	if now.streak > 1: out += "  🔥%d" % now.streak
	if not link.is_empty(): out += "\n" + link
	return out


func copy() -> void:
	DisplayServer.clipboard_set(share_text())
	_announce("Copié ! Il ne reste qu'à le coller." if _french() else "Copied! Now paste it somewhere.")


## The result as a square picture. Gives its path, or "" when nothing is drawn.
func card(path := "user://challenge.png") -> String:
	if DisplayServer.get_name() == "headless": return ""
	var now := result()
	var view := SubViewport.new()
	view.size = Vector2i(1080, 1080)
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var back := TextureRect.new()
	var colors := Gradient.new()
	var hue := fposmod(now.number * 0.137, 1.0)
	colors.colors = PackedColorArray([Color.from_hsv(hue, 0.55, 0.42), Color.from_hsv(fposmod(hue + 0.13, 1.0), 0.7, 0.16)])
	var fill := GradientTexture2D.new()
	fill.gradient = colors
	fill.fill_to = Vector2(0.6, 1)
	back.texture = fill
	back.size = Vector2(1080, 1080)
	view.add_child(back)
	_write_on(view, _name(), 84, 84)
	_write_on(view, ("Défi n°%d" if _french() else "Challenge #%d") % now.number, 200, 50, Color(1, 1, 1, 0.75))
	var rows := ceili(now.marks.size() / 5.0)
	var side := minf(130.0, 420.0 / maxi(1, rows))
	for index in now.marks.size():
		var in_row := mini(5, now.marks.size() - index / 5 * 5)
		var tile := Panel.new()
		var style := StyleBoxFlat.new()
		style.bg_color = (CLEAR_COLORS if clear_colors else COLORS)[now.marks[index]]
		style.set_corner_radius_all(int(side * 0.18))
		tile.add_theme_stylebox_override("panel", style)
		tile.size = Vector2.ONE * side * 0.88
		tile.position = Vector2(540 + (index % 5 - in_row / 2.0) * side + side * 0.06, 520 - rows * side / 2.0 + index / 5 * side)
		view.add_child(tile)
	_write_on(view, str(now.score), 750, 150)
	if now.streak > 1: _write_on(view, ("%d jours de suite" if _french() else "%d days in a row") % now.streak, 950, 50, Color("ffcf3f"))
	elif not link.is_empty(): _write_on(view, link, 960, 40, Color(1, 1, 1, 0.7))
	add_child(view)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	view.queue_free()
	return path if image != null and image.save_png(path) == OK else ""


# --- Trophies -------------------------------------------------------------------

## Something was done, once more. Trophies listen, and yours can: see [method how_many].
func count(what: String, by := 1) -> void:
	var total := int(_data.get_value("counts", what, 0)) + by
	_data.set_value("counts", what, total)
	_dirty = true
	if not trophies: return
	for name in TROPHIES:
		var trophy: Array = TROPHIES[name]
		if trophy[0] == what and total >= trophy[1] and not has_trophy(name): _give(name)


func how_many(what: String) -> int:
	return int(_data.get_value("counts", what, 0))


func has_trophy(name: StringName) -> bool:
	return bool(_data.get_value("trophies", str(name), false))


## Every trophy, for a screen that shows them.
func all_trophies() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for name in TROPHIES:
		var trophy: Array = TROPHIES[name]
		list.append({"name": name, "title": trophy[3 if _french() else 2], "how": trophy[5 if _french() else 4], "earned": has_trophy(name), "done": mini(how_many(trophy[0]), trophy[1]), "needed": trophy[1]})
	return list


## Forget the days, the counts and the trophies.
func reset() -> void:
	_data = ConfigFile.new()
	_dirty = true
	_save()


func _give(name: String) -> void:
	_data.set_value("trophies", name, true)
	_save()
	var trophy: Array = TROPHIES[name]
	_announce("🏆  %s\n%s" % [trophy[3 if _french() else 2], trophy[5 if _french() else 4]])
	earned.emit(StringName(name))


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion: return
	_still = 0.0
	if not event is InputEventKey or not event.pressed or event.echo: return
	_typed.append(event.keycode)
	if _typed.size() > SECRET.size(): _typed.pop_front()
	if _typed == SECRET: count("secret")


func _process(delta: float) -> void:
	_still += delta / maxf(0.001, Engine.time_scale)
	if _still >= 60.0 and not get_tree().paused and get_tree().current_scene != null and not has_trophy("statue"): count("statue")
	if not _queue.is_empty() and not _showing: _show(_queue.pop_front())


# --- Small helpers --------------------------------------------------------------

func _save() -> void:
	if _dirty and _data.save(file) == OK: _dirty = false


func _days_since(from: String) -> int:
	return roundi((Time.get_unix_time_from_datetime_string(day() + "T12:00:00") - Time.get_unix_time_from_datetime_string(from + "T12:00:00")) / 86400.0)


func _name() -> String:
	return game_name if not game_name.is_empty() else str(ProjectSettings.get_setting("application/config/name", "Game"))


func _french() -> bool:
	return TranslationServer.get_locale().begins_with("fr")


func _announce(text: String) -> void:
	if show_messages: _queue.append(text)


func _show(text: String) -> void:
	_showing = true
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("201430", 0.94)
	style.border_color = Color("ffcf3f")
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.text = text
	label.add_theme_font_size_override("font_size", 20)
	panel.add_child(label)
	_layer.add_child(panel)
	var wide := get_viewport().get_visible_rect().size.x
	panel.position = Vector2(wide, 20)
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.play("gem", null)
	var tween := create_tween().set_ignore_time_scale(true)
	tween.tween_property(panel, "position:x", wide - panel.get_combined_minimum_size().x - 20.0, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(3.0)
	tween.tween_property(panel, "position:x", wide + 10.0, 0.3).set_ease(Tween.EASE_IN)
	tween.tween_callback(func() -> void:
		panel.queue_free()
		_showing = false)


func _write_on(view: SubViewport, text: String, top: float, size: int, color := Color.WHITE) -> void:
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.position = Vector2(60, top)
	label.size = Vector2(960, size * 1.5)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	view.add_child(label)
