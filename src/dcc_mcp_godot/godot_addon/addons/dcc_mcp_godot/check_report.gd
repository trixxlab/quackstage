@tool
extends RefCounted
# Tells the results of the checks in the report of the Labo: what the AI has
# just broken first, each problem with what to do, and the pictures.

const Text = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const Texts = preload("res://addons/dcc_mcp_godot/check_text.gd")

const GOOD := Color("6ed49a")
const WARNING := Color("f0b35b")
const BAD := Color("ff7a7a")
const QUIET := Color("8f98a3")
const LEVELS := {"error": BAD, "warning": WARNING, "info": QUIET}
const MAX_ALIKE := 4
const MAX_ROWS := 60
const PICTURE_WIDTH := 460


static func write(panel, job: Dictionary) -> void:
	var result: Dictionary = job.result
	match job.kind:
		"repair": _write_repair(panel, result, job.get("findings", []))
		"tune": _write_tuning(panel, result)
		_: _write_findings(panel, job)


static func _write_findings(panel, job: Dictionary) -> void:
	var result: Dictionary = job.result
	var findings: Array = job.get("findings", [])
	var color := BAD if result.errors > 0 else (WARNING if result.warnings > 0 else GOOD)
	if result.verdict in ["go", "go_with_reserves", "no_go"]: panel._line(Text.get_text("check_" + result.verdict), color)
	if result.get("empty", false) and findings.is_empty(): panel._line(Text.get_text("check_no_screen"), WARNING)
	elif result.verdict == "not_explored": pass
	elif findings.is_empty(): panel._line(Text.get_text("check_clean"), GOOD)
	else: panel._line(Text.get_text("check_counts") % [result.errors, result.warnings, result.notes], color)
	if job.kind == "world": _write_world(panel, result)
	if result.get("models_checked", 0) > 0: panel._line(Text.get_text("check_models") % [result.models_ready, result.models_checked], QUIET)
	if job.kind == "interface" and result.has("screens"): panel._line(Text.get_text("check_screens") % [result.scenes.size(), result.screens.size()], QUIET)
	if result.has("not_checked"): panel._line(Text.get_text("check_unread"), WARNING)
	var fresh := findings.filter(func(finding): return finding.get("new", false))
	var old := findings.filter(func(finding): return not finding.get("new", false))
	if result.has("new"):
		panel._line("")
		panel._line(Text.get_text("check_new" if not fresh.is_empty() else "check_none_new") % ([fresh.size()] if not fresh.is_empty() else []), BAD if not fresh.is_empty() else GOOD)
	_write_list(panel, fresh)
	if not old.is_empty() and result.has("new"):
		panel._line("")
		panel._line(Text.get_text("check_old") % old.size(), QUIET)
	_write_list(panel, old)
	_add_picture(panel, result.get("map", ""), "check_map" if job.kind == "world" else "check_sketch")


# Problems of the same kind together: a hundred crumbs are one piece of news.
static func _write_list(panel, findings: Array) -> void:
	var kinds := {}
	for finding in findings: kinds.get_or_add([finding.id, finding.level], []).append(finding)
	var french := Text.column() == 1
	var rows := 0
	for kind in kinds:
		var alike: Array = kinds[kind]
		panel._line("")
		for finding in alike.slice(0, MAX_ALIKE):
			rows += 1
			panel._line("●  " + Texts.problem(finding, french) + _where(finding), LEVELS[finding.level])
			if not str(finding.file).is_empty(): panel._link(finding.file, int(finding.line), str(finding.node))
		if alike.size() > MAX_ALIKE: panel._line("    " + Text.get_text("restore_more") % (alike.size() - MAX_ALIKE), QUIET)
		panel._line("    → " + Texts.advice(alike[0], french), QUIET)
		if rows > MAX_ROWS:
			panel._line("…", QUIET)
			return


