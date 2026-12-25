@tool
extends VBoxContainer
# The Labo tab of Director Studio: starts experiments and tells their results in
# plain words. The experiments themselves are in lab.gd. The report needs room,
# so the panel shows it in place of the activity while this tab is open.

const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const CheckReport = preload("res://addons/dcc_mcp_godot/check_report.gd")

const GOOD := Color("6ed49a")
const WARNING := Color("f0b35b")
const BAD := Color("ff7a7a")
const QUIET := Color("8f98a3")
const LINK := Color("6cb2ff")
const MAX_LINES := 14
const MAX_ROWS := 12

# Gives the checkpoint selected in the panel, or an empty dictionary.
var selected_point := Callable()
var report := RichTextLabel.new()

var _studio
var _lab
var _buttons := {}
var _cancel: Button
var _go_back: Button
var _guard: CheckBox
var _next_refresh_ms := 0
var _shown := []


func setup(studio) -> void:
	_studio = studio
	_lab = studio.lab


func _ready() -> void:
	for item in [["play", "Play"], ["find_cause", "Search"], ["compare", "HSplitContainer"]]:
		var button := _button("lab_button_" + item[0], item[1], _start.bind(item[0]))
		button.tooltip_text = Text.get_text("lab_hint_" + item[0])
		_buttons[item[0]] = button
		add_child(button)
	_cancel = _button("cancel", "Stop", func() -> void: _lab.cancel())
	add_child(_cancel)
	_guard = CheckBox.new()
	_guard.text = Text.get_text("lab_guard")
	_guard.tooltip_text = Text.get_text("lab_guard_hint")
	_guard.toggled.connect(func(on: bool) -> void: _lab.set_guard(on))
	add_child(_guard)
	_guard.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_guard.clip_text = true
	report.scroll_following = false
	report.selection_enabled = true
	report.context_menu_enabled = true
	report.meta_clicked.connect(_open)
	_go_back = _button("lab_go_back", "UndoRedo", func() -> void:
		var point := _last_good()
		if not point.is_empty(): _studio.prepare_restore(point))
	add_child(_go_back)
	_lab.changed.connect(refresh)
	refresh()


