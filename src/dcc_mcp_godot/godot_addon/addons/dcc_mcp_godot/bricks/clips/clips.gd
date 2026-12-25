extends Node
## Keeps the last seconds of the game, so that a great moment can be saved after
## it happened: F8, and there is a file to post, with a slow replay and a caption.
## Nothing leaves the computer: files go to the folder of the game.
##
## [codeblock]
## Clips.save()                              # the last seconds
## Clips.save("Tout était sous contrôle.")   # with these words
## Clips.mark()                              # the moment the replay will show
## [/codeblock]

signal saved(files: PackedStringArray)
signal failed(reason: String)

const JOKES := {
	"en": ["Everything was under control.", "Me: it's an easy level", "Five seconds before disaster", "Nobody will ever know", "It worked in my head", "A professional at work", "Plan A was perfect", "This is fine", "Wait for it...", "I meant to do that"],
	"fr": ["Tout était sous contrôle.", "Moi : « il est facile, ce niveau »", "Cinq secondes avant le drame", "Personne ne le saura jamais", "Dans ma tête, ça marchait", "Un professionnel au travail", "Le plan A était parfait", "Tout va bien", "Attendez la fin...", "C'était voulu"],
}

## Seconds kept. More of them need more memory: about 1 MB for two seconds.
@export_range(2.0, 30.0, 0.5) var seconds := 8.0
@export_range(8, 30) var pictures_per_second := 15
## Height of the pictures kept, in pixels.
@export_range(180, 1080, 2) var height := 540
## tall is for phones: the game in the middle, the words above.
@export_enum("wide", "tall", "square") var shape := "tall"
## How much of the sides a tall or square clip may cut, to show the middle larger.
@export_range(0.0, 0.6, 0.05) var crop := 0.25
@export var hotkey := KEY_F8
## Play the marked moment again, slowly.
@export var replay := true
## A joke when no words are given.
@export var jokes := true
## The name of the game at the bottom: a clip that travels should say from where.
@export var signature := true
## Propose the key when the feel brick plays one of these.
@export var moments: Array[StringName] = [&"death", &"win", &"explosion"]
@export var show_messages := true
@export_group("Files")
@export var folder := "user://clips"
## Show the file in its folder once it is written.
@export var open_folder := true
## auto writes an MP4 when ffmpeg is on this computer (test builds only), or else
## an animated WebP and an AVI with sound.
@export_enum("auto", "webp", "avi", "mp4") var format := "auto"
@export_range(0.3, 1.0, 0.05) var quality := 0.72

var recording := true

const Writer := preload("res://bricks/clips/clip_writer.gd")
const SLOW := 0.4

var _can_draw := DisplayServer.get_name() != "headless"
var _device: RenderingDevice
var _small: SubViewport
var _frames: Array[Dictionary] = []
var _lock := Mutex.new()
var _tasks: Array[int] = []
var _threads: Array[Thread] = []
var _left := 0
var _next := 0
var _capture: AudioEffectCapture
var _sound: Array[Dictionary] = []
var _marked := -1
var _job := {}
var _toast: Label
var _toast_left := 0.0
var _offered := -100000
var _has_ffmpeg := ""


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = 2000
	_device = RenderingServer.get_rendering_device()
	_small = SubViewport.new()
	_small.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_small.disable_3d = true
	add_child(_small)
	if _can_draw:
		var picture := TextureRect.new()
		picture.texture = get_tree().root.get_texture()
		picture.set_anchors_preset(Control.PRESET_FULL_RECT)
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_small.add_child(picture)
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 1.0
	AudioServer.add_bus_effect(0, _capture)
	var layer := CanvasLayer.new()
	layer.layer = 99
	add_child(layer)
	_toast = Label.new()
	_toast.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_toast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_left = 18
	_toast.offset_bottom = -14
	_toast.add_theme_font_size_override("font_size", 18)
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.add_theme_color_override("font_outline_color", Color("201430"))
	_toast.hide()
	layer.add_child(_toast)
	var feel := get_node_or_null("/root/Feel")
	if feel != null: feel.played.connect(_on_moment)


