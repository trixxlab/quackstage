extends RefCounted
# Turns pictures and sound into files that others can open: an animated WebP, or
# an AVI with sound. Written by hand from the two formats, no library is needed.


# `pictures` are still WebP files, `lengths` their durations in milliseconds.
static func webp(pictures: Array, lengths: PackedInt32Array, size: Vector2i) -> PackedByteArray:
	var body := PackedByteArray()
	var canvas := PackedByteArray([0x02, 0, 0, 0])
	canvas.append_array(_three(size.x - 1))
	canvas.append_array(_three(size.y - 1))
	body.append_array(_chunk("VP8X", canvas))
	# Black behind, played for ever.
	body.append_array(_chunk("ANIM", PackedByteArray([0, 0, 0, 255, 0, 0])))
	for index in pictures.size():
		var frame := PackedByteArray([0, 0, 0, 0, 0, 0])
		frame.append_array(_three(size.x - 1))
		frame.append_array(_three(size.y - 1))
		frame.append_array(_three(lengths[index]))
		frame.append(0x02)
		frame.append_array(_pixels(pictures[index]))
		body.append_array(_chunk("ANMF", frame))
	return _riff("WEBP", body)


# The parts of a still WebP that hold the picture itself.
static func _pixels(file: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	var at := 12
	while at + 8 <= file.size():
		var name := file.slice(at, at + 4).get_string_from_ascii()
		var length := file.decode_u32(at + 4)
		var whole := 8 + length + (length & 1)
		if name in ["VP8 ", "VP8L", "ALPH"]: out.append_array(file.slice(at, at + whole))
		at += whole
	return out


# `pictures` are JPEG files shown `fps` times each second. `sound` is 16-bit stereo.
static func avi(pictures: Array, fps: float, size: Vector2i, sound: PackedByteArray, rate: int) -> PackedByteArray:
	var biggest := 0
	for picture: PackedByteArray in pictures: biggest = maxi(biggest, picture.size())
	var with_sound := not sound.is_empty()
	var movie := "movi".to_ascii_buffer()
	var index := PackedByteArray()
	var sent := 0
	for number in pictures.size():
		index.append_array(_entry("00dc", movie.size(), pictures[number].size()))
		movie.append_array(_chunk("00dc", pictures[number]))
		if not with_sound: continue
		var until := mini(sound.size(), int((number + 1) * rate / fps) * 4)
		if until <= sent: continue
		index.append_array(_entry("01wb", movie.size(), until - sent))
		movie.append_array(_chunk("01wb", sound.slice(sent, until)))
		sent = until
	var main := _numbers([int(1000000.0 / fps), int(biggest * fps) + rate * 4, 0, 0x110, pictures.size(), 0, 2 if with_sound else 1, biggest, size.x, size.y, 0, 0, 0, 0])
	var picture_head := "vidsMJPG".to_ascii_buffer()
	picture_head.append_array(_numbers([0, 0, 0, 1000, int(fps * 1000.0), 0, pictures.size(), biggest, -1, 0, 0]))
	picture_head.append_array(_shorts([size.x, size.y]))
	var picture_format := _numbers([40, size.x, size.y])
	picture_format.append_array(_shorts([1, 24]))
	picture_format.append_array("MJPG".to_ascii_buffer())
	picture_format.append_array(_numbers([size.x * size.y * 3, 0, 0, 0, 0]))
	var head := "hdrl".to_ascii_buffer()
	head.append_array(_chunk("avih", main))
	head.append_array(_stream(picture_head, picture_format))
	if with_sound:
		var sound_head := "auds".to_ascii_buffer()
		sound_head.append_array(_numbers([1, 0, 0, 0, 1, rate, 0, sent / 4, rate, -1, 4, 0]))
		sound_head.append_array(_shorts([0, 0]))
		var sound_format := _shorts([1, 2])
		sound_format.append_array(_numbers([rate, rate * 4]))
		sound_format.append_array(_shorts([4, 16]))
		head.append_array(_stream(sound_head, sound_format))
	var body := _chunk("LIST", head)
	body.append_array(_chunk("LIST", movie))
	body.append_array(_chunk("idx1", index))
	return _riff("AVI ", body)


# Sound between -1 and 1, made into 16-bit stereo. `slower` stretches it: a replay.
static func pcm(sound: PackedVector2Array, slower := 1.0) -> PackedByteArray:
	var count := int(sound.size() * slower)
	var out := PackedByteArray()
	out.resize(count * 4)
	for index in count:
		var at := index / slower
		var from := int(at)
		var value := sound[from].lerp(sound[mini(from + 1, sound.size() - 1)], at - from) if slower != 1.0 else sound[from]
		out.encode_s16(index * 4, clampi(roundi(value.x * 32767.0), -32768, 32767))
		out.encode_s16(index * 4 + 2, clampi(roundi(value.y * 32767.0), -32768, 32767))
	return out


static func _stream(head: PackedByteArray, format: PackedByteArray) -> PackedByteArray:
	var out := "strl".to_ascii_buffer()
	out.append_array(_chunk("strh", head))
	out.append_array(_chunk("strf", format))
	return _chunk("LIST", out)


static func _entry(name: String, at: int, length: int) -> PackedByteArray:
	var out := name.to_ascii_buffer()
	out.append_array(_numbers([0x10, at, length]))
	return out


static func _riff(kind: String, body: PackedByteArray) -> PackedByteArray:
	var out := "RIFF".to_ascii_buffer()
	out.append_array(_numbers([body.size() + 4]))
	out.append_array(kind.to_ascii_buffer())
	out.append_array(body)
	return out


static func _chunk(name: String, data: PackedByteArray) -> PackedByteArray:
	var out := name.to_ascii_buffer()
	out.append_array(_numbers([data.size()]))
	out.append_array(data)
	if data.size() & 1: out.append(0)
	return out


static func _three(value: int) -> PackedByteArray:
	return PackedByteArray([value & 255, (value >> 8) & 255, (value >> 16) & 255])


static func _numbers(values: Array) -> PackedByteArray:
	return PackedInt32Array(values).to_byte_array()


static func _shorts(values: Array) -> PackedByteArray:
	var out := PackedByteArray()
	for value: int in values: out.append_array([value & 255, (value >> 8) & 255])
	return out
