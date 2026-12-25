@tool
extends RefCounted
# Writes a piece of music as notes: four phrases A A B A that lead back to the
# start, so that it can play for hours. The same words and the same seed always
# give the same piece. music_maker.gd turns the notes into sound.
#
# A tune is not drawn at random: a short motif is written, repeated and answered,
# then many tries are marked by the rules that make a melody easy to sing, and
# the best one is kept.

const Styles = preload("res://addons/dcc_mcp_godot/music_styles.gd")

const KEYS := ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
const FLAT_KEYS := ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
const FLATS := {"DB": 1, "EB": 3, "GB": 6, "AB": 8, "BB": 10}
const LAYERS := ["chords", "melody", "bass", "drums", "extra"]
const STEPS_IN_BAR := 16
const PHRASE := 4
const TRIES := 120


# {"error"} or a piece:
#   tempo, key, scale, bars, chords, layers {name: {instrument, notes, step}}
# A note is {at, length} in beats, {pitch} in MIDI numbers and {level}.
static func compose(options: Dictionary) -> Dictionary:
	var random := RandomNumberGenerator.new()
	random.seed = int(options.get("seed", 1))
	var name: String = options.get("style", "cartoon")
	if name == "surprise": name = Styles.STYLES.keys()[random.randi() % Styles.STYLES.size()]
	if not Styles.STYLES.has(name): return {"error": "style must be surprise or one of %s" % ", ".join(Styles.STYLES.keys())}
	var style: Dictionary = Styles.STYLES[name].duplicate(true)
	var scale: String = options.get("scale", style.scale)
	if not Styles.SCALES.has(scale): return {"error": "scale must be one of %s" % ", ".join(Styles.SCALES.keys())}
	var key: int = style.keys[random.randi() % style.keys.size()]
	if options.has("key"):
		key = key_of(str(options.key))
		if key < 0: return {"error": "key must be a note such as C, F# or Bb"}
	if options.has("lead"):
		if not Styles.PROGRAMS.has(options.lead): return {"error": "lead must be one of %s" % ", ".join(Styles.PROGRAMS.keys())}
		style.melody = options.lead
	var bars: int = options.get("bars", 16)
	var tempo := float(options.get("tempo", random.randi_range(style.tempo[0], style.tempo[1])))
	var phrases := _form(style, random, bars)
	var chords := []
	for phrase in phrases: chords.append_array(phrase.chords)
	# F major has a B flat, not an A sharp.
	var names := FLAT_KEYS if key in ([1, 3, 5, 8, 10] if scale in ["major", "lydian", "mixolydian"] else [0, 2, 3, 5, 7, 10]) else KEYS
	var piece := {"style": name, "seed": int(options.get("seed", 1)), "tempo": tempo, "key": names[key], "scale": scale, "bars": bars, "beats": bars * 4, "swing": float(style.swing), "chords": chords.map(func(chord): return names[(key + chord[0]) % 12] + _kind_name(chord[1])), "layers": {}}
	var tune := _melody(style, phrases, key, Styles.SCALES[scale], random)
	piece.layers.chords = {"instrument": style.chords[0], "notes": _pattern(style.chords, chords, key, 60, piece.swing, 1.0)}
	piece.layers.melody = {"instrument": style.melody, "notes": _swung(tune, piece.swing)}
	piece.layers.bass = {"instrument": style.bass[0], "notes": _bass(style, chords, key, Styles.SCALES[scale], piece.swing)}
	piece.layers.drums = {"instrument": "drums", "notes": _drums(style, bars, random, piece.swing)}
	piece.layers.extra = {"instrument": style.extra[0], "notes": _pattern(style.extra, chords, key, 72, piece.swing, 0.8)}
	if style.has("double"): piece.layers.melody.double = {"instrument": style.double[0], "notes": _second_voice(piece.layers.melody.notes, style.double[1], bars)}
	for layer in LAYERS: piece.layers[layer].step = Styles.STEPS[layer]
	piece.stingers = _stingers(style, key, Styles.SCALES[scale])
	piece.checks = judge(tune, chords, key, Styles.SCALES[scale])
	return piece