func _exit_tree() -> void:
	_left = 0
	for thread in _threads: thread.wait_to_finish()
	_threads.clear()
	for task in _tasks: WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()
	for index in range(AudioServer.get_bus_effect_count(0) - 1, -1, -1):
		if AudioServer.get_bus_effect(0, index) == _capture: AudioServer.remove_bus_effect(0, index)


func _unhandled_key_input(event: InputEvent) -> void:
	if hotkey != KEY_NONE and event is InputEventKey and event.pressed and not event.echo and event.keycode == hotkey: save()


# --- What a game calls ----------------------------------------------------------

## Remember this instant: the replay shows it.
func mark() -> void:
	_marked = Time.get_ticks_msec()


## Seconds that could be saved now.
func available() -> float:
	return 0.0 if _frames.size() < 2 else (_frames[-1].at - _frames[0].at) / 1000.0


## Save the last seconds. [param after] waits a little, to keep what follows.
func save(caption := "", after := 0.0) -> void:
	if not _job.is_empty(): return
	if after > 0.0: await get_tree().create_timer(after, true, false, true).timeout
	if _frames.size() < 2 or not _job.is_empty():
		if _job.is_empty(): _fail("There is nothing to save yet" if _can_draw else "This game draws nothing: there is no picture to keep")
		return
	_say("Clip…", 60.0)
	var words := caption
	if words.is_empty() and jokes:
		var lines: Array = JOKES["fr" if TranslationServer.get_locale().begins_with("fr") else "en"]
		words = lines[randi() % lines.size()]
	_lock.lock()
	var frames := _frames.duplicate()
	_lock.unlock()
	_job = {"frames": frames, "stage": "preparing"}
	var source := Image.new()
	source.load_jpg_from_buffer(frames[0].data)
	var size := source.get_size()
	var out := size
	if shape == "tall": out = Vector2i(height, height * 16 / 9)
	elif shape == "square": out = Vector2i(height, height)
	out = Vector2i(out.x & ~1, out.y & ~1)
	_job.size = out
	_job.list = _plan(frames)
	_job.lengths = PackedInt32Array()
	for shot in _job.list: _job.lengths.append(shot.length)
	var kind := format
	if kind == "auto": kind = "mp4" if await _ffmpeg() else "both"
	if OS.has_feature("web"): kind = "webp"
	_job.kind = kind
	_job.title = await _text_picture(words, out, true) if not words.is_empty() else null
	_job.foot = await _text_picture(str(ProjectSettings.get_setting("application/config/name", "")), out, false) if signature else null
	# The threads cannot ask a window for its size.
	if _job.title != null: _job.title_top = _title_top(out, _job.title.get_size(), Vector2(size.x * (1.0 - crop), size.y))
	_job.webp = []
	_job.jpg = []
	_job.webp.resize(_job.list.size())
	_job.jpg.resize(_job.list.size())
	await _in_threads(_compose, _job.list.size())
	_job.sound = _sound_of(frames)
	await _in_threads(func(_index: int) -> void: _assemble(), 1)
	await _write()


# Threads of our own. In those of the engine, the game itself could be given a
# picture to make while it waits for a drawing task, and would stop meanwhile.
func _in_threads(work: Callable, count: int) -> void:
	if not OS.has_feature("threads"):
		for index in count:
			work.call(index)
			await get_tree().process_frame
		return
	_left = count
	var run := func() -> void:
		while true:
			_lock.lock()
			_left -= 1
			var index := _left
			_lock.unlock()
			if index < 0: return
			work.call(index)
	for number in clampi(OS.get_processor_count() / 3, 1, count):
		var thread := Thread.new()
		_threads.append(thread)
		thread.start(run, Thread.PRIORITY_LOW)
	while _threads.any(func(thread: Thread) -> bool: return thread.is_alive()): await get_tree().process_frame
	for thread in _threads: thread.wait_to_finish()
	_threads.clear()


# --- Keeping the last seconds ---------------------------------------------------

func _process(delta: float) -> void:
	_toast_left -= delta / maxf(0.001, Engine.time_scale)
	_toast.visible = _toast_left > 0.0 and show_messages
	_tasks = _tasks.filter(func(task):
		if not WorkerThreadPool.is_task_completed(task): return true
		WorkerThreadPool.wait_for_task_completion(task)
		return false)
	if not recording: return
	_keep_sound()
	var now := Time.get_ticks_usec()
	if not _can_draw or now < _next: return
	# A game that is late loses a picture, and does not try to catch up.
	_next = maxi(_next + 1000000 / pictures_per_second, now - 1000000 / pictures_per_second)
	if _tasks.size() < 6: _shoot()


