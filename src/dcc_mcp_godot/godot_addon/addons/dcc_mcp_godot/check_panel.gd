@tool
extends VBoxContainer
# The Checks tab of Director Studio: one button for each question. The answers
# are written in the report of the Labo, which both tabs share.

const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const Repair = preload("res://addons/dcc_mcp_godot/check_repair.gd")

const QUESTIONS := [
	["code", "Script", "project", {"areas": ["code"]}],
	["models", "MeshInstance3D", "project", {"areas": ["models", "animations"]}],
	["world", "NavigationRegion3D", "world", {}],
	["interface", "Control", "interface", {}],
	["release", "ExportSprite2D", "project", {"areas": ["release"]}],
]

var _lab
var _show_error := Callable()
var _buttons: Array[Button] = []
var _mend: Button
var _keep: Button
var _window: Button
var _cancel: Button
var _dialog: EditorFileDialog


func setup(studio, lab_panel) -> void:
	_lab = studio.lab
	_show_error = lab_panel.show_error


func _ready() -> void:
	for item in QUESTIONS: _buttons.append(_button("check_button_" + item[0], item[1], _start.bind(item[2], item[3]), "check_hint_" + item[0]))
	_mend = _button("check_button_repair", "Tools", _choose_model, "check_hint_repair")
	_keep = _button("check_button_keep", "Save", _keep_model, "check_hint_keep")
	_window = _button("check_button_window", "Window", _start.bind("interface", {"window": true}), "check_hint_window")
	_cancel = _button("cancel", "Stop", func() -> void: _lab.cancel())
	_lab.changed.connect(refresh)
	refresh()


func _button(key: String, icon: String, pressed: Callable, hint := "") -> Button:
	var button := Button.new()
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text = Text.get_text(key)
	if not hint.is_empty(): button.tooltip_text = Text.get_text(hint)
	button.icon = EditorInterface.get_base_control().get_theme_icon(icon, "EditorIcons")
	button.pressed.connect(pressed)
	add_child(button)
	return button


func refresh() -> void:
	var busy: bool = _lab.is_busy() and _lab.job.kind != "guard"
	for button in _buttons + [_mend]: button.disabled = busy
	_cancel.visible = busy
	var result: Dictionary = _lab.job.get("result", {}) if _lab.job.get("status") == "done" else {}
	_keep.visible = result.get("verdict") == "repaired" and not result.has("saved")
	_window.visible = _lab.job.get("kind") == "interface" and result.get("empty", false) and not _lab.job.params.get("window", false)


func _start(kind: String, params: Dictionary) -> void:
	params = params.duplicate()
	if kind == "world" and _open_level() != "": params.scene = _open_level()
	var started: Dictionary = _lab.start(kind, params, true)
	if started.has("error"): _show_error.call(started.error)


# The scene being edited, when somebody can walk in it.
static func _open_level() -> String:
	var root := EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path.is_empty(): return ""
	return root.scene_file_path if root != null and not (root.find_children("*", "CharacterBody3D") + root.find_children("*", "CharacterBody2D")).is_empty() else ""


# --- Models ---------------------------------------------------------------------

func _choose_model() -> void:
	for path in EditorInterface.get_selected_paths():
		if path.get_extension().to_lower() in Repair.KINDS:
			_start("repair", {"path": path})
			return
	if _dialog == null:
		_dialog = EditorFileDialog.new()
		_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_dialog.add_filter(", ".join(Repair.KINDS.map(func(kind): return "*." + kind)), Text.get_text("check_model_files"))
		_dialog.file_selected.connect(func(path: String) -> void: _start("repair", {"path": path}))
		add_child(_dialog)
	_dialog.popup_file_dialog()


# Next to the original, which stays as it is.
func _keep_model() -> void:
	var base: String = _lab.job.result.path.get_basename() + "_repaired"
	var path := base + ".glb"
	var number := 2
	while FileAccess.file_exists(path):
		path = "%s_%d.glb" % [base, number]
		number += 1
	_start("repair", {"job": _lab.job.id, "save_as": path})
