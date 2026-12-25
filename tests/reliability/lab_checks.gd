@tool
extends RefCounted
# The Labo, on a small game that the "AI" changes step by step.

const HERO := """extends Node2D

var speed := 120.0
var health := 3
var coins := 0
var names := ["one", "two", "three"]
var bag := Bag.new()


class Bag:
	var content := {"apples": 0, "deep": {"weight": 0.0}}


func _physics_process(delta: float) -> void:
	if Input.is_key_pressed(KEY_RIGHT):
		position.x += speed * delta
	if position.x > 100.0 and coins == 0:
		collect()


func collect() -> void:
	coins += 1
	bag.content.deep.weight += coins
	get_parent().get_node("Score").text = names[coins]
"""
const TITLE := """extends Control

var started := 0
var width := 0.0


func _ready() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	if "--skip-title" in OS.get_cmdline_user_args(): started = 2
	var start := Button.new()
	start.text = "Start"
	start.position = Vector2(700, 400)
	start.size = Vector2(120, 40)
	start.pressed.connect(func(): started = 1)
	add_child(start)


func _process(_delta: float) -> void:
	width = get_viewport_rect().size.x
"""
const GAME := """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://lab_hero.gd" id="1"]

[node name="Game" type="Node2D"]

[node name="Hero" type="Node2D" parent="."]
script = ExtResource("1")

[node name="Score" type="Label" parent="."]
text = "zero"

[node name="Follower" type="Node2D" parent="Hero"]
position = Vector2(10, 0)
"""
const RIGHT := {"type": "key", "params": {"keycode": KEY_RIGHT, "physical_keycode": KEY_RIGHT}}

var t
var lab
var _alerts := 0


func run(test) -> void:
	t = test
	lab = t._studio.lab
	var deadline := Time.get_ticks_msec() + 15000
	while EditorInterface.get_resource_filesystem().is_scanning() and Time.get_ticks_msec() < deadline: await t.frames(5)
	_check_diff()
	await _write("res://lab_hero.gd", HERO)
	await _write("res://lab.tscn", GAME)
	await _check_play()
	await _check_bot()
	await _check_history()
	await _check_compare()
	await _check_variants()
	await _check_requests()
	await _check_refusal()
	await _check_guard()
	t.done()


func _write(path: String, text: String) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string(text)
	await t.pause(0.05)


func _ask(name: String, params: Dictionary) -> Dictionary:
	return await t.ask(name, {"scene": "res://lab.tscn"}.merged(params, true), 40000)


# Hold the right key from the start, among useless inputs.
func _walk() -> Array:
	var events := [RIGHT.merged({"frame": 5})]
	for index in 6:
		events.append({"type": "key", "params": {"keycode": KEY_UP}, "frame": 10 + index * 9})
		events.append({"type": "key", "params": {"keycode": KEY_UP, "pressed": false}, "frame": 14 + index * 9})
	return events


func _check_diff() -> void:
	var before := "a b c d e f g h".split(" ")
	var after := "a x c d f g new h i".split(" ")
	var changes: Array = lab.Diff.changes(before, after)
	t.check("a text splits into its separate changes", changes.size() == 4 and lab.Diff.apply(before, changes) == after, changes)
	t.check("one change can be applied alone", " ".join(lab.Diff.apply(before, [changes[1]])) == "a b c d f g h", changes)
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var wrong := 0
	for round in 60:
		var left := PackedStringArray()
		var right := PackedStringArray()
		for index in random.randi_range(0, 30): left.append(str(random.randi_range(0, 6)))
		for index in random.randi_range(0, 30): right.append(str(random.randi_range(0, 6)))
		if lab.Diff.apply(left, lab.Diff.changes(left, right)) != right: wrong += 1
	t.check("every difference can be rebuilt", wrong == 0, wrong)
	var tried := [0]
	var found: Array = await lab.Diff.smallest(40, func(candidates: Array) -> int:
		tried[0] += candidates.size()
		return candidates.find_custom(func(list): return 7 in list and 31 in list))
	t.check("the smallest failing set is found", found == [7, 31], [found, tried])


