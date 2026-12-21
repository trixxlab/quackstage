extends SceneTree
# Run in a disposable project with the add-on copied under res://addons/.
const Session = preload("res://addons/dcc_mcp_godot/director_session.gd")
const Peer = preload("res://addons/dcc_mcp_godot/runtime_peer.gd")
const Metrics = preload("res://addons/dcc_mcp_godot/director_metrics.gd")
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var scene := Node.new()
	scene.name = "Fixture"
	root.add_child(scene)
	current_scene = scene
	_fixture(scene)
	var session := Session.new()
	_stats(session, scene)
	_inventory(session, scene)
	await _runtime()
	print("DIRECTOR_SESSION checks=", checks, " failures=", failures)
	scene.free()
	quit(1 if failures else 0)

func _stats(s: Session, scene: Node) -> void:
	var constant := Metrics.summarize([45.,45.,45.,45.,45.])
	check(constant.stutters == 0 and constant.over_budget == 5, "sustained load separated from spikes")
	check(constant.median_abs_deviation_ms == 0. and constant.max_consecutive_misses == 5, "constant intervals")
	for bad in [null, [], {}, {"op":2}, {"op":"shell"}, {"op":"begin","fps":INF},
			{"op":"begin","samples":1201},{"op":"begin","samples":4.1},{"op":"begin","warmup":-1},
			{"op":"begin","label":"line\nbreak"},{"op":"begin","other":1},{"op":"stop"},
			{"op":"mark","label":"no active session"},{"op":"report"},{"op":"export","path":"elsewhere"},
			{"op":"inventory","root":"../x"},{"op":"inventory","root":"/root"},
			{"op":"inventory","root":"%Other"},{"op":"inventory","root":"Child:resource"},
			{"op":"inventory","nodes":10000},{"op":"inventory","budget_ms":100}]:
		check(s.request(bad,scene).has("__error__"), "bad request " + str(bad))
	check(s.request({"op":"begin","samples":6.0,"warmup":1,"label":"walk"},scene).state=="recording","begin")
	check(s.request({"op":"begin"},scene).has("__error__"),"no accidental reset")
	check(s.request({"op":"export"},scene).has("__error__"),"incomplete export")
	s.sample(0,0,1)
	s.sample(300000,1,1)
	s.sample(300000,1,1)
	s.sample(310000,2,1)
	s.sample(320000,3,1)
	check(s.request({"op":"mark","label":"landing"},scene).markers==2,"mark")
	s.sample(380000,4,1)
	s.sample(400000,5,1)
	s.sample(410000,6,2)
	s.sample(420000,7,2)
	s.sample(820000,8,2)
	check(not s.active and s.status().count == 6 and s.status().clock_discontinuities==1,"auto stop")
	var report := s.request({"op":"report","limit":2},scene)
	check(report.rows.size()==2 and report.next==2,"page")
	check(report.rows[0][0]==2 and report.rows[0][2]==10.,"warmup excluded")
	check(report.summary.p95_ms==60. and report.summary.p50_ms==10.,"nearest rank")
	check(report.summary.over_budget==2 and report.summary.stutters==1,"stutter count")
	check(report.summary.max_consecutive_misses==2,"over budget streak")
	check(report.worst_stutters[0].index==2 and report.worst_stutters[0].marker==1,"event association")
	check(report.markers[2].kind=="scene" and report.segments.size()==3,"scene boundary")
	check(absf(report.summary.fps-50.)<.001,"weighted fps")
	report.rows[0][0] = 9999
	report.markers[1].label = "mutated"
	var fresh := s.request({"op":"report"},scene)
	check(fresh.rows[0][0]==2 and fresh.markers[1].label=="landing","immutable snapshot")
	check(s.request({"op":"report","offset":4},scene).next==-1,"last page")
	check(s.request({"op":"report","offset":7},scene).has("__error__"),"offset rejected")
	ProjectSettings.set_setting("dcc_mcp/director/allow_export", false)
	check(s.request({"op":"export"},scene).has("__error__"),"local export disabled")
	ProjectSettings.set_setting("dcc_mcp/director/allow_export", true)
	var stored := s.request({"op":"export"},scene)
	check(stored.has("file") and stored.file.begins_with("user://director-"),"fixed destination")
	if stored.has("file"):
		var export_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(stored.file))
		check(export_data.schema=="director.session.v1" and export_data.rows.size()==6, "JSON round trip")
		check(export_data.columns.size()==export_data.rows.front().size(), "column contract")
		print("DIRECTOR_EXPORT ", stored.file)
		check(s.request({"op":"export"},scene).file==stored.file,"export is idempotent")
	s.request({"op":"begin","samples":1200},scene)
	for i in 72:
		s.request({"op":"mark","label":"phase "+str(i)},scene)
	for i in 1202:
		s.sample(5000000+i*16000,i,2)
	check(s.status().count==1200 and s.status().markers==64 and s.status().markers_dropped==9,"bounds")
	check(s.request({"op":"report"},scene).rows.size()==120,"bounded reply")
	s.request({"op":"begin"},scene)
	check(s.request({"op":"stop"},scene).state=="stopped","early stop")
	check(s.request({"op":"report"},scene).summary.count==0,"empty report")

