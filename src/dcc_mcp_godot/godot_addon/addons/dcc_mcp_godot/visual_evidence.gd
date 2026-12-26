@tool
extends RefCounted
# Compare decoded pixels with the runtime capture. A PNG path alone is not proof.
const MAX_BYTES := 67108864
const MAX_PIXELS := 16777216

static func digest(data: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish().hex_encode()


static func verify(path: String, expected: String) -> String:
	if expected.is_empty(): return "missing_digest"
	if not path.begins_with("res://") or path.get_extension().to_lower() != "png": return "invalid_path"
	var current := "res://"
	for part in path.trim_prefix("res://").split("/"):
		if part in ["", ".", ".."] or ":" in part or "\\" in part: return "invalid_path"
		var directory := DirAccess.open(current)
		if directory == null: return "missing_png"
		if directory.is_link(part): return "invalid_path"
		current = current.path_join(part)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return "missing_png"
	if file.get_length() > MAX_BYTES: return "oversized_png"
	var data := file.get_buffer(file.get_length())
	file.close()
	if data.size() < 33 or data.slice(0, 8).hex_encode() != "89504e470d0a1a0a": return "invalid_png"
	var header := StreamPeerBuffer.new()
	header.big_endian = true
	header.data_array = data.slice(16, 24)
	var width := header.get_u32()
	var height := header.get_u32()
	if width < 1 or height < 1 or width > 16384 or height > 16384 or width * height > MAX_PIXELS:
		return "oversized_png"
	var image := Image.new()
	if image.load_png_from_buffer(data) != OK: return "invalid_png"
	if digest(image.get_data()) != expected: return "pixels_changed"
	return "verified"


static func blockers(receipt: Dictionary) -> Array:
	var reasons := []
	var played: Dictionary = receipt.played
	var pictures: Dictionary = receipt.pictures
	if played.get("games", 0) <= 0: reasons.append("play_required")
	elif played.get("failed", -1) != 0: reasons.append("play_failed")
	if pictures.get("count", 0) <= 0: reasons.append("capture_required")
	elif pictures.get("one_color", false): reasons.append("blank_capture")
	elif pictures.get("integrity") != "verified": reasons.append("capture_unverified")
	if pictures.get("errors", 0) > 0: reasons.append("runtime_errors")
	for check in receipt.get("checks", []):
		if check.errors > 0:
			reasons.append("check_errors")
			break
	return reasons