static func key_of(text: String) -> int:
	var name := text.strip_edges().split(" ")[0].to_upper()
	return KEYS.find(name) if name in KEYS else FLATS.get(name, -1)


static func _kind_name(kind: String) -> String:
	return "" if kind == "M" else kind


# --- Form and chords ------------------------------------------------------------

# A A' B A'': the ear knows the tune the second time, wants a change the third,
# and is glad to come home. Each phrase is four bars.
static func _form(style: Dictionary, random: RandomNumberGenerator, bars: int) -> Array:
	var a: Array = style.a[random.randi() % style.a.size()]
	var b: Array = style.b[random.randi() % style.b.size()]
	var letters: Array = {4: ["a"], 8: ["a", "z"], 16: ["a", "a", "b", "z"], 32: ["a", "a", "b", "a", "c", "c", "b", "z"]}.get(bars, ["a", "a", "b", "z"])
	var c: Array = style.a[random.randi() % style.a.size()]
	# The last phrase closes the door: a chord that wants to go home, then home.
	var away: Array = {"major": [7, "7"], "harmonic": [7, "7"], "lydian": [2, "M"], "phrygian": [1, "M"]}.get(style.scale, [10, "M"])
	var z: Array = a.slice(0, 2) + [away, a[0] if a[0][0] == 0 else [0, "M" if style.scale in ["major", "lydian", "mixolydian"] else "m"]]
	return letters.map(func(letter): return {"letter": letter, "chords": {"a": a, "z": z, "b": b, "c": c}[letter].duplicate(true)})


static func _tones(chord: Array, key: int) -> Array:
	return Styles.CHORDS[chord[1]].map(func(tone): return (key + chord[0] + tone) % 12)


# The notes of a chord around `middle`, moving as little as possible from the
# chord before: hands of a pianist, not blocks that jump.
static func _voicing(chord: Array, key: int, middle: int, before: Array) -> Array:
	var tones := _tones(chord, key)
	var best := []
	var best_cost := INF
	for start in range(middle - 9, middle + 6):
		if start % 12 not in tones: continue
		var notes := [start]
		var order := tones.slice(tones.find(start % 12)) + tones.slice(0, tones.find(start % 12))
		for tone in order.slice(1):
			var next: int = notes[-1] + 1
			while next % 12 != tone: next += 1
			notes.append(next)
		var center: float = notes.reduce(func(sum, note): return sum + note, 0.0) / notes.size()
		var cost := absf(center - middle) * 0.6
		for index in mini(before.size(), notes.size()): cost += absf(notes[index] - before[index])
		if cost < best_cost:
			best_cost = cost
			best = notes
	return best


# --- Accompaniment --------------------------------------------------------------

static func _step_time(step: int, swing: float) -> float:
	# The second half of each beat comes a little late.
	return step / 4.0 + (swing * 0.5 if step % 4 == 2 else (swing * 0.25 if step % 2 == 1 else 0.0))


static func _length(pattern: String, step: int) -> int:
	var length := 1
	while step + length < pattern.length() and pattern[step + length] == "-": length += 1
	return length


static func _pattern(part: Array, chords: Array, key: int, middle: int, swing: float, level: float) -> Array:
	var notes := []
	var before := []
	var pattern: String = part[1]
	for bar in chords.size():
		var voicing := _voicing(chords[bar], key, middle, before)
		before = voicing
		for step in STEPS_IN_BAR:
			var letter := pattern[(bar * STEPS_IN_BAR + step) % pattern.length()]
			if letter in [".", "-"]: continue
			var at := bar * 4 + _step_time(step, swing)
			var length := _length(pattern, (bar * STEPS_IN_BAR + step) % pattern.length()) / 4.0
			var accent := level * (1.0 if step % 4 == 0 else 0.85)
			if letter == "c":
				for index in voicing.size(): notes.append({"at": at, "length": length, "pitch": voicing[index], "level": accent, "place": index})
			else:
				var index := int(letter)
				notes.append({"at": at, "length": length, "pitch": voicing[index % voicing.size()] + 12 * (index / voicing.size()), "level": accent, "place": index})
	return notes


