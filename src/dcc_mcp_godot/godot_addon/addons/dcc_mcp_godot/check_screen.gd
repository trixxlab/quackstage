extends "res://addons/dcc_mcp_godot/lab_player.gd"
# Looks at one interface on many screens: plays up to it, freezes the game, then
# gives the window each size and each language and reads where everything is.
# Nothing is drawn: positions, fonts and colours are known without a picture.

const MODAL_SHARE := 0.5
const CONTRAST := 3.0
const SMALL_TEXT_PX := 11.0
const SMALL_TEXT_DP := 10.0
const SMALL_TARGET_DP := 36.0
const MAX_CONTROLS := 1500
const MAX_LANGUAGES := 8
const PICTURE_SIDE := 640

var findings: Array[Dictionary] = []
var facts := {}

var _looking := false
var _look := {}
var _found := {}
var _seen_inside := {}
var _texts := {}
var _screen := Rect2()
var _zoom := 1.0
var _boxes := {}
var _worst := 0


func _on_frame() -> void:
	if not _looking: super()


func _at_end() -> void:
	_looking = true
	paused = true
	_look_around.call_deferred()


func _look_around() -> void:
	facts = {"scene": _job.scene, "controls": 0}
	var locale := TranslationServer.get_locale()
	_add_languages(locale)
	root.mode = Window.MODE_WINDOWED
	root.min_size = Vector2i.ZERO
	await process_frame
	for look in _job.looks:
		_look = look
		TranslationServer.pseudolocalization_enabled = look.get("long", false)
		TranslationServer.set_locale(look.get("locale", locale))
		root.propagate_notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
		root.size = Vector2i(look.size[0], look.size[1])
		for turn in 3: await process_frame
		# A real window cannot always be larger than the screen.
		if (root.size - Vector2i(look.size[0], look.size[1])).abs() > Vector2i(2, 2): facts.get_or_add("skipped", []).append(look.name)
		else: _inspect()
	_check_languages()
	_conclude()
	_extra = {"findings": findings, "facts": facts}
	_finish("passed", {})


# Each language, on the usual screen and on the narrowest one. With a single
# language, texts a third longer stand for those of a future translation.
func _add_languages(usual: String) -> void:
	var languages: Array = _job.languages if not _job.languages.is_empty() else Array(TranslationServer.get_loaded_locales())
	var first: Dictionary = _job.looks[0]
	var narrow: Dictionary = _job.looks.reduce(func(best, look): return look if float(look.size[0]) / look.size[1] < float(best.size[0]) / best.size[1] else best)
	facts.languages = languages
	var others := languages.filter(func(name): return str(name).get_slice("_", 0) != usual.get_slice("_", 0)).slice(0, MAX_LANGUAGES)
	for name in others:
		for look in [first, narrow] if narrow != first else [first]:
			var copy: Dictionary = look.merged({"name": "%s %s" % [look.name, name], "locale": str(name)}, true)
			copy.erase("first")
			_job.looks.append(copy)
	if others.is_empty() and _job.long_texts:
		ProjectSettings.set_setting("internationalization/pseudolocalization/replace_with_accents", false)
		ProjectSettings.set_setting("internationalization/pseudolocalization/expansion_ratio", 0.35)
		ProjectSettings.set_setting("internationalization/pseudolocalization/prefix", "")
		ProjectSettings.set_setting("internationalization/pseudolocalization/suffix", "")
		TranslationServer.reload_pseudolocalization()
		_job.looks.append({"name": "longer texts", "size": first.size, "long": true})


# One finding for each problem of each node, with the screens where it shows.
func _add(id: String, node: Node, values: Array, severity := "") -> void:
	var key := [id, node]
	if not _found.has(key): _found[key] = {"id": id, "file": _file_of(node), "line": 0, "values": values, "node": _path_of(node), "looks": {}}
	_found[key].looks[_look.name] = _look.get("long", false)
	if not severity.is_empty(): _found[key].severity = severity


func _path_of(node: Node) -> String:
	return str(current_scene.get_path_to(node)) if current_scene != null and (current_scene == node or current_scene.is_ancestor_of(node)) else str(node.get_path())