# The picture is made small on the graphics card, then read without stopping it.
func _shoot() -> void:
	var view := get_tree().root.get_visible_rect().size
	if view.x < 8 or view.y < 8: return
	var wanted := Vector2i(int(height * view.x / view.y) & ~1, height & ~1)
	if _small.size != wanted: _small.size = wanted
	_small.render_target_update_mode = SubViewport.UPDATE_ONCE
	var at := Time.get_ticks_msec()
	await RenderingServer.frame_post_draw
	if not is_inside_tree(): return
	if _device != null:
		var texture := RenderingServer.texture_get_rd_texture(_small.get_texture().get_rid())
		if texture.is_valid() and _device.texture_get_data_async(texture, 0, _receive.bind(at, wanted)) == OK: return
	var image := _small.get_texture().get_image()
	if image != null and not image.is_empty(): _receive(image.get_data(), at, wanted, image.get_format())


func _receive(data: PackedByteArray, at: int, size: Vector2i, kind := Image.FORMAT_RGBA8) -> void:
	if data.is_empty() or not is_inside_tree(): return
	_tasks.append(WorkerThreadPool.add_task(_pack.bind(data, at, size, kind), false, "Clips: picture"))


func _pack(data: PackedByteArray, at: int, size: Vector2i, kind: Image.Format) -> void:
	if data.size() != Image.create_empty(size.x, size.y, false, kind).get_data_size(): return
	var image := Image.create_from_data(size.x, size.y, false, kind, data)
	image.convert(Image.FORMAT_RGB8)
	var packed := {"at": at, "data": image.save_jpg_to_buffer(0.9)}
	_lock.lock()
	var place := _frames.size()
	while place > 0 and _frames[place - 1].at > at: place -= 1
	_frames.insert(place, packed)
	while _frames.size() > 2 and _frames[-1].at - _frames[0].at > seconds * 1000.0: _frames.pop_front()
	_lock.unlock()


func _keep_sound() -> void:
	var count := _capture.get_frames_available()
	if count <= 0: return
	_sound.append({"at": Time.get_ticks_msec(), "samples": _capture.get_buffer(count)})
	while _sound.size() > 2 and _sound[-1].at - _sound[0].at > (seconds + 1.0) * 1000.0: _sound.pop_front()


# --- Making the clip ------------------------------------------------------------

# Every picture once, then the marked moment again, slowly.
func _plan(frames: Array) -> Array:
	var list := []
	var step := 1000.0 / pictures_per_second
	var start: int = frames[0].at
	var end: int = frames[-1].at
	list.append_array(_shots(frames, start, end, step, 1.0))
	_job.replay = []
	if replay and end - start > 2500:
		var middle := _marked if _marked > start + 500 and _marked <= end else end - 700
		var from := maxi(start, middle - 900)
		var to := mini(end, middle + 600)
		_job.replay = [from, to]
		list.append_array(_shots(frames, from, to, step, SLOW))
	return list


func _shots(frames: Array, from: int, to: int, step: float, pace: float) -> Array:
	var list := []
	var place := 0
	var count := int((to - from) / pace / step)
	for index in count:
		var time := from + index * step * pace
		while place + 1 < frames.size() and frames[place + 1].at <= time: place += 1
		# Rounded so that the whole keeps its length.
		list.append({"frame": place, "length": roundi((index + 1) * step) - roundi(index * step), "slow": pace < 1.0, "along": index / float(maxi(1, count))})
	return list


