extends RefCounted
# What every check of the project shares: the list of files, the findings and a
# reader for GDScript that knows what is a comment and what is a text.

const MAX_FINDINGS := 400
const MAX_TEXT_BYTES := 2097152

var job := {}
var log_capture
var stop_ms := 0
var findings: Array[Dictionary] = []
var facts := {}

var _tokens := RegEx.create_from_string("\"\"\"[\\s\\S]*?\"\"\"|'''[\\s\\S]*?'''|\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'|#[^\\n]*")


func run() -> void:
	pass


func out_of_time() -> bool:
	if Time.get_ticks_msec() < stop_ms: return false
	facts.unfinished = true
	return true


# `values` fill the sentence of this check in check_text.gd.
func add(id: String, file: String, line := 0, values := [], node := "", severity := "") -> void:
	if findings.size() >= MAX_FINDINGS or not is_wanted(file): return
	var finding := {"id": id, "file": file, "line": line, "values": values, "node": node}
	if not severity.is_empty(): finding.severity = severity
	findings.append(finding)


# The whole project is read to know what exists, but only the files that the
# caller asked for may be reported.
func is_wanted(file: String) -> bool:
	var paths: Array = job.get("paths", [])
	return paths.is_empty() or paths.any(func(wanted): return file == wanted or file.begins_with(wanted.trim_suffix("/") + "/"))


func files_of(extensions: Array) -> Array:
	return Array(job.files).filter(func(path): return path.get_extension().to_lower() in extensions and (job.addons or not path.begins_with("res://addons/")))


static func text_of(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_TEXT_BYTES: return ""
	return file.get_buffer(file.get_length()).get_string_from_utf8()


# The source with its comments blanked, so that positions stay the same.
func without_comments(source: String) -> String:
	var parts := PackedStringArray()
	var from := 0
	for token in _tokens.search_all(source):
		if not token.get_string().begins_with("#"): continue
		parts.append(source.substr(from, token.get_start() - from))
		parts.append(" ".repeat(token.get_end() - token.get_start()))
		from = token.get_end()
	parts.append(source.substr(from))
	return "".join(parts)


# Where the texts are, as [start, end, start, end…].
func texts_in(source: String) -> PackedInt32Array:
	var spans := PackedInt32Array()
	for token in _tokens.search_all(source):
		if token.get_string().begins_with("#"): continue
		spans.append(token.get_start())
		spans.append(token.get_end())
	return spans


static func is_in_text(spans: PackedInt32Array, position: int) -> bool:
	return spans.bsearch(position, false) % 2 == 1


static func line_starts(source: String) -> PackedInt32Array:
	var starts := PackedInt32Array([0])
	var at := source.find("\n")
	while at >= 0:
		starts.append(at + 1)
		at = source.find("\n", at + 1)
	return starts


static func line_at(starts: PackedInt32Array, position: int) -> int:
	return starts.bsearch(position, false)
