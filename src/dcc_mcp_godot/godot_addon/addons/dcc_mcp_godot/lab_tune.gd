@tool
extends RefCounted
# Looks for the settings that bring the game to a goal: "sixty runs out of a
# hundred succeed", "the first level lasts ninety seconds". Every try plays the
# same seeds, so that two tries differ by their settings and by nothing else.

const Scenario = preload("res://addons/dcc_mcp_godot/lab_scenario.gd")

const MAX_SETTINGS := 4
const MAX_GAMES := 400
const USUAL_TRIES := 30
const MAX_TRIES := 80
const ROUNDS := 6
const MAX_SHOWN := 12
# Other games than those it was tuned on, to be sure of the answer.
const FRESH_SEEDS := 1000


static func parse(params: Dictionary) -> Dictionary:
	var scenario := Scenario.parse(params)
	if scenario.has("error"): return scenario
	var given = params.get("tune", [])
	if not given is Array or given.is_empty() or given.size() > MAX_SETTINGS: return {"error": "tune must be a list of 1 to %d settings" % MAX_SETTINGS}
	var settings := []
	for index in given.size():
		var item = given[index]
		if not item is Dictionary or not item.has_all(["node", "property", "min", "max"]): return {"error": "tune[%d] needs node, property, min and max" % index}
		for name in ["min", "max", "step"]:
			if item.has(name) and not (item[name] is float or item[name] is int): return {"error": "tune[%d].%s must be a number" % [index, name]}
		if item.min >= item.max: return {"error": "tune[%d]: min must be below max" % index}
		settings.append({"node": str(item.node), "property": str(item.property), "min": float(item.min), "max": float(item.max), "step": float(item.get("step", 0))})
	var goal = params.get("goal")
	if not goal is Dictionary: return {"error": "goal must be {measure, value}, {measure, best: max or min} or {pass_rate}"}
	var value := {}
	if goal.has("pass_rate"):
		if scenario.expect.is_empty(): return {"error": "goal.pass_rate needs rules in expect: they say what a success is"}
		if not (goal.pass_rate is float or goal.pass_rate is int) or goal.pass_rate < 0 or goal.pass_rate > 1: return {"error": "goal.pass_rate must be between 0 and 1"}
		value = {"kind": "rate", "value": float(goal.pass_rate)}
	elif not scenario.measure.has(goal.get("measure")): return {"error": "goal.measure must be the name of one of the measures"}
	elif goal.get("value") is float or goal.get("value") is int: value = {"kind": "near", "measure": goal.measure, "value": float(goal.value)}
	elif goal.get("best") in ["max", "min"]: value = {"kind": goal.best, "measure": goal.measure}
	else: return {"error": "goal needs value, or best: max or min"}
	value.within = float(goal.get("within", 0.04 if value.kind == "rate" else absf(value.get("value", 0.0)) * 0.03))
	var seeds: int = scenario.seeds.size()
	var tries := clampi(int(params.get("tries", USUAL_TRIES)), 4, MAX_TRIES)
	@warning_ignore("integer_division")
	scenario.merge({"settings": settings, "goal": value, "tries": mini(tries, MAX_GAMES / seeds - 2 - 2 * settings.size())}, true)
	return scenario


static func run(lab, current: Dictionary) -> Dictionary:
	var wanted: Dictionary = current.scenario
	var settings: Array = wanted.settings
	current.max_games = MAX_GAMES
	var version: Dictionary = await lab._present(current)
	if version.has("problem"): return version
	for index in settings.size(): wanted.measure["setting %d" % index] = {"node": settings[index].node, "property": settings[index].property, "how": "first"}
	var search := Search.new(lab, current, version)
	# The game as it is: where it stands, and what its settings are today.
	var today: Dictionary = (await search.play([[]]))[0]
	if today.has("problem"): return {"problem": today.problem}
	if current.status != "running": return {}
	for index in settings.size():
		var now = today.measures.get("setting %d" % index)
		if now == null: return {"problem": "Nothing to tune: %s has no %s" % [settings[index].node, settings[index].property]}
		if not (now is float or now is int): return {"problem": "%s of %s is not a number" % [settings[index].property, settings[index].node]}
		settings[index].now = now
		settings[index].whole = search.whole[index]
	lab._step(current, "spread")
	await search.spread()
	for turn in ROUNDS:
		if search.is_over(): break
		lab._step(current, "refine")
		await search.refine(turn)
	if current.status != "running": return {}
	if search.best.is_empty():
		var reason := ""
		for item in search.tries: reason = str(item.get("problem", item.get("broken", reason)))
		return {"problem": "No try could be measured. %s" % (reason if not reason.is_empty() else "The measure was never found in the game")}
	lab._step(current, "check_best")
	var value: Dictionary = await search.conclude()
	value.before = today.shown
	return value