static func _bass(style: Dictionary, chords: Array, key: int, scale: Array, swing: float) -> Array:
	var notes := []
	var pattern: String = style.bass[1]
	for bar in chords.size():
		var chord: Array = chords[bar]
		var root: int = 36 + (key + chord[0]) % 12
		if root > 43: root -= 12
		var next: int = 36 + (key + chords[(bar + 1) % chords.size()][0]) % 12
		if next > 43: next -= 12
		var third: int = Styles.CHORDS[chord[1]][1]
		for step in STEPS_IN_BAR:
			var letter := pattern[(bar * STEPS_IN_BAR + step) % pattern.length()]
			if letter in [".", "-"]: continue
			var pitch := root
			match letter:
				"5": pitch = root + (6 if 6 in Styles.CHORDS[chord[1]] else 7)
				"8": pitch = root + 12
				"3": pitch = root + third
				"n": pitch = next - 1 if next > root else next + (1 if next != root else 7)
			notes.append({"at": bar * 4 + _step_time(step, swing), "length": _length(pattern, (bar * STEPS_IN_BAR + step) % pattern.length()) / 4.0, "pitch": pitch, "level": 1.0 if step % 8 == 0 else 0.85})
	return notes


static func _drums(style: Dictionary, bars: int, random: RandomNumberGenerator, swing: float) -> Array:
	var notes := []
	for bar in bars:
		var filling := bar % PHRASE == PHRASE - 1
		var patterns: Dictionary = style.fill if filling else style.drums
		for drum in patterns:
			# A crash or the crackle of a record once for each phrase is enough.
			if drum in ["crash", "dust"] and bar % PHRASE != 0 and not (filling and drum == "crash"): continue
			for step in STEPS_IN_BAR:
				var letter: String = patterns[drum][step]
				if letter == ".": continue
				var level: float = {"X": 1.0, "x": 0.8, "o": 0.45}[letter] * random.randf_range(0.9, 1.0)
				notes.append({"at": bar * 4 + _step_time(step, swing), "length": 0.25, "drum": drum, "level": level})
	return notes


# --- Melody ---------------------------------------------------------------------

static func _pitch(degree: int, key: int, scale: Array) -> int:
	return 60 + key + scale[posmod(degree, scale.size())] + 12 * floori(degree / float(scale.size()))


static func _nearest(degree: int, chord: Array, key: int, scale: Array) -> int:
	var tones := _tones(chord, key)
	for distance in [0, -1, 1, -2, 2, -3, 3]:
		if _pitch(degree + distance, key, scale) % 12 in tones: return degree + distance
	return degree


static func _melody(style: Dictionary, phrases: Array, key: int, scale: Array, random: RandomNumberGenerator) -> Array:
	var cells: Array = Styles.RHYTHMS[style.rhythm]
	# The middle of the range, in steps of the scale from the key.
	var middle := 0
	while _pitch(middle + 1, key, scale) <= style.high - 6: middle += 1
	while _pitch(middle, key, scale) > style.high - 6: middle -= 1
	var best := []
	var best_mark := -INF
	for attempt in TRIES:
		var motifs := {}
		for letter in ["a", "b", "c"]:
			var first: String = cells[random.randi() % cells.size()]
			motifs[letter] = {"cells": [first, cells[random.randi() % cells.size()], first, "x-----x-x-------" if style.rhythm != "sparse" else "x-------........"], "moves": range(PHRASE).map(func(_bar): return _contour(random)), "start": middle + random.randi_range(-2, 2) + (2 if letter == "b" else 0)}
			motifs[letter].moves[2] = motifs[letter].moves[0]
			# Said twice, a phrase ends another way the second time.
			motifs[letter].turn = _contour(random)
		var notes := []
		var chords := []
		var last := middle
		for index in phrases.size():
			var phrase: Dictionary = phrases[index]
			var motif: Dictionary = motifs["a" if phrase.letter == "z" else phrase.letter]
			for bar in PHRASE:
				var chord: Array = phrase.chords[bar]
				var ending := bar == PHRASE - 1
				var start: int = motif.start if bar in [0, 2] else last
				last = _bar(notes, (index * PHRASE + bar) * 4.0, motif.cells[bar], motif.turn if ending and index % 2 == 1 else motif.moves[bar], start, chord, key, scale)
				if ending: _land(notes, phrase.letter == "z", chord, key, scale)
			chords.append_array(phrase.chords)
		var mark := _mark(notes, chords, key, style.high)
		if mark > best_mark:
			best_mark = mark
			best = notes
	for note in best:
		note.length = maxf(0.12, note.length * style.short)
		note.level = 1.0 if fmod(note.at, 2.0) == 0.0 else (0.88 if fmod(note.at, 1.0) == 0.0 else 0.76)
	if style.grace > 0.0: _add_graces(best, style.grace, random)
	return best