# "It held" must not hide a bot that never left the title screen.
func _check_bot() -> void:
	await _write("res://lab_title.gd", TITLE)
	await _write("res://lab_title.tscn", '[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://lab_title.gd" id="1"]\n\n[node name="Title" type="Control"]\nscript = ExtResource("1")\n')
	var wanted := {"scene": "res://lab_title.tscn", "seconds": 10, "games": 2, "measure": {"started": {"node": ".", "property": "started"}, "width": {"node": ".", "property": "width"}}}
	var clicked := await _ask("lab_play", wanted.merged({"bot": {"actions": [], "mouse": true}}))
	t.check("the bot finds the buttons and names them", clicked.get("verdict") == "passed" and clicked.get("bot", {}).get("buttons", {}).get("Start", 0) > 0, clicked)
	t.check("its clicks reach them, even when the game sets its window mode", clicked.get("measures", {}).get("started", 0) == 1 and clicked.measures.width > 1000, clicked)
	var skipped := await _ask("lab_play", wanted.merged({"arguments": ["--skip-title"], "events": []}))
	t.check("the game reads the arguments", skipped.get("measures", {}).get("started", 0) == 2, skipped)
	var refused := await _ask("lab_play", {"seconds": 1, "arguments": ["--dcc-lab=x"]})
	t.check("the argument of the Labo is refused", "reserved" in str(refused), refused)


func _check_play() -> void:
	var started := Time.get_ticks_msec()
	var held := await _ask("lab_play", {"seconds": 30, "games": 4})
	t.check("four games of 30 s hold", held.get("verdict") == "passed" and held.passed == 4 and held.seconds_played >= 119, held)
	t.check("a good result says that nobody has seen the game", "get_game_screenshot" in held.get("look", ""), held)
	t.check("they take seconds, not minutes", Time.get_ticks_msec() - started < 15000, Time.get_ticks_msec() - started)
	var rules := await _ask("lab_play", {"seconds": 3, "games": 1, "events": _walk(), "expect": [
		{"node": "Hero", "property": "coins", "op": "==", "value": 1, "when": "end"},
		{"node": "Hero", "property": "position:x", "op": ">=", "value": 0},
		{"node": "Score", "property": "text", "value": "two", "when": "once"},
	], "measure": {"far": {"node": "Hero", "property": "position:x", "how": "max"}}})
	t.check("rules and measures read the game", rules.get("verdict") == "passed" and rules.measures.far > 300 and rules.measures.far < 360, rules)
	var broken := await _ask("lab_play", {"seconds": 3, "games": 1, "events": _walk(), "expect": [{"node": "Hero", "property": "position:x", "op": "<", "value": 50}]})
	t.check("a broken rule says when and what", broken.get("verdict") == "failed" and broken.failures[0].kind == "expect" and float(broken.failures[0].found) >= 50 and broken.failures[0].frame > 20, broken)
	t.check("useless inputs are removed", broken.get("smallest_inputs", []).size() == 1 and broken.smallest_inputs[0].params.keycode == KEY_RIGHT, broken.get("smallest_inputs"))
	var play: Dictionary = lab._play_of(lab.job.scenario, {"packs": [], "settings": {}}, 1)
	var twins: Array = await lab._runner.play([play, play, play, play])
	t.check("the same game can be played several times at once", twins.all(func(result): return result.status == "failed" and result.failure.kind == "expect"), twins)
	var absent := await _ask("lab_play", {"seconds": 1, "games": 1, "set": [{"node": "Nobody", "property": "x", "value": 1}]})
	t.check("a wrong node is an error, not a verdict", absent.get("status") == "failed" and "Nobody" in str(absent.get("problem")), absent)
	var refused := await _ask("lab_play", {"seconds": 1, "expect": [{"node": "Hero", "property": "health", "op": "~", "value": 1}]})
	t.check("a wrong rule is refused", "op must be" in str(refused.get("__error__")), refused)


