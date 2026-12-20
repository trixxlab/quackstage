extends SceneTree
# godot --headless --path <project with the addon> --script <absolute path to this file>
const Probe = preload("res://addons/dcc_mcp_godot/director_probe.gd")
var checks := 0
var failures := 0
var sent := []

func check(ok:bool, name:String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(name)

func _take(data:Dictionary) -> void:
	sent.append(data)

func _initialize() -> void:
	var probe := Probe.new()
	check(probe.window(120).count == 0, "empty")
	var now := 0
	probe.sample(now)
	for i in 150:
		now += (i+1)*1000
		probe.sample(now)
	var window := probe.window(500)
	check(window.count == 120, "bounded")
	check(window.frame_ms.front() == 31. and window.frame_ms.back() == 150., "ordered circular window")
	check(window.over_33ms == 117, "slow intervals")
	check(window.p95_ms == 144. and window.p99_ms == 149., "nearest rank")
	check(is_equal_approx(probe.window(3).fps,1000./149.), "last three")
	var down := {"frame":10,"type":"mouse_click","params":{"position":[300,280],"pressed":true}}
	var up := {"frame":15,"type":"mouse_click","params":{"position":[300,280],"pressed":false}}
	var move := {"frame":10,"type":"mouse_move","params":{"position":[300,280]}}
	down.params.button=1.0
	up.params.button=1.0
	var invalid := down.duplicate(true)
	invalid.params.button=1.5
	check(probe.schedule([invalid,up],0,1).has("error"), "fractional button")
	var far := up.duplicate(true)
	far.frame=3000
	for bad in [[],[down],[up],[down,down,up],[down,far],[up,move],[true],[{"frame":1,"params":{}}]]:
		check(probe.schedule(bad, 50, 1).has("error"), "reject invalid sequence")
	check(probe.schedule([move,down,up],50,1).state == "scheduled","accept")
	check(probe.schedule([move],50,1).has("error"), "mutual exclusion")
	move.params.position[0] = 17
	for i in range(50,56):
		probe.advance(i,1,_take)
	check(sent.size() == 2 and sent[0].position[0] == 300, "snapshot and first frame")
	probe.advance(56,1,_take)
	check(sent.size() == 3 and not sent[2].pressed, "release")
	check(probe.status().offsets == [0,0,5] and probe.status().state == "completed", "timing")
	probe.schedule([down,up],57,1)
	probe.advance(58,1,_take)
	probe.advance(59,2,_take)
	check(probe.status().state == "scene_changed" and sent.back().position == [-1,-1] and not sent.back().pressed,"release on cancellation")
	print("DIRECTOR_SMOKE checks=",checks," failures=",failures)
	quit(int(failures>0))
