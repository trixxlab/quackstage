extends SceneTree

const Evidence = preload("res://addons/dcc_mcp_godot/visual_evidence.gd")

func _init() -> void:
	var path := "res://evidence.png"
	var frame := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	frame.fill(Color.BLACK)
	frame.set_pixel(3, 5, Color.RED)
	var sha := Evidence.digest(frame.get_data())
	assert(Evidence.verify(path, sha) == "missing_png")
	assert(frame.save_png(path) == OK)
	assert(Evidence.verify(path, sha) == "verified")
	frame.set_pixel(3, 5, Color.GREEN)
	assert(frame.save_png(path) == OK)
	assert(Evidence.verify(path, sha) == "pixels_changed")
	assert(Evidence.verify("res://../outside.png", sha) == "invalid_path")
	var value := {"pictures":{"count":1, "integrity":"verified"}, "played":{"games":1,"failed":0}}
	assert(Evidence.blockers(value).is_empty())
	value.pictures.one_color = true
	value.played.failed = 1
	value.checks = [{"errors":1}]
	assert(Evidence.blockers(value) == ["play_failed","blank_capture","check_errors"])
	print("VISUAL_EVIDENCE_OK")
	quit()
