@tool
extends EditorPlugin

const Commands = preload("res://addons/dcc_mcp_godot/commands.gd")
const ClientConfigPanel = preload("res://addons/dcc_mcp_godot/client_config.gd")
const Studio = preload("res://addons/dcc_mcp_godot/studio.gd")
const StudioPanel = preload("res://addons/dcc_mcp_godot/studio_panel.gd")
const StudioText = preload("res://addons/dcc_mcp_godot/studio_text.gd")
const RUNTIME_AUTOLOAD_NAME := "DccMcpRuntimePeer"
const RUNTIME_AUTOLOAD_PATH := "res://addons/dcc_mcp_godot/runtime_peer.gd"
const BOOTSTRAP_STATUS_PATH := "res://.godot/dcc_mcp_godot_bootstrap.json"
const HIDE_WINDOW_ENV := "DCC_MCP_GODOT_HIDE_WINDOW"
const HIDE_WINDOW_ARG := "--dcc-mcp-hide-window"
const BRIDGE_TOKEN_ENV := "DCC_MCP_GODOT_BRIDGE_TOKEN"
const BRIDGE_TOKEN_FILE_ENV := "DCC_MCP_GODOT_BRIDGE_TOKEN_FILE"
const BRIDGE_TOKEN_HELLO_FIELD := "auth_token"
const PREVIEW_REQUEST_TIMEOUT_MS := 20000
const MENU_ICON_PATH := "res://addons/dcc_mcp_godot/quackstage.svg"
const MENU_PLUGIN_STATUS_ID := 1
const MENU_BRIDGE_STATUS_ID := 2
const MENU_RECONNECT_ID := 3
const MENU_CLIENT_CONFIG_ID := 4
const MENU_UPDATE_ID := 5
const MENU_STUDIO_ID := 6
const MENU_STOP_ID := 7
# In-editor update is a pointer, not an updater: it opens the documented CLI
# upgrade path. Live verification stays fail-closed in the Python lifecycle.
const UPDATE_GUIDE_URL := "https://github.com/trixxlab/quackstage/blob/main/install.md#upgrade"

const STATUS_INSTALLED := "Installed"
const STATUS_CONNECTING := "Connecting"
const STATUS_CONNECTED := "Connected"

const STATUS_COLOR_INSTALLED := Color("6ed49a")
const STATUS_COLOR_CONNECTING := Color("f0b35b")
const STATUS_COLOR_CONNECTED := Color("6ed49a")
const STATUS_COLOR_STOPPED := Color("ff7a7a")

# Bound complete UTF-8 JSON messages independently of semantic text limits.
# Reserve framing/queue space instead of making the socket buffers unbounded.
const MAX_BRIDGE_MESSAGE_BYTES := 1048576
const BRIDGE_BUFFER_BYTES := 2097152
const BRIDGE_MESSAGE_TOO_LARGE := -32005

# A game stopped in the debugger still answers messages, so it can be read. It
# runs no frame, so anything else would wait until the caller's timeout.
const READS_WHILE_STOPPED := [
	"get_runtime_status", "get_game_scene_tree", "get_game_node_properties",
	"batch_get_properties", "find_nodes_by_script", "get_autoload", "find_ui_elements",
	"get_performance_monitors", "get_test_report", "cancel_capture_frames",
]
const STOP_REPORT_TIMEOUT_MS := 500


class RuntimeDebugger extends EditorDebuggerPlugin:
	var owner

	func _init(plugin_owner) -> void:
		owner = plugin_owner

	func _has_capture(capture: String) -> bool:
		return capture == "dcc_mcp_godot"

	func _capture(message: String, data: Array, session_id: int) -> bool:
		if message == "dcc_mcp_godot:ready":
			owner._ready_sessions[session_id] = true
			return true
		if message == "dcc_mcp_godot:response" and not data.is_empty():
			owner._handle_runtime_response(data[0])
			return true
		if message == "dcc_mcp_godot:log" and data.size() == 2 and data[0] is Array:
			if owner._studio != null: owner._studio.receipt.game_logged(session_id, data[0])
			owner._handle_runtime_log(data[0], int(data[1]))
			return true
		return false

	func _setup_session(session_id: int) -> void:
		var session := get_session(session_id)
		session.started.connect(owner._on_game_started.bind(session_id))
		session.breaked.connect(owner._on_game_halted.bind(session_id))
		session.continued.connect(owner._on_game_continued.bind(session_id))
		session.stopped.connect(owner._on_game_closed.bind(session_id))

	func active_session_id() -> int:
		var sessions := get_sessions()
		for index in sessions.size():
			if sessions[index].is_active(): return index
		return -1

	func stop_tools(session_id: int) -> void:
		get_session(session_id).send_message("dcc_mcp_godot:stop_tools", [])

	func request_log(session_id: int) -> void:
		get_session(session_id).send_message("dcc_mcp_godot:flush_log", [])

	func send_request(request_id, action: String, params: Dictionary) -> bool:
		var session_id := active_session_id()
		# A game that has just started loses what it is sent before it is ready.
		if session_id < 0 or not owner._ready_sessions.has(session_id):
			return false
		owner._runtime_requests[request_id] = {"action": action, "session_id": session_id}
		get_session(session_id).send_message("dcc_mcp_godot:request", [{"id": request_id, "action": action, "params": params}])
		return true