# Runs in several threads, one picture each.
func _compose(index: int) -> void:
	var shot: Dictionary = _job.list[index]
	var image := Image.new()
	image.load_jpg_from_buffer(_job.frames[shot.frame].data)
	var size: Vector2i = _job.size
	if shot.slow:
		var close := 1.0 - 0.3 * smoothstep(0.0, 0.5, shot.along)
		var part := Vector2i(Vector2(image.get_size()) * close)
		image = image.get_region(Rect2i((image.get_size() - part) / 2, part))
	if image.get_size() != size: image = _frame_in(image, size)
	image.convert(Image.FORMAT_RGBA8)
	if shot.slow:
		# Two bars and a blinking dot say it is a replay without any word.
		for bar in 2: image.fill_rect(Rect2i(0, bar * (size.y - size.y / 40), size.x, size.y / 40), Color.BLACK)
		if int(shot.along * 8.0) % 2 == 0: image.fill_rect(Rect2i(size.x / 30, size.y / 40 + size.x / 30, size.x / 26, size.x / 26), Color("ff3b4e"))
	if _job.title != null: image.blend_rect(_job.title, Rect2i(Vector2i.ZERO, _job.title.get_size()), Vector2i(0, _job.title_top))
	if _job.foot != null: image.blend_rect(_job.foot, Rect2i(Vector2i.ZERO, _job.foot.get_size()), Vector2i(0, size.y - _job.foot.get_height() - size.y / 32))
	image.convert(Image.FORMAT_RGB8)
	if _job.kind in ["webp", "both"]: _job.webp[index] = image.save_webp_to_buffer(true, quality)
	if _job.kind != "webp": _job.jpg[index] = image.save_jpg_to_buffer(minf(1.0, quality + 0.15))


# The whole game in the middle; behind, the same picture, large and blurred.
func _frame_in(image: Image, size: Vector2i) -> Image:
	var back: Image = image.duplicate()
	var cut := Vector2(back.get_size())
	var ratio := size.x / float(size.y)
	cut = Vector2(minf(cut.x, cut.y * ratio), minf(cut.y, cut.x / ratio))
	back = back.get_region(Rect2i(Vector2i((Vector2(back.get_size()) - cut) / 2.0), Vector2i(cut)))
	back.resize(maxi(4, size.x / 40), maxi(4, size.y / 40), Image.INTERPOLATE_LANCZOS)
	back.adjust_bcs(0.5, 1.0, 1.15)
	back.resize(size.x, size.y, Image.INTERPOLATE_CUBIC)
	var shown := Vector2i(maxi(int(image.get_width() * (1.0 - crop)), mini(image.get_width(), int(image.get_height() * ratio))), image.get_height())
	image = image.get_region(Rect2i((image.get_size() - shown) / 2, shown))
	var zoom := minf(size.x / float(image.get_width()), size.y / float(image.get_height()))
	image.resize(maxi(2, int(image.get_width() * zoom)), maxi(2, int(image.get_height() * zoom)), Image.INTERPOLATE_BILINEAR)
	back.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), (size - image.get_size()) / 2)
	return back


# Above the game when there is room, over its top otherwise.
func _title_top(size: Vector2i, title: Vector2i, source: Vector2) -> int:
	var game := minf(size.y, size.x * source.y / source.x)
	var room := (size.y - game) / 2.0
	return int(room - title.y - size.y * 0.02) if room > title.y * 1.05 else size.y / 28


# Words are drawn once by the engine, then laid over every picture.
func _text_picture(text: String, size: Vector2i, large: bool) -> Image:
	if text.is_empty() or not _can_draw: return null
	var view := SubViewport.new()
	view.transparent_bg = true
	view.disable_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var label := Label.new()
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM if large else VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var letters := int(mini(size.x, size.y) * (0.082 if large else 0.04))
	label.add_theme_font_size_override("font_size", letters)
	label.add_theme_constant_override("outline_size", letters / 3)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	view.add_child(label)
	add_child(view)
	label.size.x = size.x * 0.92
	var tall := int(label.get_minimum_size().y + letters * 0.4)
	view.size = Vector2i(size.x, tall)
	label.position = Vector2(size.x * 0.04, 0)
	label.size = Vector2(size.x * 0.92, tall)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	view.queue_free()
	if image == null or image.is_empty(): return null
	image.convert(Image.FORMAT_RGBA8)
	return image