static func _where(finding: Dictionary) -> String:
	if finding.has("worlds"): return "  (%s)" % (Text.get_text("check_worlds") % finding.worlds)
	if finding.has("screens") and finding.id not in ["low_contrast", "no_focus", "no_first_focus", "focus_lost", "untranslated"]: return "  (%s)" % ", ".join(finding.screens.slice(0, 4))
	return "  (%s)" % ", ".join(finding.place.map(func(axis): return str(axis))) if finding.has("place") else ""


static func _write_world(panel, result: Dictionary) -> void:
	if result.has("player"): panel._line(Text.get_text("check_player") % [result.player.node, str(result.player.speed), str(result.player.jump_height)], QUIET)
	if result.has("targets_reached") and not result.targets.is_empty(): panel._line(Text.get_text("check_targets") % result.targets_reached, QUIET)
	if not result.has("player"): panel._line(Text.get_text("check_no_player"), WARNING)
	elif not result.player.guessed.is_empty(): panel._line(Text.get_text("check_guessed"), WARNING)
	if result.has("unfinished"): panel._line(Text.get_text("check_unfinished"), WARNING)


static func _write_repair(panel, result: Dictionary, left: Array) -> void:
	if result.verdict == "kept":
		panel._line(Text.get_text("check_kept") % result.saved, GOOD)
		return
	panel._line(Text.get_text("check_repaired"), GOOD if result.still_wrong.is_empty() else WARNING)
	panel._link(result.path, 0)
	panel._line("")
	for name in ["triangles", "surfaces", "texture", "holes", "crumbs", "megabytes"]:
		if result.before[name] == result.after[name]: continue
		panel._line("    %s : %s → %s" % [Text.get_text("check_model_" + name), result.before[name], result.after[name]])
	panel._line(Text.get_text("check_shape") % [result.report.shape_shift_percent.average, result.report.shape_shift_percent.largest], QUIET)
	var french := Text.column() == 1
	for finding in left: panel._line("●  " + Texts.problem(finding, french), LEVELS[finding.level])
	if result.report.get("budget_too_low", false): panel._line(Text.get_text("check_budget_too_low"), WARNING)
	if result.has("saved"): panel._line(Text.get_text("check_kept") % result.saved, GOOD)
	panel._line("")
	panel.report.push_table(2)
	for side in ["before", "after"]:
		panel.report.push_cell()
		panel.report.add_text(Text.get_text("check_" + side) + "\n")
		_picture(panel, result.pictures[side], PICTURE_WIDTH / 2)
		panel.report.pop()
	panel.report.pop()


static func _write_tuning(panel, result: Dictionary) -> void:
	panel._line(Text.get_text("tune_" + result.verdict) % ([result.tries] if result.verdict == "closest" else []), {"reached": GOOD, "closest": WARNING, "no_effect": BAD}[result.verdict])
	panel._line("")
	for item in result.best: panel._line("    %s : %s → %s%s" % [item.property, item.was, item.value, "   " + Text.get_text("tune_idle") if item.has("no_effect") else ""], QUIET if item.has("no_effect") else GOOD)
	panel._line("")
	panel._line(Text.get_text("tune_result") % [str(result.before.result), str(result.result.result), str(result.on_other_games.result)])
	if result.has("unsure"): panel._line(Text.get_text("tune_unsure"), WARNING)
	panel._line("")
	for item in result.closest_tries: panel._line("    %s   →   %s" % [", ".join(item.values.map(func(value): return str(value))), item.result], QUIET)


static func _add_picture(panel, path: String, title: String) -> void:
	if path.is_empty(): return
	panel._line("")
	panel._line(Text.get_text(title), QUIET)
	_picture(panel, path, PICTURE_WIDTH)
	panel.report.newline()


static func _picture(panel, path: String, width: int) -> void:
	var image := Image.load_from_file(path) if FileAccess.file_exists(path) else null
	if image == null: return
	var wanted := roundi(width * EditorInterface.get_editor_scale())
	panel.report.add_image(ImageTexture.create_from_image(image), wanted, roundi(wanted * float(image.get_height()) / image.get_width()))