var _socket := WebSocketPeer.new()
var _commands
var _hello_sent := false
var _next_reconnect_ms := 0
var _debugger
var _ready_sessions: Dictionary = {}
var _runtime_requests: Dictionary = {}
var _halted_sessions: Dictionary = {}
var _pending_guarded_commits: Dictionary = {}
var _pending_preview_request: Dictionary = {}
var _pending_target_capture_request: Dictionary = {}
var _pending_resource_preview_request: Dictionary = {}
var _menu_button: MenuButton
var _menu_popup: PopupMenu
var _client_config_panel: PanelContainer
var _studio
var _studio_panel: Control
var _studio_dock
var _last_menu_status := ""


func _enter_tree() -> void:
	_write_bootstrap_status("starting")
	_apply_unattended_window_mode()
	_commands = Commands.new(self)
	_commands.capabilities().start_log_capture()
	_setup_studio()
	_setup_menu()
	_debugger = RuntimeDebugger.new(self)
	add_debugger_plugin(_debugger)
	if not ProjectSettings.has_setting("autoload/%s" % RUNTIME_AUTOLOAD_NAME):
		add_autoload_singleton(RUNTIME_AUTOLOAD_NAME, RUNTIME_AUTOLOAD_PATH)
		ProjectSettings.save()
	set_process(true)
	_connect_bridge()
	_write_bootstrap_status("ready")


func _exit_tree() -> void:
	set_process(false)
	if _commands != null:
		_commands.capabilities().cancel_pending_preview()
		_commands.capabilities().cancel_pending_target_capture()
		_commands.capabilities().cancel_pending_resource_preview()
		_commands.capabilities().stop_log_capture()
	_teardown_studio()
	_teardown_menu()
	_pending_preview_request = {}
	_pending_target_capture_request = {}
	_pending_resource_preview_request = {}
	if _socket != null:
		_socket.close()
	if _debugger != null:
		remove_debugger_plugin(_debugger)
	_write_bootstrap_status("stopped")


func _apply_unattended_window_mode() -> void:
	# Unattended hosts render from a windowed editor instead of --headless,
	# which degrades Godot to rendering/dummy and cannot read back pixels.
	#
	# This is best-effort only. Measured on 4.7.2: the editor main window
	# reasserts its own visibility, so `root.visible = false` set here does not
	# stick, and Windows clamps an off-screen move back onto the monitor. The
	# mechanism that measurably removes the window from the interactive desktop
	# is launching the whole process on a private Windows desktop; see
	# `dcc-mcp-godot unattended`. Never minimize instead: under
	# gl_compatibility a minimized window reports success while rendering an
	# entirely black frame.
	if not _unattended_hide_requested(): return
	var tree := get_tree()
	if tree == null: return
	var root := tree.root
	if root == null: return
	# Never minimize instead of hiding: under gl_compatibility a minimized
	# window reports success while rendering an entirely black frame.
	root.visible = false


func _unattended_hide_requested() -> bool:
	if _truthy_env(HIDE_WINDOW_ENV): return true
	return OS.get_cmdline_user_args().has(HIDE_WINDOW_ARG)


func _truthy_env(name: String) -> bool:
	var raw := OS.get_environment(name).strip_edges().to_lower()
	return raw != "" and raw != "0" and raw != "false" and raw != "no"


# Mirror Python's tempfile candidate usability check: a nonempty path is only
# usable when the directory exists and can be written. A separately launched
# editor must skip an unset/nonexistent TMPDIR just like gettempdir() does,
# otherwise it derives a different token directory and never finds the file.
func _usable_temp_dir(path: String) -> bool:
	if path.is_empty() or not DirAccess.dir_exists_absolute(path): return false
	var probe := FileAccess.open(path.path_join(".dcc-mcp-tmp-probe"), FileAccess.WRITE)
	if probe == null: return false
	probe.close()
	DirAccess.remove_absolute(path.path_join(".dcc-mcp-tmp-probe"))
	return true