# The sound heard between the first and the last picture, then slowed for the replay.
func _sound_of(frames: Array) -> Dictionary:
	var rate := AudioServer.get_mix_rate()
	var all := PackedVector2Array()
	for part in _sound: all.append_array(part.samples)
	if all.is_empty(): return {}
	var last: int = _sound[-1].at
	var cut := func(from: int, to: int) -> PackedVector2Array:
		var end := all.size() - int((last - to) / 1000.0 * rate)
		var start := all.size() - int((last - from) / 1000.0 * rate)
		var piece := all.slice(maxi(0, start), clampi(end, 0, all.size()))
		if start >= 0: return piece
		var silence := PackedVector2Array()
		silence.resize(-start)
		silence.append_array(piece)
		return silence
	var parts := {"main": cut.call(frames[0].at, frames[-1].at), "rate": int(rate)}
	if not _job.replay.is_empty(): parts.again = cut.call(_job.replay[0], _job.replay[1])
	return parts


func _assemble() -> void:
	if _job.kind in ["webp", "both"]: _job.webp_file = Writer.webp(_job.webp, _job.lengths, _job.size)
	if _job.kind == "webp": return
	var sound := PackedByteArray()
	if not _job.sound.is_empty():
		sound = Writer.pcm(_job.sound.main)
		var wanted := int(_job.list.filter(func(shot): return not shot.slow).size() * _job.sound.rate / float(pictures_per_second)) * 4
		sound.resize(wanted)
		if _job.sound.has("again"): sound.append_array(Writer.pcm(_job.sound.again, 1.0 / SLOW))
	_job.avi_file = Writer.avi(_job.jpg, pictures_per_second, _job.size, sound, _job.sound.get("rate", 44100))


func _write() -> void:
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var base := folder.path_join("clip_" + stamp)
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(_job.webp_file, "clip_%s.webp" % stamp, "image/webp")
		return _finish(PackedStringArray(["clip_%s.webp" % stamp]))
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder)) != OK: return _fail("The folder %s cannot be written" % folder)
	var files := PackedStringArray()
	for kind in ["webp", "avi"]:
		if not _job.has(kind + "_file"): continue
		var file := FileAccess.open("%s.%s" % [base, kind], FileAccess.WRITE)
		if file == null: return _fail("The clip cannot be written: %s" % error_string(FileAccess.get_open_error()))
		file.store_buffer(_job[kind + "_file"])
		file.close()
		files.append("%s.%s" % [base, kind])
	if _job.kind == "mp4":
		var from := ProjectSettings.globalize_path(base)
		var process := OS.create_process("ffmpeg", ["-y", "-loglevel", "error", "-i", from + ".avi", "-c:v", "libx264", "-preset", "fast", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", from + ".mp4"])
		while process > 0 and OS.is_process_running(process): await get_tree().process_frame
		# Without a result, the AVI stays: the moment is not lost.
		if process > 0 and OS.get_process_exit_code(process) == 0 and FileAccess.file_exists(base + ".mp4"):
			DirAccess.remove_absolute(from + ".avi")
			files = PackedStringArray([base + ".mp4"])
	_finish(files)


func _finish(files: PackedStringArray) -> void:
	_job = {}
	_say("Clip : %s" % files[0].get_file(), 4.0)
	if open_folder and not OS.has_feature("web") and _can_draw: OS.shell_show_in_file_manager(ProjectSettings.globalize_path(files[0]))
	saved.emit(files)


func _fail(reason: String) -> void:
	_job = {}
	_say(reason, 4.0)
	failed.emit(reason)


# --- Small helpers --------------------------------------------------------------

# Only while testing: a game that is sold does not start programs it finds.
func _ffmpeg() -> bool:
	if not OS.is_debug_build() or not OS.has_feature("pc"): return false
	if _has_ffmpeg.is_empty():
		# Looking for a program takes time: the game goes on meanwhile.
		await _in_threads(func(_index: int) -> void: _has_ffmpeg = "yes" if OS.execute("ffmpeg", ["-version"], []) == 0 else "no", 1)
	return _has_ffmpeg == "yes"


func _on_moment(moment: StringName, _power: float, _target: Node) -> void:
	if moment not in moments: return
	mark()
	var now := Time.get_ticks_msec()
	if hotkey == KEY_NONE or now - _offered < 25000 or not _job.is_empty() or not _can_draw: return
	_offered = now
	_say(("%s : garder ce moment" if TranslationServer.get_locale().begins_with("fr") else "%s: keep this moment") % OS.get_keycode_string(hotkey), 3.0)


func _say(text: String, time: float) -> void:
	_toast.text = text
	_toast_left = time