# The scene the node was made in, so that it can be found again.
func _file_of(node: Node) -> String:
	var above := node
	while above != null:
		if not above.scene_file_path.is_empty(): return above.scene_file_path
		above = above.get_parent()
	return _job.scene


func _conclude() -> void:
	var normal: int = _job.looks.filter(func(look): return not look.get("long", false)).size()
	for key in _found:
		var item: Dictionary = _found[key]
		var usual: Array = item.looks.keys().filter(func(name): return not item.looks[name])
		# A drawer that waits outside of every screen is there on purpose.
		if item.id == "off_screen" and not _seen_inside.has(key[1]): continue
		item.screens = usual if not usual.is_empty() else item.looks.keys()
		item.on = "%d/%d" % [usual.size(), normal]
		if usual.is_empty(): item.severity = "info"
		item.erase("looks")
		findings.append(item)


# --- Reading one screen ---------------------------------------------------------

func _inspect() -> void:
	_screen = root.get_visible_rect()
	_zoom = root.get_final_transform().get_scale().x
	var drawn: Array[Dictionary] = []
	_collect(root, 0, 0, false, drawn)
	facts.controls = maxi(facts.controls, drawn.size())
	drawn.sort_custom(func(left, right): return left.order < right.order)
	var hidden := _hidden_under_windows(drawn)
	var before := _found.size()
	var marks := {}
	for index in drawn.size():
		var item := drawn[index]
		if hidden.has(index): continue
		var count := _problems_of(item.node)
		_check_place(item)
		_check_text(item)
		if item.active: _check_reach(index, drawn, hidden)
		if _problems_of(item.node) > count: marks[index] = true
	_check_text_overlaps(drawn, hidden)
	if _look.get("first", false): _check_focus(drawn, hidden)
	if (_found.size() - before > _worst or _boxes.is_empty()) and not str(_job.map).is_empty():
		_worst = _found.size() - before
		_boxes = {"size": _screen.size, "drawn": drawn, "marks": marks, "hidden": hidden}
		_draw()


func _problems_of(node: Node) -> int:
	return _found.values().filter(func(item): return item.looks.has(_look.name) and item.node == _path_of(node)).size()


func _collect(node: Node, layer: int, height: int, scrolls: bool, drawn: Array[Dictionary]) -> void:
	if drawn.size() >= MAX_CONTROLS or (node is Viewport and node != root): return
	if node is CanvasLayer:
		if not node.visible: return
		layer = node.layer
	if node is CanvasItem:
		if not node.visible or node.modulate.a < 0.05 or node.self_modulate.a < 0.05 and node is Label: return
		height = node.z_index + (height if node.z_as_relative else 0)
	if node is Control:
		var box: Rect2 = node.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, node.size)
		if box.size.x > 1 and box.size.y > 1:
			drawn.append({"node": node, "box": box, "order": [layer, height, drawn.size()], "scrolls": scrolls, "active": _is_active(node), "text": _text_of(node)})
		if node is ScrollContainer or node is ItemList or node is Tree or node is GraphEdit or node.clip_contents: scrolls = true
	for child in node.get_children(): _collect(child, layer, height, scrolls, drawn)


static func _is_active(node: Control) -> bool:
	if node.mouse_filter == Control.MOUSE_FILTER_IGNORE: return false
	if node is BaseButton: return not node.disabled
	return node is LineEdit or node is TextEdit or node is Slider or node is SpinBox or node is OptionButton or node is ItemList


static func _text_of(node: Control) -> String:
	if node is Label or node is Button: return node.atr(node.text) if node.can_auto_translate() else node.text
	return node.get_parsed_text() if node is RichTextLabel else ""


# What lies under a large panel belongs to another moment of the game.
func _hidden_under_windows(drawn: Array[Dictionary]) -> Dictionary:
	var hidden := {}
	for above in range(drawn.size() - 1, 0, -1):
		var cover: Control = drawn[above].node
		if cover.mouse_filter != Control.MOUSE_FILTER_STOP or hidden.has(above) or drawn[above].active: continue
		if drawn[above].box.intersection(_screen).get_area() < _screen.get_area() * MODAL_SHARE: continue
		for index in above:
			if not hidden.has(index) and not cover.is_ancestor_of(drawn[index].node) and not drawn[index].node.is_ancestor_of(cover): hidden[index] = true
	return hidden


