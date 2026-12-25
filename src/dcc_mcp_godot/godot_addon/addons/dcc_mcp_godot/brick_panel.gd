@tool
extends VBoxContainer
# The Bricks tab of Director Studio: compose a music, hear and keep sounds. The
# shelf of bricks takes the place of the activity, as the report of the Labo does.

const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const List = preload("res://addons/dcc_mcp_godot/brick_list.gd")
const Styles = preload("res://addons/dcc_mcp_godot/music_styles.gd")
const Library = preload("res://addons/dcc_mcp_godot/sound_library.gd")

const QUIET := Color(0.62, 0.65, 0.7)
const GOOD := Color(0.45, 0.8, 0.5)
const BAD := Color(0.95, 0.5, 0.45)

var shelf: ScrollContainer

var _bricks
var _cards := {}
var _styles: OptionButton
var _dice: Button
var _listen: Button
var _keep: Button
var _danger: HSlider
var _about: Label
var _name: LineEdit
var _seed := 1
var _player: AudioStreamPlayer
# What was composed last, to hear it again or to keep it: {params, stream, title}.
var _music := {}
var _family: OptionButton
var _board: HFlowContainer
var _keep_sound: Button
var _sound := ""
var _status: Label


func setup(studio) -> void:
	_bricks = studio.bricks
	shelf = ScrollContainer.new()
	shelf.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var grid := HFlowContainer.new()
	grid.name = "Cards"
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	shelf.add_child(grid)
	shelf.hide()


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.volume_db = -6.0
	add_child(_player)
	for name in List.BRICKS: _add_card(name)
	_title("bricks_music")
	var row := HBoxContainer.new()
	add_child(row)
	_styles = OptionButton.new()
	_styles.size_flags_horizontal = SIZE_EXPAND_FILL
	_styles.add_item(Text.get_text("bricks_surprise"))
	for style in Styles.STYLES: _styles.add_item(List.STYLES[style][Text.column()])
	_styles.item_selected.connect(func(_index: int) -> void: _forget_music())
	row.add_child(_styles)
	_dice = _button(row, "bricks_dice", "RandomNumberGenerator", _roll, "bricks_dice_hint")
	_listen = _button(row, "bricks_listen", "Play", _on_listen)
	var danger := HBoxContainer.new()
	add_child(danger)
	var calm := Label.new()
	calm.text = Text.get_text("bricks_calm")
	danger.add_child(calm)
	_danger = HSlider.new()
	_danger.max_value = 1.0
	_danger.step = 0.05
	_danger.value = 1.0
	_danger.size_flags_horizontal = SIZE_EXPAND_FILL
	_danger.size_flags_vertical = SIZE_SHRINK_CENTER
	_danger.tooltip_text = Text.get_text("bricks_danger_hint")
	_danger.value_changed.connect(func(_value: float) -> void: _set_layers())
	danger.add_child(_danger)
	var wild := Label.new()
	wild.text = Text.get_text("bricks_danger")
	danger.add_child(wild)
	_about = _line()
	var keep := HBoxContainer.new()
	add_child(keep)
	_name = LineEdit.new()
	_name.placeholder_text = Text.get_text("bricks_name")
	_name.size_flags_horizontal = SIZE_EXPAND_FILL
	keep.add_child(_name)
	_keep = _button(keep, "bricks_keep", "Save", _keep_music, "bricks_keep_hint")
	add_child(HSeparator.new())
	_title("bricks_sounds")
	_family = OptionButton.new()
	for family in Library.SOUNDS: _family.add_item(Text.get_text("bricks_" + family))
	_family.item_selected.connect(func(_index: int) -> void: _fill_board())
	add_child(_family)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 70 * EditorInterface.get_editor_scale()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_board = HFlowContainer.new()
	_board.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_board)
	_keep_sound = _button(self, "bricks_keep_sound", "Save", _on_keep_sound, "bricks_keep_sound_hint")
	_status = _line()
	_family.select(2)
	_fill_board()
	_bricks.changed.connect(refresh)
	_bricks.progress.connect(func(what: String) -> void:
		if not what.is_empty(): _say(Text.get_text("bricks_making_" + what), QUIET))
	refresh()


func refresh() -> void:
	var busy: bool = _bricks.is_busy()
	for name in _cards:
		var there: bool = not _bricks.installed(name).is_empty()
		var card: Dictionary = _cards[name]
		card.button.text = Text.get_text("bricks_remove" if there else "bricks_add")
		card.button.icon = _icon("Remove" if there else "Add")
		card.button.disabled = busy
		card.state.visible = there
	for button in [_dice, _keep, _keep_sound]: button.disabled = busy
	_listen.disabled = busy and not _player.playing
	_listen.text = Text.get_text("bricks_stop" if _player.playing and not _music.is_empty() and _player.stream == _music.stream else "bricks_listen")
	_keep.disabled = busy or _music.is_empty()
	_keep_sound.disabled = busy or _sound.is_empty()


# --- Bricks ---------------------------------------------------------------------

