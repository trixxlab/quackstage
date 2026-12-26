@tool
extends MarginContainer
# The Director Studio panel. It only shows the state of studio.gd and passes
# clicks to it; every decision is made there.

const Studio = preload("res://addons/dcc_mcp_godot/studio.gd")
const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const LabPanel = preload("res://addons/dcc_mcp_godot/lab_panel.gd")
const CheckPanel = preload("res://addons/dcc_mcp_godot/check_panel.gd")
const BrickPanel = preload("res://addons/dcc_mcp_godot/brick_panel.gd")

const LEVEL_COLORS := {
	"read": Color("8f98a3"),
	"game": Color("6cb2ff"),
	"write": Color("f0b35b"),
	"risky": Color("ff7a7a"),
}
const GOOD := Color("6ed49a")
const WARNING := Color("f0b35b")
const BAD := Color("ff7a7a")
const MAX_LISTED_FILES := 200

var connected := false: set = _set_connected

var _studio
var _scale := 1.0
var _rows := {}
var _shown_key := -1
var _dot: Label
var _state: Label
var _mode: OptionButton
var _hide_reads: CheckBox
var _stop: Button
var _cards: VBoxContainer
var _cards_scroll: ScrollContainer
var _countdowns := {}
var _next_countdown_ms := 0
var _feed: Tree
var _feed_empty: Label
var _history := ItemList.new()
var _side: TabContainer
var _points: Tree
var _points_empty: Label
var _auto: CheckBox
var _create: Button
var _restore: Button
var _notice: Label
var _detail: TextEdit
var _lab: LabPanel
var _checks: CheckPanel
var _bricks: BrickPanel
var _dialog: ConfirmationDialog
var _dialog_text: Label
var _dialog_files: ItemList
var _dialog_point := {}


func setup(studio) -> void:
	_studio = studio


func _ready() -> void:
	# The texts are already in the editor's language, and names in the project
	# must not be translated.
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_scale = EditorInterface.get_editor_scale()
	custom_minimum_size = Vector2(0, 250) * _scale
	for side in ["left", "right", "top", "bottom"]: add_theme_constant_override("margin_" + side, roundi(6 * _scale))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", roundi(6 * _scale))
	add_child(column)
	column.add_child(_build_header())
	_cards_scroll = ScrollContainer.new()
	_cards_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_cards = VBoxContainer.new()
	_cards.size_flags_horizontal = SIZE_EXPAND_FILL
	# Wrapped text only knows its height once it knows its width.
	_cards.minimum_size_changed.connect(func() -> void: _fit_cards.call_deferred())
	_cards_scroll.add_child(_cards)
	column.add_child(_cards_scroll)
	var split := HSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	split.add_child(_build_feed())
	split.add_child(_build_side())
	column.add_child(split)
	_build_dialog()
	_studio.changed.connect(_refresh)
	_studio.entry_changed.connect(_show_entry)
	_studio.checkpoints_changed.connect(_refresh_points)
	_studio.restore_prepared.connect(_ask_restore)
	_studio.notice.connect(_show_notice)
	_studio.lab.broken.connect(func() -> void: _side.current_tab = 2)
	for entry in _studio.entries: _show_entry(entry)
	_refresh()
	_refresh_points()


func _process(_delta: float) -> void:
	if _countdowns.is_empty() or Time.get_ticks_msec() < _next_countdown_ms: return
	_next_countdown_ms = Time.get_ticks_msec() + 250
	for label in _countdowns: label.text = _time_left(_countdowns[label])


func _set_connected(value: bool) -> void:
	if connected == value: return
	connected = value
	if is_node_ready(): _refresh()


# --- Header ---------------------------------------------------------------------

func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(8 * _scale))
	_dot = Label.new()
	_dot.text = "●"
	_dot.add_theme_font_size_override("font_size", roundi(20 * _scale))
	row.add_child(_dot)
	_state = Label.new()
	row.add_child(_state)
	var gap := Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(gap)
	_hide_reads = CheckBox.new()
	_hide_reads.text = Text.get_text("hide_reads")
	_hide_reads.toggled.connect(func(_on: bool) -> void: _rebuild_feed())
	row.add_child(_hide_reads)
	var label := Label.new()
	label.text = Text.get_text("mode")
	row.add_child(label)
	_mode = OptionButton.new()
	for mode in Studio.MODES: _mode.add_item(Text.get_text("mode_" + mode))
	_mode.tooltip_text = Text.get_text("mode_forced" if _studio.mode_forced else "mode_hint")
	_mode.disabled = _studio.mode_forced
	_mode.item_selected.connect(func(index: int) -> void: _studio.set_mode(Studio.MODES[index]))
	row.add_child(_mode)
	_stop = Button.new()
	_stop.pressed.connect(func() -> void: _studio.resume() if _studio.stopped else _studio.stop())
	row.add_child(_stop)
	return row