# Three rounds of changes. The second one breaks the game with a single line.
func _check_history() -> void:
	t._studio.checkpoints_enabled = true
	await _write("res://lab_hero.gd", HERO.replace("var coins := 0", "var coins := 0\nvar shield := 1"))
	await t.ask("list_checkpoints")
	await _checkpoint("round 1")
	var second := FileAccess.get_file_as_string("res://lab_hero.gd")
	second = second.replace("var health := 3", "var health := 5").replace("coins += 1", "coins += 3").replace("\n\nfunc collect", "\n\n# Called once.\nfunc collect") + "\n\nfunc heal() -> void:\n\thealth += 1\n"
	await _write("res://lab_hero.gd", second)
	await _write("res://lab.tscn", GAME.replace("Vector2(10, 0)", "Vector2(20, 0)"))
	await _write("res://lab_notes.txt", "new file")
	await _checkpoint("round 2")
	await _write("res://lab_hero.gd", second.replace("var shield := 1", "var shield := 2"))
	await _checkpoint("round 3")
	await _write("res://lab_hero.gd", second.replace("var shield := 1", "var shield := 2").replace("var speed := 120.0", "var speed := 130.0"))
	var disk := FileAccess.get_file_as_string("res://lab_hero.gd")
	var started := Time.get_ticks_msec()
	var found := await _ask("lab_find_cause", {"seconds": 4, "games": 1, "events": _walk()})
	t.check("the cause is found", found.get("verdict") == "found", found)
	if found.get("verdict") != "found": return
	t.check("it is one line", found.broken_by.size() == 1 and found.broken_by[0].file == "res://lab_hero.gd" and "coins += 3" in found.broken_by[0].added and "coins += 1" in found.broken_by[0].removed, found.broken_by)
	t.check("its line number is right", disk.split("\n")[int(found.broken_by[0].line) - 1].strip_edges() == "coins += 3", found.broken_by)
	t.check("the innocent changes are cleared", found.innocent_changes >= 5, found.innocent_changes)
	t.check("the two checkpoints are named", found.last_good.label == "round 1" and found.first_bad.label == "round 2", [found.last_good, found.first_bad])
	t.check("the counter-test confirms it on today's project", found.confirmed == true, found.confirmation)
	t.check("only the useful input is left", found.inputs.size() == 1, found.inputs)
	t.check("the search is quick", Time.get_ticks_msec() - started < 30000, [Time.get_ticks_msec() - started, found.games_played])
	t.check("the project was not touched", FileAccess.get_file_as_string("res://lab_hero.gd") == disk)
	var fine := await _ask("lab_find_cause", {"seconds": 1, "games": 2, "events": []})
	t.check("a game that holds has no cause", fine.get("verdict") == "not_failing", fine)


func _checkpoint(label: String) -> void:
	var store = t._studio.checkpoints
	while store.busy: await store.finished
	store.begin(label)
	await store.finished


func _check_compare() -> void:
	var points: Array = t._studio.checkpoints.points
	var first: Dictionary = points.filter(func(point): return point.label == "round 1")[0]
	await _write("res://lab_hero.gd", FileAccess.get_file_as_string("res://lab_hero.gd").replace("coins += 3", "coins += 1"))
	var result := await _ask("lab_compare", {"seconds": 2, "events": _walk(), "checkpoint": first.id})
	t.check("two versions are compared", result.get("verdict") == "different", result)
	if result.get("verdict") != "different": return
	var start: Array = result.different_from_the_start.map(func(item): return "%s.%s" % [item.node, item.property])
	t.check("the changes themselves come first", "Game/Hero.speed" in start and "Game/Hero/Follower.position" in start, start)
	var later: Array = result.consequences.map(func(item): return "%s.%s" % [item.node, item.property])
	t.check("then their consequences, in order", later.find("Game/Hero.position") == 0 and "Game/Score.text" in later, result.consequences)
	t.check("values kept out of the scene tree are followed", "Game/Hero.bag.content.deep.weight" in later or "Game/Hero.bag" in start, [start, later])
	var same := await _ask("lab_compare", {"seconds": 1, "events": _walk(), "checkpoint": points[-1].id})
	t.check("identical versions show no difference", same.get("verdict") == "same" and not same.has("random"), same)
	var wrong := await _ask("lab_compare", {"checkpoint": "nope"})
	t.check("an unknown checkpoint is an error", "list_checkpoints" in str(wrong.get("problem")), wrong)


