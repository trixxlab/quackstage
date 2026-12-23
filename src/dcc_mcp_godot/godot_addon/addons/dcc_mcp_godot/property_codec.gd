@tool
extends RefCounted
## Converts JSON values to the type a property expects, writes them, and reads
## back what the object kept. Object.set() never reports a refused value, so an
## unconverted value used to look like a success. Shared by editor and game.

const FLOAT_COUNTS := {
	TYPE_VECTOR2: 2, TYPE_VECTOR2I: 2, TYPE_VECTOR3: 3, TYPE_VECTOR3I: 3,
	TYPE_VECTOR4: 4, TYPE_VECTOR4I: 4, TYPE_QUATERNION: 4, TYPE_PLANE: 4,
	TYPE_RECT2: 4, TYPE_RECT2I: 4, TYPE_AABB: 6, TYPE_TRANSFORM2D: 6,
	TYPE_BASIS: 9, TYPE_TRANSFORM3D: 12,
}
const INTEGER_TYPES := [TYPE_VECTOR2I, TYPE_VECTOR3I, TYPE_VECTOR4I, TYPE_RECT2I]
const PACKED_ITEMS := {
	TYPE_PACKED_BYTE_ARRAY: TYPE_INT, TYPE_PACKED_INT32_ARRAY: TYPE_INT,
	TYPE_PACKED_INT64_ARRAY: TYPE_INT, TYPE_PACKED_FLOAT32_ARRAY: TYPE_FLOAT,
	TYPE_PACKED_FLOAT64_ARRAY: TYPE_FLOAT, TYPE_PACKED_STRING_ARRAY: TYPE_STRING,
	TYPE_PACKED_VECTOR2_ARRAY: TYPE_VECTOR2, TYPE_PACKED_VECTOR3_ARRAY: TYPE_VECTOR3,
	TYPE_PACKED_COLOR_ARRAY: TYPE_COLOR, TYPE_PACKED_VECTOR4_ARRAY: TYPE_VECTOR4,
}
const TEXT_TYPES := [TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH]


## Return the property description, or an empty dictionary when it is missing.
static func property_info(object: Object, property_name: String) -> Dictionary:
	for item in object.get_property_list():
		if str(item.get("name", "")) == property_name: return item
	return {}


## Return {"value": converted} or {"error": reason}. `path_guard` receives every
## resource path and returns a reason to refuse it, or an empty string.
static func convert_for(object: Object, property_name: String, value, path_guard := Callable()) -> Dictionary:
	var info := property_info(object, property_name)
	if info.is_empty(): return {"error": "Property not found on %s: %s" % [object.get_class(), property_name]}
	var current = object.get(property_name)
	var type := int(info.get("type", TYPE_NIL))
	# An untyped property accepts anything; its current value is only a hint.
	if type == TYPE_NIL:
		if current == null or current is Object: return {"value": value}
		var guessed := _convert(object, typeof(current), info, current, value, path_guard)
		return {"value": value} if guessed.has("error") else guessed
	var converted := _convert(object, type, info, current, value, path_guard)
	if converted.has("error"): return {"error": "%s: %s" % [property_name, converted.error]}
	return converted


## Convert a value that is not an object property, such as a theme color.
static func convert_type(type: int, value) -> Dictionary:
	return _convert(null, type, {}, null, value, Callable())


## Write a converted value and report what the object kept.
static func assign(object: Object, property_name: String, value) -> Dictionary:
	object.set(property_name, value)
	return read_back(object, property_name, value)


static func read_back(object: Object, property_name: String, expected) -> Dictionary:
	var kept = object.get(property_name)
	var result := {"value": kept, "matched": same(expected, kept)}
	if not result.matched:
		result["warning"] = "%s kept %s instead of the requested %s" % [property_name, _text(kept), _text(expected)]
	return result