func _button(key: String, icon: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text = Text.get_text(key)
	button.icon = EditorInterface.get_base_control().get_theme_icon(icon, "EditorIcons")
	button.pressed.connect(pressed)
	return button


func _process(_delta: float) -> void:
	if not _lab.is_busy() or not report.is_visible_in_tree() or Time.get_ticks_msec() < _next_refresh_ms: return
	_next_refresh_ms = Time.get_ticks_msec() + 500
	_write_report()


func _start(kind: String) -> void:
	var params: Dictionary = _lab.failing_params.duplicate() if kind == "find_cause" else {}
	if kind == "compare" and selected_point.is_valid():
		var point: Dictionary = selected_point.call()
		if not point.is_empty(): params.checkpoint = point.id
	var started: Dictionary = _lab.start(kind, params, true)
	if started.has("error"): show_error(started.error)


func show_error(text: String) -> void:
	report.clear()
	_line(text, WARNING)
	_shown = []


func refresh() -> void:
	var busy: bool = _lab.is_busy()
	var no_scene := str(ProjectSettings.get_setting("application/run/main_scene", "")).is_empty()
	var no_point: bool = _studio.checkpoints.points.is_empty()
	for kind in _buttons:
		var button: Button = _buttons[kind]
		button.disabled = (busy and _lab.job.kind != "guard") or no_scene or (no_point and kind != "play")
		var key: String = "lab_no_scene" if no_scene else ("lab_no_point" if no_point and kind != "play" else "lab_hint_" + kind)
		button.tooltip_text = Text.get_text(key)
	_cancel.visible = busy
	_guard.set_pressed_no_signal(_lab.guard_enabled)
	_go_back.visible = not busy and not _last_good().is_empty()
	_write_report()


func _last_good() -> Dictionary:
	return _find_point(_lab.job.get("result", {}).get("last_good", {}))


func _find_point(described: Dictionary) -> Dictionary:
	for point in _studio.checkpoints.points:
		if point.id == described.get("id"): return point
	return {}


# --- Report ---------------------------------------------------------------------

func _write_report() -> void:
	var job: Dictionary = _lab.job
	# Writing the same report again would lose the selection and the scroll.
	var key := [job.get("id"), job.get("status"), job.get("step"), job.get("games"), _lab.guard.status]
	if key == _shown: return
	_shown = key
	report.clear()
	if job.is_empty():
		_line(Text.get_text("lab_empty"), QUIET)
		return
	if job.kind == "guard": _line(Text.get_text("lab_by_guard"), QUIET)
	match job.status:
		"running":
			_line(Text.get_text("lab_step_" + job.step), LINK)
			_line(Text.get_text("lab_games") % job.games, QUIET)
		"cancelled": _line(Text.get_text("lab_cancelled"), QUIET)
		"failed": _line(Text.get_text("lab_problem") % job.result.problem, WARNING)
		"done":
			if job.kind in _lab.Checkup.KINDS or job.result.verdict == "findings": CheckReport.write(self, job)
			else: _write_result(job.result)
	if job.status == "done":
		_line("")
		_line(Text.get_text("lab_cost") % [job.games, (job.ended_ms - job.started_ms) / 1000.0], QUIET)
		if job.result.has("moved"): _line(Text.get_text("lab_moved"), WARNING)


func _write_result(result: Dictionary) -> void:
	match result.verdict:
		"passed":
			_line(Text.get_text("lab_passed") % [result.of, result.seconds_played], GOOD)
		"failed":
			_line(Text.get_text("lab_failed") % [result.of - result.passed, result.of], BAD)
			for failure in result.failures: _write_failure(failure)
			_write_inputs(result.get("smallest_inputs"))
		"found": _write_cause(result)
		"not_failing": _line(Text.get_text("lab_not_failing"), GOOD)
		"always_failing", "unknown_origin", "unstable":
			_line(Text.get_text("lab_" + result.verdict), WARNING)
			_write_failure(result.failure)
			_write_inputs(result.get("inputs"))
		"same": _line(Text.get_text("lab_same") % _name_of(result.compared_with), GOOD)
		"different": _write_differences(result)
		"ranked": _write_ranking(result)


func _write_failure(failure: Dictionary) -> void:
	_line("")
	match failure.kind:
		"expect": _line(Text.get_text("lab_rule") % [failure.message, str(failure.found)])
		"quit", "crash", "frozen": _line(Text.get_text("lab_" + failure.kind), BAD)
		_: _line(failure.message, BAD)
	if not str(failure.get("file", "")).is_empty(): _link(failure.file, int(failure.get("line", 0)))
	_line(Text.get_text("lab_after") % failure.time, QUIET)


func _write_inputs(inputs) -> void:
	if not inputs is Array: return
	_line("")
	if inputs.is_empty():
		_line(Text.get_text("lab_no_input"), QUIET)
		return
	_line(Text.get_text("lab_inputs"), QUIET)
	for event in inputs.slice(0, MAX_ROWS): _line("    %.2f s  %s" % [event.frame / float(_lab.Runner.FPS), _input_text(event)])
	if inputs.size() > MAX_ROWS: _line("    …", QUIET)


static func _input_text(event: Dictionary) -> String:
	var params: Dictionary = event.params
	var what: String
	match event.type:
		"key": what = OS.get_keycode_string(int(params.get("keycode", params.get("physical_keycode", 0))))
		"action": what = str(params.get("action", ""))
		_: what = "%s %s" % [Text.get_text("lab_mouse"), str(params.get("position", ""))]
	return what if bool(params.get("pressed", true)) else Text.get_text("lab_release") % what


func _write_cause(result: Dictionary) -> void:
	_line(Text.get_text("lab_found"), BAD)
	for change in result.broken_by:
		_line("")
		_link(change.file, int(change.get("line", 0)))
		if change.has("section"): _line("    " + change.section, QUIET)
		if change.has("change"):
			_line("    " + Text.get_text("lab_file_" + change.change), WARNING)
			continue
		_code("−", change.removed, BAD)
		_code("+", change.added, GOOD)
	_line("")
	_line(Text.get_text("lab_confirmed" if result.confirmed else "lab_unconfirmed"), GOOD if result.confirmed else WARNING)
	if result.innocent_changes > 0: _line(Text.get_text("lab_innocent") % result.innocent_changes, QUIET)
	_line(Text.get_text("lab_between") % [_name_of(result.last_good), _name_of(result.first_bad)], QUIET)
	for action in result.first_bad.get("actions", []).slice(-MAX_ROWS): _line("    %s · %s" % [Text.action(action[0], false), action[1]], QUIET)
	_write_failure(result.failure)
	_write_inputs(result.inputs)


func _name_of(described: Dictionary) -> String:
	var point := _find_point(described)
	return described.label if point.is_empty() else "%s · %s" % [_studio.time_of(point), point.label]


func _code(sign: String, text: String, color: Color) -> void:
	if text.is_empty(): return
	var lines := text.split("\n")
	for line in lines.slice(0, MAX_LINES): _line("  %s %s" % [sign, line.replace("\t", "    ")], color, true)
	if lines.size() > MAX_LINES: _line("    …", QUIET)


func _write_differences(result: Dictionary) -> void:
	_line(Text.get_text("lab_different") % _name_of(result.compared_with))
	for section in [["different_from_the_start", "lab_at_start"], ["consequences", "lab_later"]]:
		var items: Array = result[section[0]]
		if items.is_empty(): continue
		_line("")
		_line(Text.get_text(section[1]), LINK)
		for item in items.slice(0, MAX_ROWS):
			var name: String = item.node if item.property.is_empty() else "%s.%s" % [item.node, item.property]
			_line("  %6.2f s  %s : %s → %s" % [item.time, name, _value(item.before), _value(item.after)])
		if items.size() > MAX_ROWS: _line("  " + Text.get_text("restore_more") % (items.size() - MAX_ROWS), QUIET)
	for side in ["errors_before", "errors_after"]:
		if not result.has(side): continue
		_line("")
		_line(Text.get_text("lab_" + side), WARNING)
		for error in result[side].slice(0, 3): _line("  " + error.message, WARNING)


static func _value(value) -> String:
	return "∅" if value == null else str(value).left(60)


func _write_ranking(result: Dictionary) -> void:
	_line(Text.get_text("lab_best") % result.best, GOOD)
	_line("")
	for index in mini(result.ranking.size(), MAX_ROWS):
		var item: Dictionary = result.ranking[index]
		var measures := []
		for name in item.get("measures", {}): measures.append("%s %s" % [name, item.measures[name]])
		_line("  %d.  %s   %d/%d   %s" % [index + 1, item.variant, item.passed, item.of, "  ".join(measures)], Color.WHITE if item.passed == item.of else BAD)


# Names and code come from the project: never read them as formatting.
func _line(text: String, color := Color.TRANSPARENT, code := false) -> void:
	if color.a > 0: report.push_color(color)
	if code: report.push_font(EditorInterface.get_base_control().get_theme_font("source", "EditorFonts"))
	report.add_text(text)
	if code: report.pop()
	if color.a > 0: report.pop()
	report.newline()


func _link(file: String, line: int, node := "") -> void:
	report.push_meta([file, line, node])
	report.push_color(LINK)
	report.add_text(file.trim_prefix("res://") + (":%d" % line if line > 0 else "") + (" › " + node if not node.is_empty() and node != "." else ""))
	report.pop()
	report.pop()
	report.newline()


func _open(meta) -> void:
	if not meta is Array or not ResourceLoader.exists(meta[0]): return
	if meta[0].get_extension() in ["tscn", "scn"]:
		EditorInterface.open_scene_from_path(meta[0])
		var root := EditorInterface.get_edited_scene_root()
		var node: Node = root.get_node_or_null(meta[2]) if root != null and meta.size() > 2 and not str(meta[2]).is_empty() else null
		if node == null: return
		EditorInterface.get_selection().clear()
		EditorInterface.get_selection().add_node(node)
		EditorInterface.edit_node(node)
		return
	var resource := load(meta[0])
	if resource is Script: EditorInterface.edit_script(resource, maxi(1, meta[1]))
	else: EditorInterface.edit_resource(resource)