func _bridge_token() -> String:
	# Prefer an explicit token, then the owner-only token file shared by the
	# adapter. An empty file or missing path yields no token, which the bridge
	# rejects when it requires authentication.
	var explicit := OS.get_environment(BRIDGE_TOKEN_ENV).strip_edges()
	if not explicit.is_empty(): return explicit
	var path := OS.get_environment(BRIDGE_TOKEN_FILE_ENV).strip_edges()
	if path.is_empty():
		# Match Python's tempfile.gettempdir() candidate order: TMPDIR, TEMP,
		# TMP. The adapter publishes the exact path via the env var when
		# available, but a separately launched editor must derive the same
		# default or it silently reads no credential and fails to connect.
		var default_dir := OS.get_environment("TMPDIR")
		if not _usable_temp_dir(default_dir): default_dir = OS.get_environment("TEMP")
		if not _usable_temp_dir(default_dir): default_dir = OS.get_environment("TMP")
		# Mirror Python's tempfile candidate order and usability check: skipped
		# env vars fall through to the platform defaults, then the working dir.
		if not _usable_temp_dir(default_dir) and DirAccess.dir_exists_absolute("/tmp"): default_dir = "/tmp"
		if not _usable_temp_dir(default_dir) and DirAccess.dir_exists_absolute("/var/tmp"): default_dir = "/var/tmp"
		if not _usable_temp_dir(default_dir) and DirAccess.dir_exists_absolute("/usr/tmp"): default_dir = "/usr/tmp"
		if not _usable_temp_dir(default_dir): return ""
		# Python places the token in an owner-only, per-account subdirectory
		# because a bare /tmp is world-writable and its privacy check rejects it.
		# Mirror getpass.getuser()'s environment lookup order exactly.
		var account := OS.get_environment("LOGNAME")
		if account.is_empty(): account = OS.get_environment("USER")
		if account.is_empty(): account = OS.get_environment("LNAME")
		if account.is_empty(): account = OS.get_environment("USERNAME")
		if account.is_empty(): return ""
		var regex := RegEx.new()
		regex.compile("[^A-Za-z0-9_-]")
		var safe := regex.sub(account, "_", true)
		path = default_dir.path_join("dcc-mcp-godot-%s" % safe).path_join("bridge.token")
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return ""
	var token := file.get_as_text().strip_edges()
	file.close()
	return token


func _write_bootstrap_status(status: String, message := "") -> void:
	var directory_error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path("res://.godot")
	)
	if directory_error != OK:
		push_error("Quackstage bootstrap diagnostics directory failed: %s" % error_string(directory_error))
		return
	var file := FileAccess.open(BOOTSTRAP_STATUS_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Quackstage bootstrap diagnostics file failed: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify({
		"status": status,
		"message": message,
		"engine_version": Engine.get_version_info().get("string", "unknown"),
	}))


func _disable_plugin() -> void:
	if ProjectSettings.has_setting("autoload/%s" % RUNTIME_AUTOLOAD_NAME):
		remove_autoload_singleton(RUNTIME_AUTOLOAD_NAME)
		ProjectSettings.save()


func _process(_delta: float) -> void:
	# Tool-script reloads can briefly clear initialized members before the new
	# plugin instance enters the tree. Recreate the peer instead of polling a
	# stale/null object left by the previous instance.
	if _studio != null: _studio.process()
	if _socket == null:
		_connect_bridge()
		_update_menu_status()
		return
	_socket.poll()
	var state := _socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _hello_sent:
			var hello := {
				"type": "hello",
				"client": "godot",
				"version": Engine.get_version_info().get("string", "unknown"),
				"transport": {"max_message_bytes": MAX_BRIDGE_MESSAGE_BYTES},
				"wants_limits": true,
			}
			var token := _bridge_token()
			if not token.is_empty(): hello[BRIDGE_TOKEN_HELLO_FIELD] = token
			_send_json(hello)
			_hello_sent = true
		while _socket.get_available_packet_count() > 0:
			_handle_packet(_socket.get_packet().get_string_from_utf8())
	elif state == WebSocketPeer.STATE_CLOSED and Time.get_ticks_msec() >= _next_reconnect_ms:
		_connect_bridge()
	_update_menu_status()
	if state != WebSocketPeer.STATE_OPEN:
		if _commands != null:
			_commands.capabilities().cancel_pending_resource_preview()
			_commands.capabilities().cancel_pending_target_capture()
		_pending_resource_preview_request = {}
		_pending_target_capture_request = {}
	else:
		_advance_pending_resource_preview()
	_advance_pending_preview()
	_advance_pending_target_capture()
	for session_id in _halted_sessions.keys():
		var halted: Dictionary = _halted_sessions[session_id]
		if halted.reason.is_empty() and Time.get_ticks_msec() - int(halted.since_ms) > STOP_REPORT_TIMEOUT_MS:
			_report_halt(session_id)