# --- Where it is ----------------------------------------------------------------

func _check_place(item: Dictionary) -> void:
	if item.scrolls or (not item.active and item.text.strip_edges().is_empty()): return
	var box: Rect2 = item.box if item.active else _text_box(item)
	var inside := box.intersection(_screen).get_area()
	if inside > box.get_area() * 0.5: _seen_inside[item.node] = true
	if inside >= box.get_area() * 0.97 or _screen.grow(2.0).encloses(box): return
	_add("off_screen", item.node, [_name_of(item)], "error" if item.active and not _screen.has_point(box.get_center()) else "")


func _name_of(item: Dictionary) -> String:
	var text: String = item.text.strip_edges().get_slice("\n", 0)
	return "\"%s\"" % (text.left(40) + ("…" if text.length() > 40 else "")) if not text.is_empty() else str(item.node.name)


func _check_reach(index: int, drawn: Array[Dictionary], hidden: Dictionary) -> void:
	var item := drawn[index]
	var spot: Vector2 = item.box.get_center()
	if not _screen.has_point(spot): return
	for above in range(index + 1, drawn.size()):
		var other: Control = drawn[above].node
		if other.mouse_filter != Control.MOUSE_FILTER_STOP or hidden.has(above) or not drawn[above].box.has_point(spot): continue
		if other.is_ancestor_of(item.node) or item.node.is_ancestor_of(other): continue
		_add("covered", item.node, [_name_of(item), str(other.name)])
		break
	if _look.has("density") and not item.scrolls:
		var side: float = minf(item.box.size.x, item.box.size.y) * _zoom / _look.density
		if side < SMALL_TARGET_DP: _add("small_target", item.node, [_name_of(item), roundi(side)])


# --- Texts ----------------------------------------------------------------------

static func _font_of(node: Control) -> Array:
	if node is Label and node.label_settings != null: return [node.label_settings.font if node.label_settings.font != null else node.get_theme_default_font(), node.label_settings.font_size]
	if node is RichTextLabel: return [node.get_theme_font("normal_font"), node.get_theme_font_size("normal_font_size")]
	return [node.get_theme_font("font"), node.get_theme_font_size("font_size")]


static func _wanted_size(node: Control, text: String) -> Vector2:
	var font := _font_of(node)
	if node is Label and node.uppercase: text = text.to_upper()
	return font[0].get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font[1])


func _check_text(item: Dictionary) -> void:
	var node: Control = item.node
	var text: String = item.text
	if text.strip_edges().is_empty(): return
	_texts.get_or_add(node, {})[_look.get("locale", "") if not _look.get("long", false) else "long"] = text
	var cut := false
	if node is Label:
		if node.autowrap_mode != TextServer.AUTOWRAP_OFF: cut = node.visible_characters < 0 and node.get_line_count() > node.get_visible_line_count() and node.get_visible_line_count() > 0 and (node.clip_text or node.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING or node.max_lines_visible > 0)
		elif node.clip_text or node.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING: cut = _wanted_size(node, text).x > node.size.x + 1.0
	elif node is Button and (node.clip_text or node.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING):
		var style: StyleBox = node.get_theme_stylebox("normal")
		var room: float = node.size.x - (style.get_minimum_size().x if style != null else 0.0) - (node.icon.get_width() + node.get_theme_constant("h_separation") if node.icon != null else 0)
		cut = _wanted_size(node, text).x > room + 1.0
	elif node is RichTextLabel: cut = not node.scroll_active and not node.fit_content and node.get_content_height() > node.size.y + 2.0
	if cut: _add("text_cut", node, [_name_of(item)])
	elif node is Label and _leaves_its_frame(node, item): _add("text_out", node, [_name_of(item), str(node.get_parent().name)])
	var font := _font_of(node)
	var pixels: float = font[1] * _zoom * absf(node.get_global_transform().get_scale().y)
	if _look.has("density"):
		if pixels / _look.density < SMALL_TEXT_DP: _add("small_text", node, [_name_of(item), roundi(pixels / _look.density)])
	elif pixels < SMALL_TEXT_PX: _add("small_text", node, [_name_of(item), roundi(pixels)])
	if not _look.get("long", false): _check_letters(node, item, font[0])
	if _look.get("first", false): _check_contrast(node, item)