func _add_card(name: String) -> void:
	var brick: Dictionary = List.BRICKS[name]
	var scale := EditorInterface.get_editor_scale()
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(290, 118) * scale
	card.add_theme_stylebox_override("panel", EditorInterface.get_base_control().get_theme_stylebox("panel", "Tree"))
	var column := VBoxContainer.new()
	card.add_child(column)
	var top := HBoxContainer.new()
	column.add_child(top)
	var title := Label.new()
	title.text = brick.title[Text.column()]
	title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	top.add_child(title)
	var state := Label.new()
	state.text = Text.get_text("bricks_there")
	state.add_theme_color_override("font_color", GOOD)
	top.add_child(state)
	var about := Label.new()
	about.text = brick.about[Text.column()]
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.size_flags_vertical = SIZE_EXPAND_FILL
	about.custom_minimum_size.x = 270 * scale
	about.add_theme_color_override("font_color", QUIET)
	about.add_theme_font_size_override("font_size", roundi(get_theme_default_font_size() * 0.9))
	column.add_child(about)
	var button := Button.new()
	button.size_flags_horizontal = SIZE_SHRINK_BEGIN
	button.tooltip_text = "\n".join(brick.how)
	button.pressed.connect(_on_brick.bind(name))
	column.add_child(button)
	shelf.get_child(0).add_child(card)
	_cards[name] = {"button": button, "state": state}


func _on_brick(name: String) -> void:
	var removing: bool = not _bricks.installed(name).is_empty()
	_bricks.run("remove_brick" if removing else "add_brick", {"brick": name}, func(result: Dictionary) -> void:
		if _failed(result): return
		var title: String = List.BRICKS[name].title[Text.column()]
		if result.has("kept_as_you_changed_them"): _say(Text.get_text("bricks_kept") % ", ".join(result.kept_as_you_changed_them), QUIET)
		else: _say(Text.get_text("bricks_removed" if removing else "bricks_added") % title, GOOD))
	refresh()


# --- Music ----------------------------------------------------------------------

func _roll() -> void:
	_seed = randi_range(1, 9999)
	_forget_music()
	_compose_and_play()


func _on_listen() -> void:
	if _player.playing and not _music.is_empty() and _player.stream == _music.stream:
		_player.stop()
		refresh()
	elif _music.is_empty(): _compose_and_play()
	else: _play(_music.stream)


func _forget_music() -> void:
	_music = {}
	_player.stop()
	_about.text = ""
	refresh()


func _compose_and_play() -> void:
	var style := "surprise" if _styles.selected <= 0 else str(Styles.STYLES.keys()[_styles.selected - 1])
	var params := {"style": style, "seed": _seed}
	_bricks.run("listen", params, func(result: Dictionary) -> void:
		if _failed(result): return
		_music = {"params": params, "stream": result.stream, "steps": result.stream.get_meta("steps")}
		_about.text = Text.get_text("bricks_about_music") % [List.STYLES[result.style][Text.column()], result.seed, result.tempo]
		_name.text = "%s_%d" % [result.style, result.seed]
		_say("", QUIET)
		_set_layers()
		_play(result.stream))
	refresh()


func _set_layers() -> void:
	if _music.is_empty(): return
	for index in _music.steps.size(): _music.stream.set_sync_stream_volume(index, 0.0 if _danger.value >= _music.steps[index] else -60.0)


func _keep_music() -> void:
	_bricks.run("compose_music", _music.params.merged({"name": _name.text.strip_edges().to_lower().replace(" ", "_")}), func(result: Dictionary) -> void:
		if not _failed(result): _say(Text.get_text("bricks_saved") % result.music, GOOD))
	refresh()


func _play(stream: AudioStream) -> void:
	_player.stream = stream
	_player.play()
	refresh()


# --- Sounds ---------------------------------------------------------------------

func _fill_board() -> void:
	for child in _board.get_children(): child.queue_free()
	for name in Library.SOUNDS.values()[_family.selected]:
		var button := Button.new()
		button.text = List.SOUNDS[name][Text.column()]
		button.tooltip_text = name
		button.pressed.connect(_on_sound.bind(name))
		_board.add_child(button)


func _on_sound(name: String) -> void:
	_sound = name
	# Another variation each time, as in a game.
	_play(Library.stream(name, 1, randi_range(1, 999)) if name in Library.ALWAYS_THE_SAME else preload("res://addons/dcc_mcp_godot/sound_synth.gd").stream(preload("res://addons/dcc_mcp_godot/sound_synth.gd").to_bytes(Library.make(name, randi_range(0, 7))), false))
	_keep_sound.text = Text.get_text("bricks_keep_sound") + " : " + List.SOUNDS[name][Text.column()]


func _on_keep_sound() -> void:
	_bricks.run("make_sounds", {"sounds": [_sound]}, func(result: Dictionary) -> void:
		if not _failed(result): _say(Text.get_text("bricks_saved") % result.files[0], GOOD))
	refresh()


# --- Small helpers --------------------------------------------------------------

func _failed(result: Dictionary) -> bool:
	if result.has("__error__"): _say(str(result.__error__), BAD)
	return result.has("__error__")


func _say(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _title(key: String) -> void:
	var label := Label.new()
	label.text = Text.get_text(key)
	label.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	add_child(label)


func _line() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", QUIET)
	add_child(label)
	return label


func _button(parent: Node, key: String, icon: String, pressed: Callable, hint := "") -> Button:
	var button := Button.new()
	button.text = Text.get_text(key)
	if not hint.is_empty(): button.tooltip_text = Text.get_text(hint)
	button.icon = _icon(icon)
	button.pressed.connect(pressed)
	parent.add_child(button)
	return button


func _icon(name: String) -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon(name, "EditorIcons")