func _advance_pending_target_capture() -> void:
	if _pending_target_capture_request.is_empty(): return
	var request_id = _pending_target_capture_request.get("id")
	var pending: Variant = _commands.capabilities().poll_pending_target_capture()
	if pending == null:
		if Time.get_ticks_msec() > int(_pending_target_capture_request.get("deadline_ms")):
			_commands.capabilities().cancel_pending_target_capture()
			_pending_target_capture_request = {}
			_send_json({
				"type": "response",
				"id": request_id,
				"error": {
					"code": -32003,
					"message": "Target screenshot did not finish: the editor stopped rendering frames",
				},
			})
		return
	_pending_target_capture_request = {}
	_send_bridge_result(request_id, pending)


func _advance_pending_resource_preview() -> void:
	if _pending_resource_preview_request.is_empty(): return
	var request_id = _pending_resource_preview_request.id
	# The capability checks its deadline before reading or writing any result.
	var result: Variant = _commands.capabilities().poll_pending_resource_preview()
	if result == null: return
	_pending_resource_preview_request = {}
	_send_bridge_result(request_id, result)


func _advance_pending_preview() -> void:
	if _pending_preview_request.is_empty(): return
	var request_id = _pending_preview_request.get("id")
	var pending: Variant = _commands.capabilities().poll_pending_preview()
	if pending == null:
		if Time.get_ticks_msec() > int(_pending_preview_request.get("deadline_ms")):
			_commands.capabilities().cancel_pending_preview()
			_pending_preview_request = {}
			_send_json({
				"type": "response",
				"id": request_id,
				"error": {
					"code": -32003,
					"message": "Scene preview did not finish: the editor stopped rendering frames",
				},
			})
		return
	_pending_preview_request = {}
	_send_bridge_result(request_id, pending)


func _send_bridge_result(request_id, result: Dictionary) -> void:
	if result.has("__error__"):
		_send_json({
			"type": "response",
			"id": request_id,
			"error": {"code": -32000, "message": result["__error__"]},
		})
	else:
		_send_json({"type": "response", "id": request_id, "result": result})


func _connect_bridge() -> void:
	# Authorization belongs to one exact WebSocket connection. A replacement
	# connection can never inherit a queued mutation from its predecessor, and a
	# parked scene preview belongs to the connection that requested it, so its
	# host-side viewport is released too.
	_pending_guarded_commits.clear()
	if _studio != null: _studio.connection_lost()
	if _commands != null:
		_commands.capabilities().cancel_pending_preview()
		_commands.capabilities().cancel_pending_target_capture()
		_commands.capabilities().cancel_pending_resource_preview()
	_pending_preview_request = {}
	_pending_target_capture_request = {}
	_pending_resource_preview_request = {}
	_socket = WebSocketPeer.new()
	_socket.inbound_buffer_size = BRIDGE_BUFFER_BYTES
	_socket.outbound_buffer_size = BRIDGE_BUFFER_BYTES
	_hello_sent = false
	var url := OS.get_environment("DCC_MCP_GODOT_BRIDGE_URL")
	if url.is_empty():
		url = "ws://127.0.0.1:3847"
	var error := _socket.connect_to_url(url)
	if error != OK:
		_next_reconnect_ms = Time.get_ticks_msec() + 1000
	_update_menu_status()


func _setup_menu() -> void:
	_menu_button = MenuButton.new()
	_menu_button.name = "DccMcpMenu"
	_menu_button.focus_mode = Control.FOCUS_NONE
	# A newly enabled plugin can enter the tree before the first SVG import.
	if not _load_menu_icon():
		get_editor_interface().get_resource_filesystem().resources_reimported.connect(_on_menu_resources_reimported)
	_menu_button.custom_minimum_size = Vector2(150, 0)
	_menu_button.tooltip_text = "Quackstage is installed in this Godot project."
	_menu_popup = _menu_button.get_popup()
	_menu_popup.name = "DccMcpMenuPopup"
	_menu_popup.add_item("Plugin: Installed", MENU_PLUGIN_STATUS_ID)
	_menu_popup.set_item_disabled(0, true)
	_menu_popup.add_item("Bridge: Starting", MENU_BRIDGE_STATUS_ID)
	_menu_popup.set_item_disabled(1, true)
	_menu_popup.add_separator()
	_menu_popup.add_item(StudioText.get_text("menu_open"), MENU_STUDIO_ID)
	_menu_popup.add_item(StudioText.get_text("menu_stop"), MENU_STOP_ID)
	_menu_popup.add_separator()
	_menu_popup.add_item("Reconnect bridge", MENU_RECONNECT_ID)
	_menu_popup.add_item("Configure MCP client…", MENU_CLIENT_CONFIG_ID)
	_menu_popup.add_item("How to update...", MENU_UPDATE_ID)
	_menu_popup.id_pressed.connect(_on_menu_id_pressed)
	add_control_to_container(CONTAINER_TOOLBAR, _menu_button)
	_update_menu_status()