func _refresh() -> void:
	var pending: Array = _studio.waiting.filter(func(entry): return entry.status == "waiting")
	var state := "ready"
	var color := GOOD
	if _studio.stopped:
		state = "stopped"
		color = BAD
	elif not pending.is_empty():
		state = "waiting"
		color = WARNING
	elif not connected:
		state = "offline"
		color = LEVEL_COLORS.read
	_dot.add_theme_color_override("font_color", color)
	_state.text = Text.get_text("state_" + state)
	_mode.select(Studio.MODES.find(_studio.mode))
	_stop.text = Text.get_text("resume" if _studio.stopped else "stop")
	_stop.tooltip_text = "" if _studio.stopped else Text.get_text("stop_hint")
	_stop.icon = _icon("Play" if _studio.stopped else "Stop")
	_stop.add_theme_color_override("font_color", GOOD if _studio.stopped else BAD)
	_auto.disabled = _studio.guarded
	_auto.set_pressed_no_signal(_studio.checkpoints_enabled)
	_rebuild_cards()


func _icon(name: String) -> Texture2D:
	return EditorInterface.get_base_control().get_theme_icon(name, "EditorIcons")


# --- Approvals ------------------------------------------------------------------

func _rebuild_cards() -> void:
	_countdowns.clear()
	for card in _cards.get_children():
		_cards.remove_child(card)
		card.queue_free()
	for entry in _studio.waiting: _cards.add_child(_build_card(entry))
	_cards_scroll.visible = not _studio.waiting.is_empty()
	_fit_cards()


func _build_card(entry: Dictionary) -> Control:
	var late: bool = entry.status == "expired"
	var card := PanelContainer.new()
	var style := StyleBoxFlat.new()
	var color: Color = LEVEL_COLORS[entry.level]
	style.bg_color = Color(color, 0.12)
	style.border_color = color
	style.border_width_left = roundi(4 * _scale)
	style.set_content_margin_all(8 * _scale)
	card.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	card.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(words)
	var title := Label.new()
	title.text = entry.action if entry.target.is_empty() else "%s  ·  %s" % [entry.action, entry.target]
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text = title.text
	title.mouse_filter = MOUSE_FILTER_PASS
	title.add_theme_font_override("font", EditorInterface.get_base_control().get_theme_font("bold", "EditorFonts"))
	words.add_child(title)
	var why := Label.new()
	why.text = "%s  (%s)" % [Text.get_text("reason_" + entry.reason), entry.name]
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(why)
	var clock := Label.new()
	clock.text = _time_left(entry)
	clock.add_theme_color_override("font_color", LEVEL_COLORS.read)
	words.add_child(clock)
	if not late: _countdowns[clock] = entry
	var details := TextEdit.new()
	details.text = _studio.full_request(entry)
	details.editable = false
	details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	details.custom_minimum_size.y = 120 * _scale
	# Code has to be read before it is allowed, so it is never folded away.
	details.visible = entry.reason == "code"
	column.add_child(details)
	var toggle := Button.new()
	toggle.text = Text.get_text("details")
	toggle.toggle_mode = true
	toggle.button_pressed = details.visible
	toggle.size_flags_vertical = SIZE_SHRINK_CENTER
	toggle.toggled.connect(func(on: bool) -> void:
		details.visible = on)
	row.add_child(toggle)
	row.add_child(_card_button("dismiss" if late else "refuse", BAD, _studio.refuse.bind(entry)))
	if not late and Studio.can_always_allow(entry):
		var always := _card_button("allow_always", LEVEL_COLORS.game, _studio.allow.bind(entry, true))
		always.tooltip_text = Text.get_text("allow_always_hint")
		row.add_child(always)
	row.add_child(_card_button("allow_next" if late else "allow", GOOD, _studio.allow.bind(entry)))
	return card


# Long code scrolls inside its card and never pushes the buttons away.
func _fit_cards() -> void:
	_cards_scroll.custom_minimum_size.y = minf(_cards.get_combined_minimum_size().y, 260 * _scale)