## Compare two values, tolerating single-precision storage.
static func same(expected, actual) -> bool:
	var left := typeof(expected)
	var right := typeof(actual)
	if left in [TYPE_INT, TYPE_FLOAT] and right in [TYPE_INT, TYPE_FLOAT]:
		if left == TYPE_INT and right == TYPE_INT: return expected == actual
		return is_equal_approx(float(expected), float(actual))
	if left in TEXT_TYPES and right in TEXT_TYPES: return str(expected) == str(actual)
	if left == TYPE_OBJECT or right == TYPE_OBJECT or left == TYPE_NIL or right == TYPE_NIL:
		# A null Object reference and nil are the same value to a caller.
		if not is_instance_valid(expected) and not is_instance_valid(actual):
			return (left in [TYPE_OBJECT, TYPE_NIL]) and (right in [TYPE_OBJECT, TYPE_NIL])
		return left == right and expected == actual
	if left != right: return false
	if left == TYPE_ARRAY or PACKED_ITEMS.has(left):
		if expected.size() != actual.size(): return false
		for index in expected.size():
			if not same(expected[index], actual[index]): return false
		return true
	if left == TYPE_DICTIONARY:
		if expected.size() != actual.size(): return false
		for key in expected:
			if not actual.has(key) or not same(expected[key], actual[key]): return false
		return true
	if left == TYPE_COLOR or (FLOAT_COUNTS.has(left) and left not in INTEGER_TYPES):
		return expected.is_equal_approx(actual)
	return expected == actual


static func _convert(object: Object, type: int, info: Dictionary, current, value, path_guard: Callable) -> Dictionary:
	if typeof(value) == type and type not in [TYPE_ARRAY, TYPE_OBJECT]: return {"value": value}
	match type:
		TYPE_BOOL:
			if _is_number(value) and (value == 0 or value == 1): return {"value": value == 1}
			if value is String and value.to_lower() in ["true", "false"]: return {"value": value.to_lower() == "true"}
			return _refuse("true or false", value)
		TYPE_INT:
			if _is_number(value) and is_equal_approx(value, roundf(value)): return {"value": int(roundf(value))}
			if value is String:
				if value.is_valid_int(): return {"value": int(value)}
				if int(info.get("hint", 0)) == PROPERTY_HINT_ENUM: return _enum_value(value, str(info.hint_string))
			return _refuse("a whole number", value)
		TYPE_FLOAT:
			if _is_number(value): return {"value": float(value)}
			if value is String and value.is_valid_float(): return {"value": float(value)}
			return _refuse("a number", value)
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH:
			if typeof(value) not in TEXT_TYPES and not _is_number(value) and not value is bool: return _refuse("text", value)
			if type == TYPE_STRING_NAME: return {"value": StringName(str(value))}
			return {"value": NodePath(str(value)) if type == TYPE_NODE_PATH else str(value)}
		TYPE_COLOR: return _color(value)
		TYPE_OBJECT: return _object(object, info, value, path_guard)
		TYPE_ARRAY: return _array(object, current, value, path_guard)
		TYPE_DICTIONARY: return _refuse("an object", value)
		TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID: return {"error": "%s values cannot be set from JSON" % type_string(type)}
	if FLOAT_COUNTS.has(type): return _math(type, value)
	if PACKED_ITEMS.has(type): return _packed(object, type, value, path_guard)
	return {"value": value}


static func _refuse(expected: String, value) -> Dictionary:
	return {"error": "expected %s, got %s" % [expected, _text(value)]}


static func _text(value) -> String:
	if value == null: return "null"
	if value is Resource and not value.resource_path.is_empty(): return value.resource_path
	var text := JSON.stringify(value) if value is String or value is Array or value is Dictionary else str(value)
	return text if text.length() <= 120 else text.left(117) + "..."