# Where the tune goes inside one bar: mostly to the neighbour, rarely a leap,
# and after a leap it comes back.
static func _contour(random: RandomNumberGenerator) -> Array:
	var moves := []
	var back := 0
	for index in STEPS_IN_BAR:
		var move: int = back if back != 0 else [1, 1, 1, -1, -1, -1, 2, -2, 0, 3, -3, 4][random.randi() % 12]
		back = -signi(move) if absi(move) >= 3 else 0
		moves.append(move)
	return moves


static func _bar(notes: Array, at: float, cell: String, moves: Array, start: int, chord: Array, key: int, scale: Array) -> int:
	var degree := start
	var count := 0
	for step in STEPS_IN_BAR:
		if cell[step] != "x": continue
		if count > 0: degree += moves[count]
		# On the strong beats the tune agrees with the chord. Between them it walks.
		if step % 8 == 0 or _length(cell, step) >= 4: degree = _nearest(degree, chord, key, scale)
		notes.append({"at": at + step / 4.0, "length": _length(cell, step) / 4.0, "pitch": _pitch(degree, key, scale), "degree": degree})
		count += 1
	return degree


# The end of a phrase asks a question; the end of the last one answers it.
static func _land(notes: Array, home: bool, chord: Array, key: int, scale: Array) -> void:
	var note: Dictionary = notes[-1]
	var wanted := _nearest(note.degree, chord, key, scale)
	if home:
		var size := scale.size()
		var tonic: int = roundi(note.degree / float(size)) * size
		if key % 12 in _tones(chord, key): wanted = tonic
	note.degree = wanted
	note.pitch = _pitch(wanted, key, scale)


static func _mark(notes: Array, chords: Array, key: int, high: int) -> float:
	var mark := 0.0
	var pitches := notes.map(func(note): return note.pitch)
	var top: int = pitches.max()
	var bottom: int = pitches.min()
	mark -= maxi(0, top - high) * 6.0 + maxi(0, top - bottom - 14) * 4.0 + maxi(0, 8 - (top - bottom)) * 3.0
	# One summit, in the second half, is a story. The same one everywhere is not.
	var tops := range(notes.size()).filter(func(index): return pitches[index] == top)
	mark -= maxi(0, tops.size() - 3) * 1.5
	if notes[tops[0]].at > chords.size() * 1.6: mark += 5.0
	var steps := 0
	var same := 0
	for index in range(1, notes.size()):
		var leap: int = pitches[index] - pitches[index - 1]
		if absi(leap) <= 2 and leap != 0: steps += 1
		if absi(leap) > 7: mark -= (absi(leap) - 7) * 1.6
		if absi(leap) == 6: mark -= 3.0
		same = same + 1 if leap == 0 else 0
		if same >= 2: mark -= 2.5
		if index > 1 and absi(leap) >= 5 and absi(pitches[index - 1] - pitches[index - 2]) >= 5 and signi(leap) == signi(pitches[index - 1] - pitches[index - 2]): mark -= 4.0
	mark -= absf(steps / float(notes.size()) - 0.6) * 25.0
	for note in notes:
		if note.length < 0.75: continue
		# A long note a semitone above the chord grates.
		var tones := _tones(chords[int(note.at / 4.0)], key)
		if note.pitch % 12 not in tones and (note.pitch - 1) % 12 in tones: mark -= 5.0
	var different := {}
	for pitch in pitches: different[pitch] = true
	return mark + minf(different.size(), 8) * 1.2