func _card_button(key: String, color: Color, pressed: Callable) -> Button:
	var button := Button.new()
	button.name = key
	button.text = Text.get_text(key)
	button.size_flags_vertical = SIZE_SHRINK_CENTER
	button.add_theme_color_override("font_color", color)
	button.pressed.connect(pressed)
	return button


func _time_left(entry: Dictionary) -> String:
	if entry.status == "expired": return Text.get_text("too_late")
	return Text.get_text("seconds_left") % maxi(0, ceili((int(entry.deadline_ms) - Time.get_ticks_msec()) / 1000.0))


# --- Activity -------------------------------------------------------------------

func _build_feed() -> Control:
	var box := MarginContainer.new()
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = 2.2
	_feed = Tree.new()
	_feed.columns = 5
	_feed.hide_root = true
	_feed.column_titles_visible = true
	_feed.select_mode = Tree.SELECT_ROW
	_feed.custom_minimum_size = Vector2(420, 120) * _scale
	var titles := ["time", "action", "target", "change", "result"]
	var widths := [82, 210, 200, 170, 150]
	for index in 5:
		_feed.set_column_title(index, Text.get_text("column_" + titles[index]))
		_feed.set_column_title_alignment(index, HORIZONTAL_ALIGNMENT_LEFT)
		_feed.set_column_custom_minimum_width(index, roundi(widths[index] * _scale))
		_feed.set_column_expand(index, index in [1, 2, 3])
		_feed.set_column_clip_content(index, true)
	_feed.create_item()
	_feed.item_selected.connect(_on_row_selected)
	box.add_child(_feed)
	_feed_empty = Label.new()
	_feed_empty.text = Text.get_text("feed_empty")
	_feed_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feed_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_feed_empty.mouse_filter = MOUSE_FILTER_IGNORE
	_feed_empty.add_theme_color_override("font_color", LEVEL_COLORS.read)
	box.add_child(_feed_empty)
	_lab = LabPanel.new()
	_lab.name = "Labo"
	_lab.setup(_studio)
	_lab.selected_point = _selected_point
	_lab.report.hide()
	box.add_child(_lab.report)
	_checks = CheckPanel.new()
	_checks.name = "Checks"
	_checks.setup(_studio, _lab)
	_bricks = BrickPanel.new()
	_bricks.name = "Bricks"
	_bricks.setup(_studio)
	box.add_child(_bricks.shelf)
	return box


# The report of the Labo, or the shelf of bricks, takes the place of the activity.
func _on_tab_changed(_index: int) -> void:
	var tab := _side.get_current_tab_control()
	_lab.report.visible = tab in [_lab, _checks]
	_bricks.shelf.visible = tab == _bricks
	_feed.visible = not _lab.report.visible and not _bricks.shelf.visible
	_feed_empty.visible = _feed.visible and _rows.is_empty()


func _rebuild_feed() -> void:
	_feed.clear()
	_feed.create_item()
	_rows.clear()
	for entry in _studio.entries: _show_entry(entry)
	_feed_empty.visible = _feed.visible and _rows.is_empty()


func _show_entry(entry: Dictionary) -> void:
	if entry.level == "read" and _hide_reads.button_pressed and entry.status != "error": return
	var row: TreeItem = _rows.get(entry.key)
	if row == null:
		row = _feed.create_item(_feed.get_root(), 0)
		_rows[entry.key] = row
		row.set_metadata(0, entry)
		_feed_empty.hide()
		if _rows.size() > Studio.MAX_ENTRIES:
			var oldest := _feed.get_root().get_child(-1)
			_rows.erase(oldest.get_metadata(0).key)
			oldest.free()
	var color: Color = LEVEL_COLORS[entry.level]
	row.set_text(0, entry.time)
	row.set_custom_color(0, LEVEL_COLORS.read)
	row.set_text(1, "●  " + entry.action)
	row.set_custom_color(1, color)
	row.set_tooltip_text(1, entry.name)
	var target: String = entry.name if entry.target.is_empty() else entry.target
	row.set_text(2, target)
	row.set_tooltip_text(2, target)
	var change: String = entry.after
	if not entry.before.is_empty(): change = "%s → %s" % [entry.before, entry.after]
	row.set_text(3, change)
	row.set_tooltip_text(3, change)
	var result := Text.get_text("result_" + entry.status)
	if entry.duration_ms >= 0: result += "  %s" % _duration(entry.duration_ms)
	row.set_text(4, result)
	row.set_tooltip_text(4, entry.error if not entry.error.is_empty() else result)
	row.set_custom_color(4, {"ok": GOOD, "error": BAD, "refused": BAD, "expired": WARNING, "waiting": WARNING, "lost": WARNING}.get(entry.status, LEVEL_COLORS.read))
	if entry.key == _shown_key: _show_detail(entry)