func _load_menu_icon() -> bool:
	if not ResourceLoader.exists(MENU_ICON_PATH):
		return false
	var icon := load(MENU_ICON_PATH) as Texture2D
	if icon == null:
		return false
	_menu_button.icon = icon
	_menu_button.add_theme_constant_override("icon_max_width", roundi(18 * get_editor_interface().get_editor_scale()))
	return true


func _on_menu_resources_reimported(paths: PackedStringArray) -> void:
	if MENU_ICON_PATH in paths and _load_menu_icon():
		_stop_waiting_for_menu_icon()


func _stop_waiting_for_menu_icon() -> void:
	var reimported := get_editor_interface().get_resource_filesystem().resources_reimported
	if reimported.is_connected(_on_menu_resources_reimported):
		reimported.disconnect(_on_menu_resources_reimported)


func _teardown_menu() -> void:
	_stop_waiting_for_menu_icon()
	if _client_config_panel != null:
		remove_control_from_docks(_client_config_panel)
		_client_config_panel.queue_free()
		_client_config_panel = null
	if _menu_popup != null and _menu_popup.id_pressed.is_connected(_on_menu_id_pressed):
		_menu_popup.id_pressed.disconnect(_on_menu_id_pressed)
	if _menu_button != null:
		remove_control_from_container(CONTAINER_TOOLBAR, _menu_button)
		_menu_button.queue_free()
	_menu_button = null
	_menu_popup = null
	_last_menu_status = ""


func _on_menu_id_pressed(id: int) -> void:
	if id == MENU_RECONNECT_ID:
		_connect_bridge()
	elif id == MENU_CLIENT_CONFIG_ID:
		_open_client_config_panel()
	elif id == MENU_STUDIO_ID:
		_open_studio_panel()
	elif id == MENU_STOP_ID:
		if _studio.stopped: _studio.resume()
		else: _studio.stop()
	elif id == MENU_UPDATE_ID:
		OS.shell_open(UPDATE_GUIDE_URL)


func _setup_studio() -> void:
	var unattended := DisplayServer.get_name() == "headless" or _unattended_hide_requested()
	_studio = Studio.new(self, unattended)
	_studio.attention_needed.connect(_on_studio_attention_needed)
	_studio_panel = StudioPanel.new()
	_studio_panel.name = "DirectorStudio"
	_studio_panel.setup(_studio)
	# Docks can float on a second screen since 4.6. The class is unknown to older
	# editors, so this script must not name it.
	if ClassDB.class_exists("EditorDock") and has_method("add_dock"):
		_studio_dock = ClassDB.instantiate("EditorDock")
		_studio_dock.set("title", StudioText.get_text("title"))
		_studio_dock.set("layout_key", "dcc_mcp_director_studio")
		_studio_dock.set("default_slot", ClassDB.class_get_integer_constant("EditorDock", "DOCK_SLOT_BOTTOM"))
		_studio_dock.add_child(_studio_panel)
		call("add_dock", _studio_dock)
	else:
		add_control_to_bottom_panel(_studio_panel, StudioText.get_text("title"))


func _teardown_studio() -> void:
	if _studio != null: _studio.shutdown()
	if _studio_dock != null:
		call("remove_dock", _studio_dock)
		_studio_dock.queue_free()
	elif _studio_panel != null:
		remove_control_from_bottom_panel(_studio_panel)
		_studio_panel.queue_free()
	_studio_dock = null
	_studio_panel = null
	_studio = null


func _open_studio_panel() -> void:
	if _studio_dock != null: _studio_dock.call("make_visible")
	elif _studio_panel != null: make_bottom_panel_item_visible(_studio_panel)


func _on_studio_attention_needed() -> void:
	_open_studio_panel()
	DisplayServer.window_request_attention()


func _open_client_config_panel() -> void:
	if _client_config_panel == null:
		_client_config_panel = ClientConfigPanel.new()
		_client_config_panel.name = "DccMcpClientConfig"
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, _client_config_panel)
	_client_config_panel.show()