static func _is_number(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _enum_value(text: String, hint: String) -> Dictionary:
	var next := 0
	var names: Array[String] = []
	for part in hint.split(","):
		var name := part.get_slice(":", 0).strip_edges()
		if ":" in part: next = int(part.get_slice(":", 1))
		if name.to_lower() == text.strip_edges().to_lower(): return {"value": next}
		names.append(name)
		next += 1
	return {"error": "expected one of %s, got \"%s\"" % [", ".join(names), text]}


static func _color(value) -> Dictionary:
	if value is String:
		# from_string() returns its default for unknown text, so two different
		# defaults tell a real color from a rejected one.
		var parsed := Color.from_string(value, Color(0, 0, 0, 0))
		if parsed == Color.from_string(value, Color(1, 1, 1, 1)): return {"value": parsed}
		return _refuse("a color name, #rrggbb or [r, g, b, a]", value)
	var numbers = _numbers(value, ["r", "g", "b", "a"])
	if numbers == null or numbers.size() not in [3, 4]: return _refuse("a color name, #rrggbb or [r, g, b, a]", value)
	return {"value": Color(numbers[0], numbers[1], numbers[2], numbers[3] if numbers.size() == 4 else 1.0)}


# Accept [x, y], nested lists such as [[x, y], [w, h]], {"x": .., "y": ..},
# {"position": .., "size": ..} and the engine spelling "Vector2(x, y)".
static func _numbers(value, keys: Array):
	var output: Array[float] = []
	if value is String:
		var pattern := RegEx.create_from_string("^\\s*[A-Za-z0-9]*\\(([^()]*)\\)\\s*$")
		var found := pattern.search(value)
		if found == null: return null
		for part in found.get_string(1).split(",", false):
			if not part.strip_edges().is_valid_float(): return null
			output.append(float(part.strip_edges()))
		return output
	if value is Dictionary:
		var ordered: Array = []
		for key in (["position", "size"] if value.has("position") else keys):
			if value.has(key): ordered.append(value[key])
		if ordered.size() != value.size(): return null
		value = ordered
	if not value is Array: return null
	for item in value:
		if _is_number(item): output.append(float(item))
		else:
			var nested = _numbers(item, keys) if item is Array or item is Dictionary else null
			if nested == null: return null
			output.append_array(nested)
	return output


static func _math(type: int, value) -> Dictionary:
	var count: int = FLOAT_COUNTS[type]
	var expected := "%s as %d numbers" % [type_string(type), count]
	var n = _numbers(value, ["x", "y", "z", "w"])
	if n == null or n.size() != count: return _refuse(expected, value)
	if type in INTEGER_TYPES:
		for item in n:
			if not is_equal_approx(item, roundf(item)): return _refuse(expected.replace("numbers", "whole numbers"), value)
	match type:
		TYPE_VECTOR2: return {"value": Vector2(n[0], n[1])}
		TYPE_VECTOR2I: return {"value": Vector2i(roundi(n[0]), roundi(n[1]))}
		TYPE_VECTOR3: return {"value": Vector3(n[0], n[1], n[2])}
		TYPE_VECTOR3I: return {"value": Vector3i(roundi(n[0]), roundi(n[1]), roundi(n[2]))}
		TYPE_VECTOR4: return {"value": Vector4(n[0], n[1], n[2], n[3])}
		TYPE_VECTOR4I: return {"value": Vector4i(roundi(n[0]), roundi(n[1]), roundi(n[2]), roundi(n[3]))}
		TYPE_QUATERNION: return {"value": Quaternion(n[0], n[1], n[2], n[3])}
		TYPE_PLANE: return {"value": Plane(n[0], n[1], n[2], n[3])}
		TYPE_RECT2: return {"value": Rect2(n[0], n[1], n[2], n[3])}
		TYPE_RECT2I: return {"value": Rect2i(roundi(n[0]), roundi(n[1]), roundi(n[2]), roundi(n[3]))}
		TYPE_AABB: return {"value": AABB(Vector3(n[0], n[1], n[2]), Vector3(n[3], n[4], n[5]))}
		TYPE_TRANSFORM2D: return {"value": Transform2D(Vector2(n[0], n[1]), Vector2(n[2], n[3]), Vector2(n[4], n[5]))}
	var basis := Basis(Vector3(n[0], n[1], n[2]), Vector3(n[3], n[4], n[5]), Vector3(n[6], n[7], n[8]))
	return {"value": basis if type == TYPE_BASIS else Transform3D(basis, Vector3(n[9], n[10], n[11]))}


static func _packed(object: Object, type: int, value, path_guard: Callable) -> Dictionary:
	if not value is Array: return _refuse("a list", value)
	var items: Array = []
	for index in value.size():
		var item := _convert(object, PACKED_ITEMS[type], {}, null, value[index], path_guard)
		if item.has("error"): return {"error": "item %d: %s" % [index, item.error]}
		items.append(item.value)
	return {"value": type_convert(items, type)}


static func _array(object: Object, current, value, path_guard: Callable) -> Dictionary:
	if not value is Array: return _refuse("a list", value)
	if not current is Array or not current.is_typed(): return {"value": value}
	var builtin: int = current.get_typed_builtin()
	var info := {"class_name": current.get_typed_class_name()}
	var items: Array = []
	for index in value.size():
		var item := _convert(object, builtin, info, null, value[index], path_guard)
		if item.has("error"): return {"error": "item %d: %s" % [index, item.error]}
		items.append(item.value)
	return {"value": Array(items, builtin, current.get_typed_class_name(), current.get_typed_script())}


static func _object(object: Object, info: Dictionary, value, path_guard: Callable) -> Dictionary:
	if value == null: return {"value": null}
	var expected := _expected_classes(info)
	if value is Object:
		return {"value": value} if _fits(value, expected) else _refuse(" or ".join(expected), value)
	# Reads describe a resource as {"type": .., "path": ..}; accept it back.
	var path := str(value.get("path", "")) if value is Dictionary else (str(value) if value is String else "")
	if int(info.get("hint", 0)) == PROPERTY_HINT_NODE_TYPE:
		var target: Node = object.get_node_or_null(NodePath(path)) if object is Node and not path.is_empty() else null
		if target == null or not _fits(target, expected): return _refuse("a path to a %s node" % " or ".join(expected), value)
		return {"value": target}
	if not path.begins_with("res://") and not path.begins_with("uid://"):
		return _refuse("a res:// path to a %s (add_resource creates a new one)" % " or ".join(expected), value)
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if not ResourceUID.has_id(id): return {"error": "unknown resource %s" % path}
		path = ResourceUID.get_id_path(id)
	var refusal := str(path_guard.call(path)) if path_guard.is_valid() else ""
	if not refusal.is_empty(): return {"error": refusal}
	if ".." in path or not ResourceLoader.exists(path):
		if ".." not in path and FileAccess.file_exists(path):
			return {"error": "%s exists but Godot has not imported it yet" % path}
		return {"error": "no resource at %s" % path}
	var resource := ResourceLoader.load(path)
	if resource == null: return {"error": "unable to load %s" % path}
	if not _fits(resource, expected): return {"error": "%s is a %s, expected %s" % [path, resource.get_class(), " or ".join(expected)]}
	return {"value": resource}


static func _expected_classes(info: Dictionary) -> Array[String]:
	var names: Array[String] = []
	var hint := int(info.get("hint", 0))
	var source := str(info.get("hint_string", "")) if hint in [PROPERTY_HINT_RESOURCE_TYPE, PROPERTY_HINT_NODE_TYPE] else ""
	if source.is_empty(): source = str(info.get("class_name", ""))
	for part in source.split(",", false):
		if not part.begins_with("-"): names.append(part.strip_edges())
	return names if not names.is_empty() else ["Object"] as Array[String]


static func _fits(object: Object, names: Array[String]) -> bool:
	for name in names:
		if object.is_class(name): return true
		var script := object.get_script() as Script
		while script != null:
			if str(script.get_global_name()) == name: return true
			script = script.get_base_script()
	return false