static func _duration(milliseconds: int) -> String:
	return "%d ms" % milliseconds if milliseconds < 1000 else "%.1f s" % (milliseconds / 1000.0)


func _on_row_selected() -> void:
	var row := _feed.get_selected()
	if row == null: return
	var entry: Dictionary = row.get_metadata(0)
	_shown_key = entry.key
	_show_detail(entry)
	_side.current_tab = 1


func _show_detail(entry: Dictionary) -> void:
	var parts: Array[String] = ["%s — %s" % [entry.action, entry.name]]
	var request: String = entry.get("request", "")
	if request.is_empty() and entry.has("message"): request = _studio.full_request(entry)
	parts.append("%s\n%s" % [Text.get_text("detail_request"), request])
	if entry.has("answer"): parts.append("%s\n%s" % [Text.get_text("detail_answer"), entry.answer])
	_detail.text = "\n\n".join(parts)


# --- Checkpoints ----------------------------------------------------------------

func _build_side() -> Control:
	_side = TabContainer.new()
	_side.size_flags_horizontal = SIZE_EXPAND_FILL
	_side.custom_minimum_size.x = 340 * _scale
	var page := VBoxContainer.new()
	page.name = "Checkpoints"
	_side.add_child(page)
	_auto = CheckBox.new()
	_auto.text = Text.get_text("checkpoint_auto")
	_auto.tooltip_text = Text.get_text("checkpoint_auto_hint")
	_auto.toggled.connect(func(on: bool) -> void: _studio.set_checkpoints_enabled(on))
	page.add_child(_auto)
	var box := MarginContainer.new()
	box.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(box)
	_points = Tree.new()
	_points.columns = 3
	_points.hide_root = true
	_points.select_mode = Tree.SELECT_ROW
	_points.set_column_expand(0, false)
	_points.set_column_custom_minimum_width(0, roundi(82 * _scale))
	_points.set_column_expand(2, false)
	_points.set_column_custom_minimum_width(2, roundi(76 * _scale))
	_points.set_column_clip_content(1, true)
	_points.item_selected.connect(_update_point_buttons)
	_points.item_activated.connect(_on_restore_pressed)
	box.add_child(_points)
	_points_empty = Label.new()
	_points_empty.text = Text.get_text("checkpoint_empty")
	_points_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_points_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_points_empty.mouse_filter = MOUSE_FILTER_IGNORE
	_points_empty.add_theme_color_override("font_color", LEVEL_COLORS.read)
	box.add_child(_points_empty)
	_notice = Label.new()
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.hide()
	page.add_child(_notice)
	var buttons := HBoxContainer.new()
	page.add_child(buttons)
	_create = Button.new()
	_create.text = Text.get_text("checkpoint_create")
	_create.icon = _icon("Save")
	_create.pressed.connect(func() -> void: _studio.save_checkpoint())
	buttons.add_child(_create)
	_restore = Button.new()
	_restore.text = Text.get_text("checkpoint_restore")
	_restore.icon = _icon("UndoRedo")
	_restore.pressed.connect(_on_restore_pressed)
	buttons.add_child(_restore)
	_detail = TextEdit.new()
	_detail.name = "Detail"
	_detail.editable = false
	_detail.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_detail.placeholder_text = Text.get_text("detail_empty")
	_side.add_child(_detail)
	_side.add_child(_lab)
	_side.add_child(_checks)
	_side.add_child(_bricks)
	var page_history := VBoxContainer.new()
	var hint := Label.new()
	hint.text = Text.get_text("history_hint")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_history.add_child(hint)
	_history.size_flags_vertical = SIZE_EXPAND_FILL
	page_history.add_child(_history)
	_side.add_child(page_history)
	_side.set_tab_title(5, Text.get_text("history"))
	_studio.receipt.history_changed.connect(_refresh_history)
	_refresh_history()
	_side.tab_changed.connect(_on_tab_changed)
	_side.set_tab_title(0, Text.get_text("checkpoints"))
	_side.set_tab_title(1, Text.get_text("details"))
	_side.set_tab_title(2, Text.get_text("lab"))
	_side.set_tab_title(3, Text.get_text("checks"))
	_side.set_tab_title(4, Text.get_text("bricks"))
	return _side