static func _add_graces(notes: Array, chance: float, random: RandomNumberGenerator) -> void:
	for note in notes.duplicate():
		if note.at < 0.5 or note.length < 0.2 or random.randf() > chance or fmod(note.at, 1.0) != 0.0: continue
		notes.append({"at": note.at - 0.11, "length": 0.09, "pitch": note.pitch - 1, "level": note.level * 0.6, "grace": true})


static func _swung(notes: Array, swing: float) -> Array:
	return notes.map(func(note):
		var copy: Dictionary = note.duplicate()
		var step := roundi(note.at * 4.0)
		if is_equal_approx(note.at * 4.0, step): copy.at = step / STEPS_IN_BAR * 4 + _step_time(step % STEPS_IN_BAR, swing)
		return copy)


# A second player joins for the last phrase only: the piece grows.
static func _second_voice(notes: Array, distance: int, bars: int) -> Array:
	var from := (bars - PHRASE) * 4.0 if bars > PHRASE else 0.0
	return notes.filter(func(note): return note.at >= from).map(func(note): return note.merged({"pitch": note.pitch + distance, "level": note.level * 0.6}, true))


# --- Stingers and marks ---------------------------------------------------------

# Three short phrases in the same key, for what happens in the game.
static func _stingers(style: Dictionary, key: int, scale: Array) -> Dictionary:
	var base := 60 + key + (12 if key < 6 else 0)
	var third: int = scale[2]
	var lead: String = style.melody
	var win := []
	for index in 5: win.append({"at": index * 0.25, "length": 0.22 if index < 4 else 1.6, "pitch": base + [0, 4, 7, 12, 16][index], "level": 0.8 + index * 0.05, "with": lead})
	for tone in [0, 4, 7]: win.append({"at": 1.0, "length": 1.6, "pitch": base - 12 + tone, "level": 0.6, "with": "brass"})
	var lose := []
	for index in 4: lose.append({"at": index * 0.75, "length": 0.65 if index < 3 else 1.8, "pitch": base - 5 - index, "level": 0.95, "with": "sadhorn"})
	var surprise := []
	for index in 6: surprise.append({"at": index * 0.125, "length": 0.12, "pitch": base + index * 3, "level": 0.5 + index * 0.08, "with": "pizzicato"})
	for tone in [0, 6, third + 12]: surprise.append({"at": 0.8, "length": 0.8, "pitch": base + tone, "level": 0.8, "with": "strings"})
	return {"win": win, "lose": lose, "surprise": surprise}


# What can be said of a tune without ears.
static func judge(notes: Array, chords: Array, key: int, scale: Array) -> Dictionary:
	notes = notes.filter(func(note): return not note.has("grace"))
	var pitches := notes.map(func(note): return note.pitch)
	var in_scale := 0
	var strong := 0
	var agree := 0
	var steps := 0
	for index in notes.size():
		if (pitches[index] - key) % 12 in scale: in_scale += 1
		if is_zero_approx(fmod(notes[index].at, 2.0)):
			strong += 1
			if pitches[index] % 12 in _tones(chords[int(notes[index].at / 4.0)], key): agree += 1
		if index > 0 and absi(pitches[index] - pitches[index - 1]) <= 2: steps += 1
	return {"notes": notes.size(), "in_scale": snappedf(in_scale / float(notes.size()), 0.01), "agrees_with_chords": snappedf(agree / float(maxi(1, strong)), 0.01), "steps": snappedf(steps / float(maxi(1, notes.size() - 1)), 0.01), "range": pitches.max() - pitches.min()}
