extends RefCounted
# Reads the state of a running game as plain values, one per node and property,
# so that two versions of a game can be compared frame by frame.

const BUILT_IN := [
	"position", "rotation", "scale", "size", "visible", "modulate", "text", "value",
	"velocity", "linear_velocity", "angular_velocity", "current_animation", "playing",
	"disabled", "button_pressed", "monitoring", "emitting", "collision_layer", "collision_mask",
]
# The adapter's own node in the game, with an identifier drawn at each start.
const OWN_NODE := "DccMcpRuntimePeer"
const MAX_NODES := 3000
const MAX_ITEMS := 24
# Objects and dictionaries held by a node are opened too: well-built games keep
# their rules out of the scene tree.
const MAX_DEPTH := 4
const MAX_KEYS := 64
const MAX_VALUES := 1500

# "Node/Path" → class, "Node/Path:property" → value. Paths start at the root.
var values := {}
var _names := {}
var _alive := {}
var _changes := {}
var _count := 0
var _left := 0
var _visited := {}
var _opened := []


# What changed since the last call. A node or property that is gone gives null.
func changes(root: Node) -> Dictionary:
	_changes = {}
	_alive = {}
	_count = 0
	_visited = {}
	_opened = []
	_read_children(root, "")
	for key in values.keys():
		if _alive.has(key): continue
		values.erase(key)
		_changes[key] = null
	return _changes


func _read_children(parent: Node, prefix: String) -> void:
	var unnamed := {}
	for child in parent.get_children():
		if _count >= MAX_NODES: return
		_count += 1
		var name := str(child.name)
		if prefix.is_empty() and name == OWN_NODE: continue
		if name.begins_with("@"):
			# Generated names hold a counter that shifts with any earlier node.
			var type := child.get_class()
			unnamed[type] = int(unnamed.get(type, 0)) + 1
			name = "%s#%d" % [type, unnamed[type]]
		var path := prefix + name
		_keep(path, child.get_class())
		_left = MAX_VALUES
		for property in _names_of(child): _read_value("%s:%s" % [path, property], child.get(property), 0)
		_read_children(child, path + "/")


func _read_value(key: String, value, depth: int) -> void:
	_left -= 1
	if depth < MAX_DEPTH and _left > 0:
		if value is Dictionary and _has_names(value):
			_keep(key, "{…}")
			if _is_opened(value): return
			for name in value: _read_value("%s.%s" % [key, name], value[name], depth + 1)
			return
		if value is Array and not value.is_empty() and value.size() <= MAX_KEYS and (value[0] is Dictionary or value[0] is Object):
			_keep(key, "%d items" % value.size())
			if _is_opened(value): return
			for index in value.size(): _read_value("%s.%d" % [key, index], value[index], depth + 1)
			return
		if value is Object and is_instance_valid(value) and not value is Node and value.get_script() != null and not (value is Resource and not value.resource_path.is_empty()):
			_keep(key, value.get_class())
			if _visited.has(value.get_instance_id()): return
			_visited[value.get_instance_id()] = true
			for name in _names_of(value): _read_value("%s.%s" % [key, name], value.get(name), depth + 1)
			return
	_keep(key, plain(value))


# Several objects often share one dictionary: follow it once.
func _is_opened(container) -> bool:
	if container.size() < 6: return false
	for other in _opened:
		if is_same(other, container): return true
	_opened.append(container)
	return false


static func _has_names(value: Dictionary) -> bool:
	if value.is_empty() or value.size() > MAX_KEYS: return false
	for name in value:
		if not (name is String or name is StringName): return false
	return true


func _keep(key: String, value) -> void:
	_alive[key] = true
	if values.has(key):
		var known = values[key]
		if typeof(known) == typeof(value) and known == value: return
	values[key] = value
	_changes[key] = value


func _names_of(node: Object) -> PackedStringArray:
	var script = node.get_script()
	var key := [node.get_class(), script]
	if _names.has(key): return _names[key]
	var names := PackedStringArray()
	for name in BUILT_IN:
		if name in node: names.append(name)
	for property in node.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and property.name not in names: names.append(property.name)
	_names[key] = names
	return names


# A value without objects or identifiers that differ from one run to the next.
static func plain(value, depth := 0):
	match typeof(value):
		TYPE_NIL: return "∅"
		TYPE_STRING_NAME, TYPE_NODE_PATH: return str(value)
		TYPE_STRING: return value.left(200)
		TYPE_OBJECT:
			if not is_instance_valid(value): return "∅"
			if value is Node: return "node " + ("" if str(value.name).begins_with("@") else str(value.name))
			if value is Resource and not value.resource_path.is_empty(): return value.resource_path
			return value.get_class()
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID: return type_string(typeof(value))
		TYPE_ARRAY:
			if depth >= 2: return "%d items" % value.size()
			var items := PackedStringArray()
			for item in value.slice(0, MAX_ITEMS): items.append(str(plain(item, depth + 1)))
			if value.size() > MAX_ITEMS: items.append("… %d items" % value.size())
			return "[%s]" % ", ".join(items)
		TYPE_DICTIONARY:
			if depth >= 2: return "%d entries" % value.size()
			var items := PackedStringArray()
			for key in value.keys().slice(0, MAX_ITEMS): items.append("%s: %s" % [plain(key, depth + 1), plain(value[key], depth + 1)])
			if value.size() > MAX_ITEMS: items.append("… %d entries" % value.size())
			return "{%s}" % ", ".join(items)
	if typeof(value) >= TYPE_PACKED_BYTE_ARRAY: return "%d items %d" % [value.size(), hash(value)]
	return value