func _update_menu_status() -> void:
	if _menu_button == null or _menu_popup == null:
		return
	var state := _socket.get_ready_state() if _socket != null else WebSocketPeer.STATE_CLOSED
	var status := STATUS_INSTALLED
	var bridge_status := "Offline"
	var color := STATUS_COLOR_INSTALLED
	if state == WebSocketPeer.STATE_CONNECTING:
		status = STATUS_CONNECTING
		bridge_status = "Connecting"
		color = STATUS_COLOR_CONNECTING
	elif state == WebSocketPeer.STATE_OPEN:
		status = STATUS_CONNECTED
		bridge_status = "Connected"
		color = STATUS_COLOR_CONNECTED
	if _studio_panel != null: _studio_panel.connected = _bridge_is_open()
	if _studio != null and _studio.stopped:
		status = StudioText.get_text("state_stopped")
		color = STATUS_COLOR_STOPPED
	elif _studio != null and _studio.waiting.any(func(entry): return entry.status == "waiting"):
		status = StudioText.get_text("state_waiting")
		color = STATUS_COLOR_CONNECTING
	if status == _last_menu_status:
		return
	_last_menu_status = status
	_menu_button.text = "Quackstage  •  %s" % status
	_menu_button.add_theme_color_override("font_color", color)
	_menu_button.add_theme_color_override("font_hover_color", color)
	_menu_button.add_theme_color_override("font_pressed_color", color)
	_menu_button.tooltip_text = "Quackstage plugin installed. Bridge status: %s." % bridge_status
	_menu_popup.set_item_text(1, "Bridge: %s" % bridge_status)
	if _studio != null:
		_menu_popup.set_item_text(_menu_popup.get_item_index(MENU_STOP_ID), StudioText.get_text("menu_resume" if _studio.stopped else "menu_stop"))


func _handle_packet(text: String) -> void:
	if text.to_utf8_buffer().size() > MAX_BRIDGE_MESSAGE_BYTES:
		_socket.close(1009, "Bridge message byte limit exceeded")
		return
	var message = JSON.parse_string(text)
	if not message is Dictionary:
		return
	if message.get("type") == "commit_authorization":
		_handle_commit_authorization(message)
		return
	if message.get("type") == "bridge_limits" and _studio != null:
		# How long the adapter waits for an answer, which bounds an approval.
		var seconds = message.get("request_timeout_s")
		if seconds is float and is_finite(seconds): _studio.request_timeout_ms = int(clampf(seconds, 5.0, 3600.0) * 1000.0)
		return
	if message.get("type") != "request":
		return
	if str(message.get("method", "")) == "capability.commit_typed_action" and not (_studio != null and _studio.stopped):
		_stage_guarded_commit(message)
		return
	_execute_bridge_request(message)


func _stage_guarded_commit(message: Dictionary) -> void:
	var request_id = message.get("id")
	var params = message.get("params", {})
	var fence = params.get("__dcc_mcp_commit_fence") if params is Dictionary else null
	if not fence is Dictionary \
		or fence.keys().size() != 3 \
		or not fence.has_all(["guard_id", "request_id", "request_digest"]) \
		or not fence.guard_id is String \
		or str(fence.guard_id).length() != 32 \
		or fence.request_id != request_id \
		or not fence.request_digest is String \
		or str(fence.request_digest).length() != 64 \
		or _pending_guarded_commits.has(str(fence.guard_id)):
		_send_json({
			"type": "response",
			"id": request_id,
			"error": {"code": -32003, "message": "typed_action_commit_fence_invalid"},
		})
		return
	var guarded_params: Dictionary = params.duplicate(true)
	guarded_params.erase("__dcc_mcp_commit_fence")
	var guard_id := str(fence.guard_id)
	_pending_guarded_commits[guard_id] = {
		"id": request_id,
		"method": message.get("method"),
		"params": guarded_params,
		"request_digest": str(fence.request_digest),
	}
	_send_json({
		"type": "commit_intent",
		"guard_id": guard_id,
		"request_id": request_id,
		"request_digest": str(fence.request_digest),
	})


func _handle_commit_authorization(message: Dictionary) -> void:
	if message.keys().size() != 6 \
		or not message.has_all([
			"type", "guard_id", "request_id", "request_digest", "authorized", "reason",
		]) \
		or not message.guard_id is String:
		return
	var guard_id := str(message.guard_id)
	var pending = _pending_guarded_commits.get(guard_id)
	if not pending is Dictionary \
		or pending.id != message.request_id \
		or str(pending.request_digest) != str(message.request_digest):
		return
	_pending_guarded_commits.erase(guard_id)
	if not bool(message.authorized) or str(message.reason) != "authorized":
		var terminal_reason := str(message.reason)
		if terminal_reason not in [
			"request_terminal", "request_identity_mismatch", "request_already_authorized",
			"commit_guard_rejected", "host_identity_mismatch",
		]:
			terminal_reason = "request_terminal"
		_send_json({
			"type": "response",
			"id": pending.id,
			"error": {"code": -32004, "message": "typed_action_commit_terminal:%s" % terminal_reason},
		})
		return
	_execute_bridge_request(pending)


func _bridge_is_open() -> bool:
	return _socket != null and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN


# Requests go through Director Studio, which calls _run_bridge_request at once,
# after an approval or a checkpoint, or never.
func _execute_bridge_request(message: Dictionary) -> void:
	if _studio == null: _setup_studio()
	_studio.submit(message)