class Search extends RefCounted:
	var lab
	var current: Dictionary
	var version: Dictionary
	var wanted: Dictionary
	var settings: Array
	var goal: Dictionary
	var tries: Array[Dictionary] = []
	var best := {}
	var whole := []


	func _init(the_lab, the_current: Dictionary, the_version: Dictionary) -> void:
		lab = the_lab
		current = the_current
		version = the_version
		wanted = current.scenario
		settings = wanted.settings
		goal = wanted.goal


	func is_over() -> bool:
		return current.status != "running" or tries.size() >= wanted.tries or (best.has("gap") and best.gap <= goal.within and goal.kind in ["rate", "near"])


	# Play each list of values on every seed. An empty list changes nothing.
	func play(candidates: Array, first_seed := 0) -> Array:
		var plays := []
		for values: Array in candidates:
			var changes := []
			for index in values.size(): changes.append({"node": settings[index].node, "property": settings[index].property, "value": values[index]})
			for number in wanted.seeds:
				var game: Dictionary = lab._play_of(wanted, version, number + first_seed)
				game.set = wanted.set + changes
				plays.append(game)
		var results: Array = await lab._games(current, plays)
		var answers := []
		var count: int = wanted.seeds.size()
		for index in candidates.size(): answers.append(_judge(candidates[index], results.slice(index * count, (index + 1) * count)))
		return answers


	func _judge(values: Array, results: Array) -> Dictionary:
		var answer := {"values": values, "gap": INF, "measures": {}, "shown": {}}
		var passed := 0
		var found := []
		for result: Dictionary in results:
			if result.status in ["invalid", "error"]: answer.problem = result.failure.message
			if result.status == "passed": passed += 1
			answer.measures.merge(result.get("measures", {}))
			var broken: bool = result.status == "failed" and result.failure.kind != "expect"
			if broken: answer.broken = result.failure.message
			var measured = result.get("measures", {}).get(goal.get("measure", ""))
			# A game that ends early still counts for a rate, not for a measure.
			if result.status == "passed" and (measured is float or measured is int): found.append(float(measured))
		if whole.is_empty():
			for index in settings.size(): whole.append(answer.measures.get("setting %d" % index) is int)
		answer.rate = passed / float(maxi(1, results.size()))
		if goal.kind == "rate":
			answer.score = answer.rate
			answer.gap = absf(answer.rate - goal.value)
		elif found.size() * 2 >= results.size() and not found.is_empty():
			answer.score = found.reduce(func(sum, item): return sum + item) / found.size()
			answer.gap = {"near": absf(answer.score - goal.get("value", 0.0)), "max": -answer.score, "min": answer.score}[goal.kind]
			answer.apart = found.max() - found.min()
		answer.shown = {"result": snappedf(answer.score, 0.001) if answer.has("score") else null, "passed": "%d/%d" % [passed, results.size()]}
		if answer.has("apart") and answer.apart > 0: answer.shown.between_games = snappedf(answer.apart, 0.001)
		return answer


	func _keep(answers: Array) -> void:
		for answer: Dictionary in answers:
			tries.append(answer)
			if answer.gap < INF and (best.is_empty() or answer.gap < best.gap): best = answer


	# From shares of each range to values a person would write.
	func _values(point: Array) -> Array:
		var values := []
		for index in settings.size():
			var item: Dictionary = settings[index]
			var value: float = lerpf(item.min, item.max, clampf(point[index], 0.0, 1.0))
			var step: float = item.step if item.step > 0 else (1.0 if whole[index] else pow(10.0, floorf(log(item.max - item.min) / log(10.0)) - 2.0))
			value = clampf(item.min + roundf((value - item.min) / step) * step if item.step > 0 else snappedf(value, step), item.min, item.max)
			values.append(roundi(value) if whole[index] else value)
		return values


	func _share(values: Array) -> Array:
		return range(settings.size()).map(func(index): return (values[index] - settings[index].min) / (settings[index].max - settings[index].min))


	func _try(points: Array) -> void:
		var fresh := []
		for point: Array in points:
			var values := _values(point)
			if values in fresh or tries.any(func(item): return item.values == values): continue
			if tries.size() + fresh.size() < wanted.tries: fresh.append(values)
		if not fresh.is_empty(): _keep(await play(fresh))


	func spread() -> void:
		var points := []
		if settings.size() == 1:
			for index in 7: points.append([index / 6.0])
		else:
			points.append(_middle())
			for index in mini(4 + 5 * settings.size(), ceili(wanted.tries * 0.6)):
				var point := []
				for axis in settings.size(): point.append(_even(index + 1, [2, 3, 5, 7][axis]))
				points.append(point)
		await _try(points)


	func _middle() -> Array:
		return settings.map(func(_item): return 0.5)


	# Fills a range evenly, whatever the number of points.
	static func _even(index: int, base: int) -> float:
		var value := 0.0
		var share := 1.0 / base
		while index > 0:
			value += share * (index % base)
			@warning_ignore("integer_division")
			index /= base
			share /= base
		return value


	func refine(turn: int) -> void:
		if best.is_empty(): return
		var center := _share(best.values)
		var points := []
		if settings.size() == 1: points = _between(center[0])
		else:
			var reach := 0.3 * pow(0.55, turn)
			for axis in settings.size():
				for side in [-1.0, 1.0]:
					var point := center.duplicate()
					point[axis] = clampf(center[axis] + side * reach, 0.0, 1.0)
					points.append(point)
			# On both sides of the goal: aim at the crossing.
			if goal.kind in ["rate", "near"]:
				var across := tries.filter(func(other): return other.has("score") and (other.score - goal.value) * (best.score - goal.value) < 0)
				across.sort_custom(func(left, right): return left.gap < right.gap)
				for other in across.slice(0, 3):
					var share: float = (goal.value - best.score) / (other.score - best.score)
					var there := _share(other.values)
					points.push_front(range(center.size()).map(func(axis): return lerpf(center[axis], there[axis], share)))
		await _try(points)


	# With one setting, look between the best try and its neighbours.
	func _between(center: float) -> Array:
		var shares := []
		for item in tries: shares.append([_share(item.values)[0], item.get("score")])
		shares.sort()
		var at := 0
		for index in shares.size():
			if absf(shares[index][0] - center) < 1e-6: at = index
		var points := []
		for other in [at - 1, at + 1]:
			if other < 0 or other >= shares.size(): continue
			var share := 0.5
			if goal.kind in ["rate", "near"] and shares[other][1] != null and shares[at][1] != null and (shares[other][1] - goal.value) * (shares[at][1] - goal.value) < 0: share = clampf((goal.value - shares[at][1]) / (shares[other][1] - shares[at][1]), 0.1, 0.9)
			points.append([lerpf(center, shares[other][0], share)])
			points.append([lerpf(center, shares[other][0], share * 0.5)])
		return points


	func conclude() -> Dictionary:
		# Each setting alone, from one end to the other, around the best try.
		var ends := []
		for index in settings.size():
			for end in ["min", "max"]:
				var values: Array = best.values.duplicate()
				values[index] = roundi(settings[index][end]) if whole[index] else settings[index][end]
				ends.append(values)
		var sides := await play(ends)
		var again: Dictionary = (await play([best.values], FRESH_SEEDS))[0]
		if current.status != "running": return {}
		var scores := tries.filter(func(item): return item.has("score")).map(func(item): return item.score)
		var range_of: float = scores.max() - scores.min()
		var found := []
		var idle := []
		for index in settings.size():
			var low: Dictionary = sides[index * 2]
			var high: Dictionary = sides[index * 2 + 1]
			var effect: float = absf(high.score - low.score) if low.has("score") and high.has("score") else INF
			# In between, it may still do something at one end only.
			for side in [low, high]:
				if side.has("score"): effect = maxf(effect, absf(side.score - best.score))
			var item := {"node": settings[index].node, "property": settings[index].property, "value": best.values[index], "was": settings[index].now, "at_min": low.shown.result, "at_max": high.shown.result}
			if effect <= maxf(range_of * 0.02, 1e-6):
				item.no_effect = true
				idle.append(settings[index].property)
			found.append(item)
		var reached: bool = goal.kind in ["max", "min"] or best.gap <= goal.within
		var value := {
			"verdict": "no_effect" if idle.size() == settings.size() else ("reached" if reached else "closest"),
			"best": found, "goal": goal, "result": best.shown, "on_other_games": again.shown, "tries": tries.size(),
		}
		var ranked: Array = tries.filter(func(item): return item.gap < INF)
		ranked.sort_custom(func(left, right): return left.gap < right.gap)
		value.closest_tries = ranked.slice(0, MAX_SHOWN).map(func(item): return {"values": item.values, "result": item.shown.result})
		if not idle.is_empty(): value.idle_settings = "These settings change nothing here: %s" % ", ".join(idle)
		# Not the goal but what was just found: does it hold elsewhere?
		if again.has("score") != best.has("score") or (again.has("score") and absf(again.score - best.score) > maxf(goal.within * 2.0, 0.15 if goal.kind == "rate" else absf(best.score) * 0.1)): value.unsure = "Other games give another result: play more of them with `games`."
		value.note = "Nothing was changed in the project: write these values where they belong."
		return value