func _fixture(scene: Node) -> void:
	var world := Node3D.new()
	world.name = "World"
	scene.add_child(world)
	var body := RigidBody3D.new()
	body.linear_velocity = Vector3(3,4,0)
	var collision := CollisionShape3D.new()
	collision.shape = SphereShape3D.new()
	body.add_child(collision)
	world.add_child(body)
	var area := Area2D.new()
	area.collision_layer = 0
	scene.add_child(area)
	var cpu := CPUParticles2D.new()
	cpu.amount = 37
	cpu.emitting = true
	scene.add_child(cpu)
	var gpu := GPUParticles3D.new()
	gpu.amount = 100
	gpu.amount_ratio = .5
	gpu.emitting = true
	gpu.process_material = ParticleProcessMaterial.new()
	gpu.set_draw_pass_mesh(0,QuadMesh.new())
	world.add_child(gpu)
	var shader := Shader.new()
	shader.code = "shader_type spatial; void fragment(){ ALBEDO = vec3(1.0); }"
	var material := ShaderMaterial.new()
	material.shader = shader
	for i in 3:
		var shape := MeshInstance3D.new()
		shape.mesh = BoxMesh.new()
		shape.material_override = material if i < 2 else material.duplicate(false)
		world.add_child(shape)
	var batches := MultiMeshInstance3D.new()
	batches.multimesh = MultiMesh.new()
	batches.multimesh.mesh = QuadMesh.new()
	batches.multimesh.instance_count = 64
	batches.multimesh.visible_instance_count = 42
	world.add_child(batches)

func _inventory(s: Session, scene: Node) -> void:
	var data := s.request({"op":"inventory","budget_ms":20},scene)
	print("DIRECTOR_INVENTORY ",JSON.stringify(data))
	check(not data.truncated and data.physics.total==2 and data.physics.areas==1,"inventory bodies and areas")
	check(data.physics.rigid==1 and data.physics.shapes==1 and data.physics.without_shape==1,"collision shapes")
	check(data.physics.no_layers==1 and data.physics.layers["1"]==1,"layers")
	check(data.physics.max_speed_3d==5.,"body speed")
	check(data.particles.total==2 and data.particles.gpu==1 and data.particles.cpu==1,"particles")
	check(data.particles.configured==137 and data.particles.emitting_capacity==87,"emitting capacity")
	check(data.render.shader_materials==2 and data.render.shaders==1,"shared shaders")
	check(data.render.multimesh_instances==42,"visible instance range")
	check(not JSON.stringify(data).contains("ALBEDO"),"no shader source")
	var child := s.request({"op":"inventory","root":"World","examples":0},scene)
	check(child.physics.total==1 and child.physics.examples.is_empty(),"subtree and counts only")
	var partial := s.request({"op":"inventory","nodes":2},scene)
	check(partial.truncated and partial.visited==2 and partial.node_limit_hit,"explicit partial")

func _runtime() -> void:
	ProjectSettings.set_setting("dcc_mcp/director/enabled",false)
	var disabled := Peer.new()
	root.add_child(disabled)
	check(not disabled._execute("get_runtime_status",{}).has("director"),"disabled runtime status")
	check(not disabled._execute("run_stress_test",{"director":{"op":"begin"}}).has("director"),"disabled bridge")
	disabled.free()
	ProjectSettings.set_setting("dcc_mcp/director/enabled",true)
	var peer := Peer.new()
	root.add_child(peer)
	var start := peer._execute("run_stress_test",{"director":{"op":"begin","samples":120,"warmup":5,"label":"fixture"}})
	check(start.director.state=="recording","bridge begin")
	for i in 130:
		await process_frame
		if i==64:
			peer._execute("run_stress_test",{"director":{"op":"mark","label":"second half"}})
	var status := peer._execute("get_runtime_status",{})
	check(status.director.session.state=="complete" and status.director.session.count==120,"real process intervals")
	var result := peer._execute("run_stress_test",{"director":{"op":"report"}})
	check(result.director.rows.size()==120 and result.director.summary.duration_ms>0.,"bridge duration")
	check(peer._execute("get_test_report",{})==result,"retrieve previous report")
	check(peer._execute("run_stress_test",{"frames":2}).window.count==2,"legacy window")
	check(peer._execute("run_stress_test",{"director":{"op":"inventory"}}).director.physics.total==2,"runtime scene inventory")
	var export_result := peer._execute("run_stress_test",{"director":{"op":"export"}})
	check(export_result.director.count==120,"runtime export")
	print("DIRECTOR_LIVE ",export_result.director.file)
	peer.free()