func _run_bridge_request(message: Dictionary) -> void:
	# A script error ends a GDScript function on the spot, and an empty value goes
	# on in its place. Without these answers, the caller would take that for a
	# success, or wait for a whole minute and learn nothing.
	var before: int = _commands.capabilities().last_message_id() if _commands != null else 0
	var done = _dispatch(message, before)
	if done != true: _answer_broken(message.get("id"), _commands.capabilities().first_editor_error(before) if _commands != null else {})


func _answer_broken(request_id, error: Dictionary) -> void:
	var reason := "the addon stopped on an error of its own"
	if not error.is_empty(): reason += ": %s (%s:%d)" % [error.message, error.file, error.line]
	_send_json({"type": "response", "id": request_id, "error": {"code": -32603, "message": "This action is not finished, because %s. It may be half done: read the state before you retry." % reason}})


# True once the answer is sent, or will come later.
func _dispatch(message: Dictionary, last_message: int) -> bool:
	var request_id = message.get("id")
	var name := str(message.get("method", "")).trim_prefix("capability.")
	if Studio.Lab.handles(name):
		# These answer by themselves, once the hidden games have been played.
		_studio.lab.request(request_id, name, message.get("params", {}) as Dictionary)
		return true
	if name == Studio.Receipt.TOOL:
		# The answer comes when the files have been compared.
		_studio.receipt.request(request_id)
		return true
	if Studio.Bricks.handles(name):
		# Sounds are made in threads: the answer comes when the files are written.
		_studio.bricks.request(request_id, name, message.get("params", {}) as Dictionary)
		return true
	var result: Dictionary = _commands.execute(
		str(message.get("method", "")),
		message.get("params", {}) as Dictionary,
	)
	if not result.has("__error__"):
		var error: Dictionary = _commands.capabilities().first_editor_error(last_message)
		if not error.is_empty() and (result.is_empty() or str(error.get("file")).begins_with("res://addons/dcc_mcp_godot/")):
			_answer_broken(request_id, error)
			return true
	if result.has("__deferred_resource_preview__"):
		_pending_resource_preview_request = {"id": request_id}
		return true
	if result.has("__deferred_target_capture__"):
		# Reframing needs real editor frames before the readback; park the
		# response and restore the viewport when it finishes (or times out).
		_pending_target_capture_request = {
			"id": request_id,
			"deadline_ms": Time.get_ticks_msec() + PREVIEW_REQUEST_TIMEOUT_MS,
		}
		return true
	if result.has("__deferred_preview__"):
		# A scene render needs real editor frames, so the response is parked and
		# sent from _process once the render has drawn them.
		_pending_preview_request = {
			"id": request_id,
			"deadline_ms": Time.get_ticks_msec() + PREVIEW_REQUEST_TIMEOUT_MS,
		}
		return true
	if result.has("__error__"):
		_send_json({
			"type": "response",
			"id": request_id,
			"error": {"code": -32000, "message": result["__error__"]},
		})
	elif result.has("__runtime_action__"):
		var halted: Dictionary = _halted_sessions.get(_debugger.active_session_id(), {})
		if not halted.is_empty() and _needs_running_game(result["__runtime_action__"]):
			var reason: String = halted.reason if not halted.reason.is_empty() else "The game is stopped in the debugger."
			_send_json({"type": "response", "id": request_id, "error": {"code": -32002, "message": reason}})
		elif not _debugger.send_request(request_id, result["__runtime_action__"], result.get("params", {})):
			if result["__runtime_action__"] == "get_runtime_status":
				_send_json({"type": "response", "id": request_id, "result": {"connected": false, "playing": EditorInterface.is_playing_scene(), "runtime_ready": not _ready_sessions.is_empty()}})
			else:
				var missing := "The game is still starting. Try again in a moment." if EditorInterface.is_playing_scene() else "No running Godot game debugger session"
				_send_json({"type": "response", "id": request_id, "error": {"code": -32001, "message": missing}})
	else:
		_send_json({"type": "response", "id": request_id, "result": result})
	return true


func _handle_runtime_response(payload) -> void:
	if not payload is Dictionary or not payload.has("id"):
		return
	# Already answered: the game stopped or closed while this call was waiting.
	if not _runtime_requests.has(payload.id):
		return
	var request: Dictionary = _runtime_requests[payload.id]
	_runtime_requests.erase(payload.id)
	if request.action == "get_runtime_status" and _halted_sessions.has(request.session_id) and payload.get("result") is Dictionary:
		payload.result["debugger_paused"] = _halted_sessions[request.session_id].reason
	if payload.has("error"):
		_send_json({"type": "response", "id": payload.id, "error": {"code": -32002, "message": str(payload.error)}})
	else:
		if request.action in Studio.Receipt.PICTURE_ACTIONS and _studio != null: _studio.receipt.picture_taken(request.session_id, payload.get("result", {}))
		_send_json({"type": "response", "id": payload.id, "result": payload.get("result", {})})