func _leaves_its_frame(node: Label, item: Dictionary) -> bool:
	var frame := node.get_parent()
	if not (frame is Panel or frame is BaseButton or frame is ColorRect or frame is NinePatchRect or frame is TextureRect): return false
	var around: Rect2 = frame.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, frame.size)
	var box := _text_box(item)
	# A caption under an icon is outside on purpose.
	return around.has_point(box.get_center()) and not around.grow(3.0).encloses(box)


# Where the letters are, inside a control that may be much larger.
func _text_box(item: Dictionary) -> Rect2:
	var node: Control = item.node
	if not node is Label: return item.box
	var wanted := _wanted_size(node, item.text)
	if node.autowrap_mode != TextServer.AUTOWRAP_OFF: wanted = Vector2(minf(wanted.x, node.size.x), node.get_line_count() * node.get_line_height())
	if node.clip_text or node.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING: wanted = wanted.min(node.size)
	var at := Vector2.ZERO
	match node.horizontal_alignment:
		HORIZONTAL_ALIGNMENT_CENTER: at.x = (node.size.x - wanted.x) / 2.0
		HORIZONTAL_ALIGNMENT_RIGHT: at.x = node.size.x - wanted.x
	match node.vertical_alignment:
		VERTICAL_ALIGNMENT_CENTER: at.y = (node.size.y - wanted.y) / 2.0
		VERTICAL_ALIGNMENT_BOTTOM: at.y = node.size.y - wanted.y
	return node.get_global_transform_with_canvas() * Rect2(at, wanted)


func _check_text_overlaps(drawn: Array[Dictionary], hidden: Dictionary) -> void:
	var texts := []
	for index in drawn.size():
		var item := drawn[index]
		if not hidden.has(index) and not item.scrolls and item.node is Label and not item.text.strip_edges().is_empty(): texts.append([item, _text_box(item)])
	for first in texts.size():
		for second in range(first + 1, texts.size()):
			var shared: float = texts[first][1].intersection(texts[second][1]).get_area()
			if shared <= 0 or shared < minf(texts[first][1].get_area(), texts[second][1].get_area()) * 0.2: continue
			# The same words twice, slightly apart, make a shadow.
			if texts[first][0].text == texts[second][0].text: continue
			_add("text_overlap", texts[second][0].node, [_name_of(texts[second][0]), _name_of(texts[first][0])])


func _check_letters(node: Control, item: Dictionary, font: Font) -> void:
	var missing := ""
	for letter in item.text:
		if letter.unicode_at(0) > 32 and letter not in missing and not font.has_char(letter.unicode_at(0)): missing += letter
	if not missing.is_empty(): _add("missing_letters", node, [_name_of(item), missing.left(12)])


# Only where the colour behind the text is known for sure.
func _check_contrast(node: Control, item: Dictionary) -> void:
	if node is RichTextLabel: return
	var front: Color = node.label_settings.font_color if node is Label and node.label_settings != null else node.get_theme_color("font_color")
	var outline: int = node.label_settings.outline_size if node is Label and node.label_settings != null else node.get_theme_constant("outline_size")
	if outline > 0: return
	var back = null
	var behind: Node = node
	while behind is Control and back == null:
		if behind is ColorRect and behind.color.a > 0.95: back = behind.color * behind.modulate
		elif behind is TextureRect or behind is NinePatchRect or behind.material != null: return
		else:
			var name := "panel" if behind is Panel or behind is PanelContainer else ("normal" if behind is Button else "")
			var style: StyleBox = behind.get_theme_stylebox(name) if not name.is_empty() else null
			if style is StyleBoxFlat and style.draw_center:
				if style.bg_color.a > 0.95: back = style.bg_color * behind.modulate
				elif style.bg_color.a > 0.3: return
			elif style is StyleBoxTexture: return
		behind = behind.get_parent()
	if back == null: return
	front *= node.modulate
	var ratio := contrast(back.lerp(Color(front, 1.0), front.a), back)
	if ratio < CONTRAST: _add("low_contrast", node, [_name_of(item), "%.1f" % ratio])


static func contrast(left: Color, right: Color) -> float:
	var light := _light(left)
	var dark := _light(right)
	return (maxf(light, dark) + 0.05) / (minf(light, dark) + 0.05)