func _check_variants() -> void:
	var disk := FileAccess.get_file_as_string("res://lab_hero.gd")
	var result := await _ask("lab_try_variants", {"seconds": 2, "games": 2, "events": _walk(), "measure": {"far": {"node": "Hero", "property": "position:x"}}, "score": {"measure": "far", "goal": "near", "value": 400}, "variants": [
		{"name": "slow", "set": [{"node": "Hero", "property": "speed", "value": 60}]},
		{"name": "right", "set": [{"node": "Hero", "property": "speed", "value": 200}]},
		{"name": "double", "edits": [{"path": "res://lab_hero.gd", "search": "speed * delta", "replace": "speed * delta * 4.0"}]},
		{"name": "broken", "edits": [{"path": "res://lab_hero.gd", "search": "names[coins]", "replace": "names[coins + 9]"}]},
	]})
	t.check("variants are ranked", result.get("best") == "right" and result.ranking.size() == 5, result)
	if result.has("ranking"):
		t.check("a broken variant comes last", result.ranking[-1].variant == "broken" and result.ranking[-1].passed == 0 and result.ranking[-1].has("failure"), result.ranking[-1])
		t.check("an edited script really runs", result.ranking.any(func(item): return item.variant == "double" and item.measures.far > 900), result.ranking)
	var deep := await _ask("lab_play", {"seconds": 1, "games": 1, "events": [], "set": [{"node": "Hero", "property": "names:1", "value": "changed"}, {"node": "Hero", "property": "bag:content:deep:weight", "value": 4}, {"node": "Hero", "property": "position:y", "value": 7}], "measure": {
		"name": {"node": "Hero", "property": "names:1"}, "weight": {"node": "Hero", "property": "bag:content:deep:weight"}, "y": {"node": "Hero", "property": "position:y"}}})
	t.check("a value deep in lists and dictionaries can be set and read", str(deep.get("measures", deep)).contains("changed") and str(deep.get("measures")).contains("4.0") and str(deep.get("measures")).contains("7.0"), deep)
	var missing := await _ask("lab_play", {"seconds": 1, "games": 1, "events": [], "set": [{"node": "Hero", "property": "names:9", "value": "x"}]})
	var late := await _ask("lab_play", {"seconds": 2, "games": 1, "events": [], "set": [{"node": "Hero/Late", "property": "position:x", "value": 5}], "measure": {"x": {"node": "Hero/Late", "property": "position:x"}}})
	t.check("a node that never comes is told", "has no position:x" in str(late), late)
	t.check("a place that is not in the list is told", "has no names:9" in str(missing), missing)
	t.check("variants leave the project alone", FileAccess.get_file_as_string("res://lab_hero.gd") == disk)


func _check_requests() -> void:
	var started: Dictionary = await _ask("lab_play", {"seconds": 100, "games": 8, "wait_s": 0})
	t.check("a long experiment answers at once", started.get("status") == "running" and started.has("job"), started)
	var second := await _ask("lab_play", {"seconds": 1})
	t.check("a second one has to wait", "already playing" in str(second.get("__error__")), second)
	var ended: Dictionary = await t.ask("lab_result", {"job": started.get("job", "")}, 40000)
	t.check("its result comes later", ended.get("status") == "done" and ended.of == 8, ended)
	await _ask("lab_play", {"seconds": 100, "games": 8, "wait_s": 0})
	var stopped: Dictionary = await t.ask("lab_cancel")
	t.check("it can be stopped", stopped.get("cancelled") == true and not lab.is_busy(), stopped)
	await t.pause(0.3)
	t.check("no hidden game is left", lab._runner._active.is_empty())
	var points: Dictionary = await t.ask("list_checkpoints")
	t.check("checkpoints can be listed", points.checkpoints.size() >= 3 and points.checkpoints[0].has("id"), points.checkpoints.size())


# The system may refuse to start a program: say it, after a few tries.
func _check_refusal() -> void:
	var from := Time.get_ticks_msec()
	var result: Dictionary = (await lab._runner.play([{"command": ["res://no_such_program"], "answer": "res://nothing.json", "limit_ms": 5000}]))[0]
	t.check("a program that does not start is told, not waited for", result.status in ["error", "failed"] and Time.get_ticks_msec() - from < 10000 and lab._runner._waiting.is_empty(), result)


func _check_guard() -> void:
	lab._guard_params = {"scene": "res://lab.tscn", "seconds": 3, "games": 1, "events": _walk()}
	lab.broken.connect(func(): _alerts += 1)
	lab.set_guard(true)
	await _guard_verdict()
	t.check("the guard plays the game", lab.guard.status == "passed", lab.guard)
	var broken := FileAccess.get_file_as_string("res://lab_hero.gd").replace("names[coins]", "names[coins + 5]")
	await t.ask("edit_script", {"path": "res://lab_hero.gd", "source": broken})
	await _guard_verdict()
	t.check("it sees a change of the AI break the game", lab.guard.status == "failed" and "Out of bounds" in str(lab.guard.result), lab.guard)
	t.check("it names the line by itself", lab.guard.result.get("verdict") == "found" and "names[coins + 5]" in str(lab.guard.result.get("broken_by")), lab.guard.result)
	t.check("and what the AI had done", ["edit_script", "res://lab_hero.gd"] in lab.guard.result.get("first_bad", {}).get("actions", []), lab.guard.result.get("first_bad"))
	t.check("the person is told once", _alerts == 1, _alerts)
	lab.set_guard(false)


func _guard_verdict() -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while (lab._guard_due_ms > 0 or lab.guard.status in ["", "running"]) and Time.get_ticks_msec() < deadline: await t.frames(2)
