@tool
extends RefCounted
# Finding the settings that reach a goal, on a duel whose answer is known.

# The hero and the beast hit each other once per second. How long it lasts and
# who wins follow from the settings; `color` has nothing to do with it.
const DUEL := """extends Node
@export var beast_health := 40
@export var hero_damage := 5.0
@export var luck := 0.0
@export var color := 1.0
var health := 0.0
var hero_health := 50.0
var seconds := 0.0
var won := false
var over := false
var _tick := 0

func _ready() -> void:
	set_deferred(\"health\", 0.0)

func _physics_process(_delta: float) -> void:
	_tick += 1
	if _tick == 2: health = beast_health
	if _tick < 3 or over: return
	seconds += 1.0 / 60.0
	if _tick % 60: return
	health -= hero_damage * randf_range(1.0 - luck, 1.0 + luck)
	hero_health -= 5.0
	won = health <= 0
	over = won or hero_health <= 0
"""

const DUEL_SCENE := """[gd_scene load_steps=2 format=3]

[ext_resource type=\"Script\" path=\"res://duel.gd\" id=\"1\"]

[node name=\"Duel\" type=\"Node\"]
script = ExtResource(\"1\")
"""

var t


func run(test) -> void:
	t = test
	await t.files_ready()
	FileAccess.open("res://duel.gd", FileAccess.WRITE).store_string(DUEL)
	FileAccess.open("res://duel.tscn", FileAccess.WRITE).store_string(DUEL_SCENE)
	EditorInterface.get_resource_filesystem().scan()
	await t.files_ready()
	await _check_one_setting()
	await _check_two_settings()
	await _check_rate()
	await _check_refusals()
	t.done()


func _ask(params: Dictionary) -> Dictionary:
	var result: Dictionary = await t.ask("lab_tune", {"scene": "res://duel.tscn", "seconds": 11, "events": [], "wait_s": 45}.merged(params, true), 90000)
	# A slow computer needs more than one wait: ask again, as the note says.
	for again in 3:
		if result.get("status") != "running": break
		result = await t.ask("lab_result", {"job": result.job, "wait_s": 45}, 90000)
	return result


func _check_one_setting() -> void:
	# Six hits of 5 or more in six seconds: only 6.7 to 8 gives 40 in 6 hits.
	var result := await _ask({"games": 1, "tune": [{"node": ".", "property": "hero_damage", "min": 1, "max": 41}], "measure": {"length": {"node": ".", "property": "seconds"}}, "goal": {"measure": "length", "value": 6, "within": 0.1}})
	var best: Dictionary = result.get("best", [{}])[0]
	t.check("one setting is brought to the goal", result.get("verdict") == "reached" and best.value > 6.66 and best.value <= 8.0, result)
	t.check("the value of today and its result are told", best.get("was") == 5.0 and absf(result.before.result - 8.0) < 0.1, result.get("before"))
	t.check("few tries are needed", result.get("tries", 99) <= 14, result.get("tries"))
	t.check("the project keeps its settings", "hero_damage := 5.0" in FileAccess.get_file_as_string("res://duel.gd"), "")


func _check_two_settings() -> void:
	var result := await _ask({"games": 1, "tries": 24, "tune": [{"node": ".", "property": "beast_health", "min": 10, "max": 200}, {"node": ".", "property": "color", "min": 0, "max": 1}], "measure": {"length": {"node": ".", "property": "seconds"}}, "goal": {"measure": "length", "value": 3, "within": 0.1}})
	t.check("a setting that does nothing is told", result.get("verdict") == "reached" and "color" in result.get("idle_settings", "") and not result.best[0].has("no_effect"), result)
	t.check("a whole number stays whole", result.get("best", [{}])[0].get("value") is int and result.best[0].value > 10 and result.best[0].value <= 15, result.get("best"))


func _check_rate() -> void:
	# With luck, 50 points of life take about ten hits: near one chance in two.
	var result := await _ask({"games": 10, "tries": 16, "set": [{"node": ".", "property": "luck", "value": 0.8}], "expect": [{"node": ".", "property": "won", "value": true, "when": "end"}], "tune": [{"node": ".", "property": "beast_health", "min": 10, "max": 110}], "goal": {"pass_rate": 0.5, "within": 0.1}})
	t.check("a share of games won is reached", result.get("verdict") == "reached" and result.best[0].value > 35 and result.best[0].value < 65, result)
	t.check("the answer is checked on other games", result.has("on_other_games") and result.on_other_games.passed.ends_with("/10"), result.get("on_other_games"))


func _check_refusals() -> void:
	var asked := {"tune": [{"node": ".", "property": "speed", "min": 1, "max": 2}], "measure": {"length": {"node": ".", "property": "seconds"}}, "goal": {"measure": "length", "value": 3}, "games": 1}
	var result := await _ask(asked)
	t.check("a setting that does not exist is told", "has no speed" in str(result), result)
	result = await _ask(asked.merged({"goal": {"measure": "other", "value": 3}}, true))
	t.check("a goal without its measure is refused", "goal.measure" in str(result), result)