static func _light(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


# --- Without a mouse ------------------------------------------------------------

func _check_focus(drawn: Array[Dictionary], hidden: Dictionary) -> void:
	var wanted: Array[Control] = []
	for index in drawn.size():
		if drawn[index].active and not hidden.has(index) and _screen.has_point(drawn[index].box.get_center()): wanted.append(drawn[index].node)
	if wanted.size() < 2: return
	var able := wanted.filter(func(node): return node.focus_mode == Control.FOCUS_ALL)
	if able.is_empty():
		_add("no_focus", wanted[0], [wanted.size()], _job.pad_level)
		return
	var start := root.gui_get_focus_owner()
	if start == null: _add("no_first_focus", able[0], [], _job.pad_level)
	var seen := {}
	var open: Array = [start if start != null else able[0]]
	while not open.is_empty():
		var node: Control = open.pop_back()
		if node == null or seen.has(node): continue
		seen[node] = true
		for side in 4: open.append(node.find_valid_focus_neighbor(side))
		open.append(node.find_next_valid_focus())
	for node in wanted:
		if not seen.has(node): _add("focus_lost", node, [_name_of({"node": node, "text": _text_of(node)})], _job.pad_level)


# --- Languages ------------------------------------------------------------------

func _check_languages() -> void:
	var locales := {}
	for node in _texts:
		for locale in _texts[node]:
			if locale != "long": locales[locale] = true
	if locales.size() < 2: return
	var changes := 0
	var same := []
	for node in _texts:
		var versions := {}
		for locale in _texts[node]:
			if locale != "long": versions[_texts[node][locale]] = true
		if versions.size() > 1: changes += 1
		elif _texts[node].size() >= locales.size() and RegEx.create_from_string("\\p{L}{4,}").search(versions.keys()[0]) != null: same.append(node)
	# A game that translates nothing here is not a game that forgot one text.
	if changes < same.size(): return
	for node in same:
		_look = {"name": "all"}
		_add("untranslated", node, [_name_of({"node": node, "text": _texts[node].values()[0]})])


# --- The picture ----------------------------------------------------------------

# A sketch: buttons, lines for the texts, and what is wrong in red.
func _draw() -> void:
	var margin := 0.12
	var full := Rect2(-_boxes.size * margin, _boxes.size * (1.0 + margin * 2.0))
	var scale: float = PICTURE_SIDE / full.size.x
	var picture := Image.create(PICTURE_SIDE, maxi(1, roundi(full.size.y * scale)), false, Image.FORMAT_RGB8)
	picture.fill(Color("14171c"))
	var put := func(box: Rect2, color: Color, line: int) -> void:
		var spot := Rect2i(Rect2((box.position - full.position) * scale, box.size * scale))
		if line == 0: picture.fill_rect(spot, color)
		else:
			picture.fill_rect(Rect2i(spot.position, Vector2i(spot.size.x, line)), color)
			picture.fill_rect(Rect2i(spot.position + Vector2i(0, spot.size.y - line), Vector2i(spot.size.x, line)), color)
			picture.fill_rect(Rect2i(spot.position, Vector2i(line, spot.size.y)), color)
			picture.fill_rect(Rect2i(spot.position + Vector2i(spot.size.x - line, 0), Vector2i(line, spot.size.y)), color)
	put.call(Rect2(Vector2.ZERO, _boxes.size), Color("262b33"), 0)
	for turn in 2:
		for index in _boxes.drawn.size():
			var item: Dictionary = _boxes.drawn[index]
			var wrong: bool = _boxes.marks.has(index)
			if _boxes.hidden.has(index) or wrong != (turn == 1): continue
			if item.active: put.call(item.box, Color("35547a"), 0)
			elif item.node is Panel or item.node is PanelContainer: put.call(item.box, Color("2f3640"), 0)
			if not item.text.strip_edges().is_empty():
				var box := _text_box(item)
				put.call(Rect2(box.position + Vector2(0, box.size.y * 0.35), Vector2(box.size.x, box.size.y * 0.3)), Color("aeb7c4"), 0)
			if wrong: put.call(item.box.grow(2.0), Color("e5484d"), 2)
	if picture.save_png(_job.map) == OK:
		facts.map = _job.map
		facts.map_look = _look.name
