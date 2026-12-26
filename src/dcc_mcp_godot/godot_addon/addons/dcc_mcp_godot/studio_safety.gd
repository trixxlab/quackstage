@tool
extends RefCounted
# Says what a request can touch, so that Director Studio knows when to ask.
#
#   read   looks at the project or the game, or only moves the editor's focus
#   game   acts on the running game; nothing in the project changes
#   write  changes the project in a way that a checkpoint can bring back
#   risky  deletes, touches many files, changes the project setup or runs code
#
# This is a guard against mistakes, not a sandbox: a script written with a
# "write" tool runs as soon as the game or the editor loads it.
# tests/test_studio_contract.py fails when a published tool is missing here.

const READ := "read"
const GAME := "game"
const WRITE := "write"
const RISKY := "risky"
const ORDER := [READ, GAME, WRITE, RISKY]

# Bookkeeping of the adapter itself. It says nothing about what the AI does.
const HIDDEN := [
	"context.snapshot", "get_export_job_context", "get_project_test_context",
	"get_csharp_build_context", "verify_addon_integrity", "reserve_typed_action",
	"finalize_typed_action", "rollback_typed_action",
]

const READS := [
	"context.snapshot", "project.inspect", "scene.inspect", "assets.refresh",
	"roguelike.validate_prototype", "get_export_job_context", "get_project_test_context",
	"get_csharp_build_context", "verify_addon_integrity",
	"analyze_scene_complexity", "analyze_signal_flow", "find_unused_resources",
	"get_project_statistics", "list_animations", "get_animation_info",
	"get_animation_tree_structure", "get_audio_bus_layout", "get_audio_info",
	"find_nodes_by_type", "find_signal_connections", "find_node_references",
	"get_scene_dependencies", "find_script_references", "detect_circular_dependencies",
	"csg_get_info", "list_csharp_scripts", "read_csharp_script", "get_editor_errors",
	"get_editor_screenshot", "capture_target_screenshot", "render_scene_preview",
	"get_game_screenshot", "get_signals", "get_output_log", "get_editor_selection",
	"list_export_presets", "get_export_info", "read_project_file", "search_project_files",
	"get_class_info", "gridmap_get_cell", "gridmap_get_used_cells", "gridmap_library_items",
	"get_input_actions", "get_navigation_info", "get_node_properties", "get_node_groups",
	"find_nodes_in_group", "get_particle_info", "get_physics_layers", "get_collision_info",
	"get_performance_monitors", "get_editor_performance", "get_project_info",
	"get_filesystem_tree", "search_files", "get_project_settings", "uid_to_project_path",
	"project_path_to_uid", "read_resource", "get_resource_preview", "get_runtime_status",
	"get_game_scene_tree", "get_game_node_properties", "find_nodes_by_script",
	"get_autoload", "find_ui_elements", "wait_for_node", "find_nearby_nodes",
	"get_scene_tree", "get_scene_file_content", "list_scripts", "read_script",
	"get_open_scripts", "search_in_files", "read_shader", "get_shader_params",
	"assert_node_state", "assert_screen_text", "compare_screenshots", "get_test_report",
	"get_theme_info", "visual_shader_get_graph", "tilemap_get_cell", "tilemap_get_info",
	"tilemap_get_used_cells", "query_navigation_path", "validate_script",
	"batch_get_properties", "monitor_properties", "clear_output", "scan_project_files",
	"open_scene", "set_editor_selection", "list_checkpoints", "lab_result", "list_bricks",
	"work_receipt",
]

const GAMES := [
	"lab_play", "lab_find_cause", "lab_compare", "lab_try_variants", "lab_cancel",
	"lab_tune", "check_project", "check_world", "check_interface",
	"play_scene", "stop_scene", "simulate_key", "simulate_mouse_click",
	"simulate_mouse_move", "simulate_action", "simulate_sequence", "set_game_node_property",
	"capture_frames", "cancel_capture_frames", "start_recording", "stop_recording",
	"replay_recording", "click_button_by_text", "navigate_to", "move_to",
	"execute_game_script", "run_test_scenario", "run_stress_test", "commit_typed_action",
	"reserve_typed_action", "finalize_typed_action", "rollback_typed_action",
]