func _handle_runtime_log(entries: Array, dropped: int) -> void:
	_commands.capabilities().record_game_messages(entries, dropped)
	for session_id in _halted_sessions.keys():
		if _halted_sessions[session_id].reason.is_empty():
			_report_halt(session_id)


func _on_game_started(session_id: int) -> void:
	if _studio != null: _studio.receipt.game_started(session_id)


# A script error stops the game before it can answer. Fetch what it logged, then
# answer the waiting calls with the cause instead of letting them time out.
func _on_game_halted(_can_debug: bool, session_id: int) -> void:
	_halted_sessions[session_id] = {
		"since_ms": Time.get_ticks_msec(),
		"after_message": _commands.capabilities().last_message_id(),
		"reason": "",
	}
	_debugger.request_log(session_id)


func _report_halt(session_id: int) -> void:
	var halted: Dictionary = _halted_sessions[session_id]
	var error: Dictionary = _commands.capabilities().last_game_error()
	halted.reason = "The game is stopped in the debugger at a breakpoint or a manual pause."
	if int(error.get("id", 0)) > int(halted.after_message):
		halted.reason = "The game stopped on a script error: %s (%s:%d). get_editor_errors has the call stack. Fix it, then restart the scene." % [error.message, error.file, error.line]
	_fail_runtime_requests(session_id, halted.reason)


func _on_game_continued(session_id: int) -> void:
	_halted_sessions.erase(session_id)


func _on_game_closed(session_id: int) -> void:
	if _studio != null: _studio.receipt.game_ended(session_id)
	_ready_sessions.erase(session_id)
	_halted_sessions.erase(session_id)
	_fail_runtime_requests(session_id, "The game closed before it answered. get_editor_errors may say why.")
	for request_id in _runtime_requests.keys():
		if _runtime_requests[request_id].session_id == session_id: _runtime_requests.erase(request_id)


# Typed actions keep their own reservation and rollback protocol: an early
# answer would claim an outcome that only the game can confirm.
func _needs_running_game(action: String) -> bool:
	return action not in READS_WHILE_STOPPED and not action.ends_with("_typed_action")


func _fail_runtime_requests(session_id: int, message: String) -> void:
	for request_id in _runtime_requests.keys():
		var request: Dictionary = _runtime_requests[request_id]
		if request.session_id != session_id or not _needs_running_game(request.action): continue
		_runtime_requests.erase(request_id)
		_send_json({"type": "response", "id": request_id, "error": {"code": -32002, "message": message}})


# The user pressed Stop: release what the game holds and answer who waits. A
# typed action finishes on its own, because only the game knows its outcome.
func _stop_running_requests(code: int, message: String) -> void:
	for request_id in _runtime_requests.keys():
		if _runtime_requests[request_id].action.ends_with("_typed_action"): continue
		_runtime_requests.erase(request_id)
		_send_json({"type": "response", "id": request_id, "error": {"code": code, "message": message}})
	var session_id: int = _debugger.active_session_id()
	if session_id >= 0: _debugger.stop_tools(session_id)


func _send_json(value: Dictionary) -> void:
	if _studio != null and value.get("type") == "response": _studio.answered(value)
	if _socket != null and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		var text := JSON.stringify(value)
		var actual_bytes := text.to_utf8_buffer().size()
		if actual_bytes > MAX_BRIDGE_MESSAGE_BYTES:
			if value.get("type") != "response":
				_socket.close(1009, "Bridge message byte limit exceeded")
				return
			text = JSON.stringify({
				"type": "response",
				"id": value.get("id"),
				"error": {
					"code": BRIDGE_MESSAGE_TOO_LARGE,
					"message": "Godot bridge response exceeds the message byte limit; the operation may have completed. Inspect state before retrying.",
					"data": {
						"direction": "response",
						"actual_bytes": actual_bytes,
						"max_bytes": MAX_BRIDGE_MESSAGE_BYTES,
						"outcome": "unknown",
					},
				},
			})
			# Even an unexpected oversized request ID must not make the compact
			# failure itself exceed the protocol budget.
			if text.to_utf8_buffer().size() > MAX_BRIDGE_MESSAGE_BYTES:
				_socket.close(1009, "Bridge error response exceeds message byte limit")
				return
		var error := _socket.send_text(text)
		if error != OK:
			# A full queue cannot reliably carry a second error. Disconnect
			# explicitly so pending callers cannot mistake silence for success.
			push_warning("Quackstage bridge send failed: %s" % error_string(error))
			_socket.close(1011, "Bridge send failed; operation outcome unknown")
