@tool
extends RefCounted
# The interfaces on many screens: what leaves the screen, cannot be read, or
# cannot be used.

const MENU_SCRIPT := """extends Control

func _ready() -> void:
	var french := Translation.new()
	french.locale = "fr"
	for text in {"Start": "Commencer une nouvelle partie", "Quit": "Quitter", "Settings": "Options", "Under": "Dessous", "Welcome": "Bienvenue"}: french.add_message(text, {"Start": "Commencer une nouvelle partie", "Quit": "Quitter", "Settings": "Options", "Under": "Dessous", "Welcome": "Bienvenue"}[text])
	var english := Translation.new()
	english.locale = "en"
	english.add_message("Start", "Start")
	TranslationServer.add_translation(french)
	TranslationServer.add_translation(english)
	TranslationServer.set_locale("en")
	$Start.grab_focus()
"""

const MENU := """[gd_scene load_steps=3 format=3]

[ext_resource type="Script" path="res://menu.gd" id="1"]

[sub_resource type="StyleBoxFlat" id="s"]
bg_color = Color(0.2, 0.2, 0.2, 1)

[node name="Menu" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
script = ExtResource("1")

[node name="Back" type="ColorRect" parent="."]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
mouse_filter = 2
color = Color(0.1, 0.1, 0.1, 1)

[node name="Start" type="Button" parent="."]
offset_left = 80.0
offset_top = 80.0
offset_right = 200.0
offset_bottom = 120.0
text = "Start"
clip_text = true

[node name="Quit" type="Button" parent="."]
offset_left = 1040.0
offset_top = 80.0
offset_right = 1120.0
offset_bottom = 120.0
text = "Quit"

[node name="Settings" type="Button" parent="."]
offset_left = 80.0
offset_top = 140.0
offset_right = 200.0
offset_bottom = 180.0
focus_mode = 0
text = "Settings"

[node name="Under" type="Button" parent="."]
offset_left = 80.0
offset_top = 200.0
offset_right = 200.0
offset_bottom = 240.0
text = "Under"

[node name="Veil" type="Control" parent="."]
offset_left = 60.0
offset_top = 190.0
offset_right = 220.0
offset_bottom = 250.0

[node name="Cut" type="Label" parent="."]
offset_left = 300.0
offset_top = 80.0
offset_right = 360.0
offset_bottom = 106.0
text = "A title that is far too long"
clip_text = true

[node name="Tiny" type="Label" parent="."]
offset_left = 300.0
offset_top = 140.0
offset_right = 500.0
offset_bottom = 160.0
theme_override_font_sizes/font_size = 7
text = "Tiny words"

[node name="Dim" type="Label" parent="Back"]
offset_left = 300.0
offset_top = 180.0
offset_right = 500.0
offset_bottom = 206.0
theme_override_colors/font_color = Color(0.25, 0.25, 0.25, 1)
text = "Dark on dark"

[node name="Card" type="Panel" parent="."]
offset_left = 300.0
offset_top = 240.0
offset_right = 380.0
offset_bottom = 280.0
theme_override_styles/panel = SubResource("s")

[node name="Wide" type="Label" parent="Card"]
offset_right = 40.0
offset_bottom = 26.0
text = "Wider than card"

[node name="One" type="Label" parent="."]
offset_left = 600.0
offset_top = 80.0
offset_right = 700.0
offset_bottom = 106.0
text = "Welcome"

[node name="Two" type="Label" parent="."]
offset_left = 610.0
offset_top = 84.0
offset_right = 710.0
offset_bottom = 110.0
text = "Score: 12"

[node name="Drawer" type="Button" parent="."]
offset_left = -400.0
offset_top = 80.0
offset_right = -300.0
offset_bottom = 120.0
text = "Drawer"
"""

var t
var lab


func run(test) -> void:
	t = test
	lab = t._studio.lab
	await t.files_ready()
	for file in {"menu.gd": MENU_SCRIPT, "menu.tscn": MENU}: FileAccess.open("res://" + file, FileAccess.WRITE).store_string({"menu.gd": MENU_SCRIPT, "menu.tscn": MENU}[file])
	EditorInterface.get_resource_filesystem().scan()
	await t.files_ready()
	await _check_menu()
	await _check_what_is_new()
	t.done()


# {node: finding} for one check.
func _found(id: String) -> Dictionary:
	var found := {}
	for finding in lab.job.get("findings", []):
		if finding.id == id: found[finding.node] = finding
	return found


func _check_menu() -> void:
	var result: Dictionary = await t.ask("check_interface", {"scene": "res://menu.tscn"}, 60000)
	t.check("the menu is looked at on five screens and in two languages", result.get("screens", []).size() == 5 and result.scenes[0].controls >= 13, result)
	if not result.has("scenes"): return
	var away := _found("off_screen")
	t.check("a button that leaves narrow screens is found", away.keys() == ["Quit"] and "1024×768" in away.Quit.screens and "1920×1080" not in away.Quit.screens, away)
	var cut := _found("text_cut")
	t.check("a text cut on every screen is found", cut.has("Cut") and cut.Cut.screens.size() >= 5, cut)
	t.check("a text cut in one language only is found", cut.has("Start") and cut.Start.screens.all(func(name): return name.ends_with("fr")), cut)
	t.check("a button under something invisible is found", _found("covered").keys() == ["Under"], _found("covered"))
	t.check("words too small to read are found", _found("small_text").has("Tiny") and _found("small_text").size() == 1, _found("small_text"))
	t.check("dark words on a dark ground are found", _found("low_contrast").keys() == ["Back/Dim"], _found("low_contrast"))
	t.check("a text wider than its card is found", _found("text_out").keys() == ["Card/Wide"], _found("text_out"))
	t.check("two texts at the same place are found", _found("text_overlap").keys() == ["Two"], _found("text_overlap"))
	t.check("a button the gamepad cannot reach is found", _found("focus_lost").keys() == ["Settings"] and _found("no_first_focus").is_empty(), _found("focus_lost"))
	t.check("a sketch shows it", Image.load_from_file(result.map) != null if result.has("map") else false, result.get("map"))
	result = await t.ask("check_interface", {"scene": "res://menu.tscn", "sizes": [[800, 600]]}, 60000)
	t.check("the screens can be chosen", result.get("screens", []).size() == 2 and result.screens[1] == "800×600", result.get("screens"))


func _check_what_is_new() -> void:
	t._studio.checkpoints.begin("before")
	await t._studio.checkpoints.finished
	var since: String = t._studio.checkpoints.points.back().id
	FileAccess.open("res://menu.tscn", FileAccess.WRITE).store_string(MENU.replace("offset_right = 700.0\noffset_bottom = 106.0", "offset_right = 700.0\noffset_bottom = 106.0\ntheme_override_font_sizes/font_size = 6"))
	EditorInterface.get_resource_filesystem().scan()
	await t.files_ready()
	var result: Dictionary = await t.ask("check_interface", {"scene": "res://menu.tscn", "since": since}, 60000)
	var fresh: Array = result.get("findings", []).filter(func(finding): return finding.get("new", false))
	t.check("a new problem is told from the old ones", fresh.size() == 1 and fresh[0].node == "One" and fresh[0].check == "small_text" and result.findings.size() > 5, fresh)