const WRITES := [
	"repair_model", "add_brick", "compose_music", "make_sounds",
	"project.write_script", "scene.create_node", "scene.set_property", "scene.save",
	"create_animation", "add_animation_track", "set_animation_keyframe",
	"create_animation_tree", "set_tree_parameter", "add_state_machine_state",
	"remove_state_machine_state", "add_state_machine_transition",
	"remove_state_machine_transition", "set_blend_tree_node", "apply_animation_preset",
	"transition_animation_state", "add_audio_player", "add_audio_bus",
	"add_audio_bus_effect", "set_audio_bus", "batch_set_property", "batch_execute",
	"camera_2d_configure", "csg_create", "csg_set_operation", "csg_bake",
	"create_csharp_script", "attach_csharp_script", "edit_csharp_script", "reload_plugin",
	"write_project_file", "reimport_project_file", "gridmap_set_item", "gridmap_fill",
	"set_input_action", "setup_navigation_region", "setup_navigation_agent",
	"bake_navigation_mesh", "set_navigation_layers", "add_node", "duplicate_node",
	"move_node", "update_property", "add_resource", "assign_ui_texture",
	"set_anchor_preset", "rename_node", "connect_signal", "disconnect_signal",
	"set_node_groups", "create_particles", "set_particle_material",
	"set_particle_color_gradient", "apply_particle_preset", "setup_physics_body",
	"setup_collision", "set_physics_layers", "add_raycast", "create_resource",
	"edit_resource", "add_autoload", "add_mesh_instance", "setup_camera_3d",
	"setup_lighting", "setup_environment", "add_gridmap", "set_material_3d",
	"create_scene", "add_scene_instance", "save_scene", "create_script", "edit_script",
	"attach_script", "create_fire_vfx", "create_shader", "edit_shader",
	"assign_shader_material", "set_shader_param", "test_run", "create_theme",
	"set_theme_color", "set_theme_constant", "set_theme_font_size", "set_theme_stylebox",
	"tilemap_set_cell", "tilemap_fill_rect", "install_combat_vfx_library",
	"create_combat_vfx", "create_dynamic_fire_vfx", "create_spell_projectile",
	"create_spellcasting_demo", "visual_shader_create", "visual_shader_add_node",
	"visual_shader_connect",
]

# The value names the reason shown to the person who has to decide.
const RISKS := {
	"debug_snapshot": "code",
	"delete_node": "delete",
	"delete_scene": "delete",
	"remove_animation": "delete",
	"remove_brick": "delete",
	"tilemap_clear": "delete",
	"gridmap_clear": "delete",
	"remove_autoload": "setup",
	"set_project_setting": "setup",
	"assets.set_plugin_enabled": "setup",
	"reload_project": "unsaved",
	"move_project_file": "references",
	"rename_project_file": "references",
	"cross_scene_set_property": "many",
	"roguelike.create_prototype": "many",
	"export_project": "outside",
	"execute_editor_script": "code",
}


static func short_name(method: String) -> String:
	return method.trim_prefix("capability.")


static func is_hidden(method: String) -> bool:
	return short_name(method) in HIDDEN


static func level(method: String, params: Dictionary) -> String:
	var name := short_name(method)
	if name in RISKS: return RISKY
	if name == "repair_model": return WRITE if params.has("save_as") else GAME
	if name in READS: return READ
	if name in GAMES: return GAME
	if name == "batch_execute":
		var highest := WRITE
		for step in _steps(params):
			var step_level := level(step, {})
			if ORDER.find(step_level) > ORDER.find(highest): highest = step_level
		return highest
	if name in WRITES: return WRITE
	return RISKY


static func reason(method: String, params: Dictionary) -> String:
	var name := short_name(method)
	if name == "batch_execute":
		for step in _steps(params):
			if step in RISKS: return RISKS[step]
	if name in RISKS: return RISKS[name]
	if name == "repair_model": return "write"
	if name == "lab_try_variants" and params.get("variants") is Array:
		for variant in params.variants:
			if variant is Dictionary and not variant.get("edits", []).is_empty(): return "variant"
	return "write" if name in WRITES else "unknown"


static func _steps(params: Dictionary) -> Array[String]:
	var names: Array[String] = []
	var commands = params.get("commands", [])
	if commands is Array:
		for item in commands:
			if item is Dictionary: names.append(str(item.get("command", "")))
	return names