func _refresh_history() -> void:
	_history.clear()
	var items: Array = _studio.receipt.history.duplicate()
	items.reverse()
	for item in items:
		var title: String = Text.get_text("history_blocked" if item.blocked else "history_pass")
		var detail: String = Text.get_text("history_row") % [item.at, int(item.get("games", 0)), int(item.get("pictures", 0))]
		var index := _history.add_item(title + "\n" + detail)
		_history.set_item_custom_fg_color(index, WARNING if item.blocked else GOOD)


func _refresh_points() -> void:
	var selected := _selected_point()
	_points.clear()
	var root := _points.create_item()
	for point in _studio.checkpoints.points:
		var row := _points.create_item(root, 0)
		row.set_metadata(0, point)
		row.set_text(0, Studio.time_of(point))
		row.set_custom_color(0, LEVEL_COLORS.read)
		row.set_text(1, point.label)
		var tip: String = "%s %s\n%s" % [Time.get_date_string_from_unix_time(int(point.time)), Studio.time_of(point), Text.get_text("checkpoint_files") % int(point.files)]
		if int(point.uncovered) > 0: tip += "\n" + Text.get_text("checkpoint_uncovered") % int(point.uncovered)
		row.set_tooltip_text(1, "%s\n%s" % [point.label, tip])
		if int(point.changed) > 0: row.set_text(2, "± %d" % int(point.changed))
		row.set_tooltip_text(2, tip)
		row.set_custom_color(2, LEVEL_COLORS.write)
		if not selected.is_empty() and selected.id == point.id: row.select(0)
	_points_empty.visible = _studio.checkpoints.points.is_empty()
	_lab.refresh()
	if _studio.checkpoints.busy: _show_notice(Text.get_text("checkpoint_busy"), false)
	elif _notice.text == Text.get_text("checkpoint_busy"): _notice.hide()
	_update_point_buttons()


func _selected_point() -> Dictionary:
	var row := _points.get_selected()
	return row.get_metadata(0) if row != null else {}


func _update_point_buttons() -> void:
	_create.disabled = _studio.checkpoints.busy
	_restore.disabled = _selected_point().is_empty() or _studio.is_restoring()


func _show_notice(text: String, is_error: bool) -> void:
	_notice.text = text
	_notice.add_theme_color_override("font_color", BAD if is_error else LEVEL_COLORS.read)
	_notice.show()


func _on_restore_pressed() -> void:
	var point := _selected_point()
	if not point.is_empty(): _studio.prepare_restore(point)


func _build_dialog() -> void:
	_dialog = ConfirmationDialog.new()
	_dialog.min_size = Vector2i(Vector2(560, 380) * _scale)
	var column := VBoxContainer.new()
	_dialog_text = Label.new()
	_dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_text.custom_minimum_size.x = 520 * _scale
	column.add_child(_dialog_text)
	_dialog_files = ItemList.new()
	_dialog_files.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(_dialog_files)
	_dialog.add_child(column)
	_dialog.ok_button_text = Text.get_text("restore_confirm")
	_dialog.cancel_button_text = Text.get_text("cancel")
	_dialog.confirmed.connect(func() -> void: _studio.confirm_restore(_dialog_point))
	add_child(_dialog)


func _ask_restore(point: Dictionary, plan: Dictionary) -> void:
	_refresh_points()
	_side.current_tab = 0
	if plan.write.is_empty() and plan.remove.is_empty() and plan.uncovered.is_empty():
		_show_notice(Text.get_text("restore_nothing"), false)
		return
	_dialog_point = point
	_dialog.title = Text.get_text("restore_title") % Studio.time_of(point)
	_dialog_text.text = "%s\n%s" % [point.label, Text.get_text("restore_intro")]
	_dialog_files.clear()
	for section in [["write", "restore_rewrite", GOOD], ["remove", "restore_remove", WARNING], ["uncovered", "restore_uncovered", BAD]]:
		var paths: Array = plan[section[0]]
		if paths.is_empty(): continue
		var heading := _dialog_files.add_item(Text.get_text(section[1]) % paths.size(), null, false)
		_dialog_files.set_item_custom_fg_color(heading, section[2])
		for path in paths.slice(0, MAX_LISTED_FILES): _dialog_files.add_item("    " + path, null, false)
		if paths.size() > MAX_LISTED_FILES: _dialog_files.add_item("    " + Text.get_text("restore_more") % (paths.size() - MAX_LISTED_FILES), null, false)
	_dialog.popup_centered()
