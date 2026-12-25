extends "res://addons/dcc_mcp_godot/lab_player.gd"
# Reads the project in a hidden process, so that the editor never waits and a
# file that crashes Godot cannot take it down. checkup.gd starts it, once for
# the present project and once for the older version it is compared with.

const AREAS := {
	"code": "res://addons/dcc_mcp_godot/check_code.gd",
	"release": "res://addons/dcc_mcp_godot/check_release.gd",
	"models": "res://addons/dcc_mcp_godot/check_models.gd",
	"animations": "res://addons/dcc_mcp_godot/check_animations.gd",
}


func _initialize() -> void:
	if not _result.is_empty(): return
	var check = load(AREAS[_job.area]).new()
	check.job = _job
	check.log_capture = _log
	check.stop_ms = Time.get_ticks_msec() + int(_job.work_ms)
	check.run()
	_extra = {"findings": check.findings, "facts": check.facts}
	_finish("passed", {})
