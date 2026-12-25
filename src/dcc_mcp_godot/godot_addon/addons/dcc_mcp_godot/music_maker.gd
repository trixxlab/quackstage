@tool
extends RefCounted
# Plays the notes of music_composer.gd with the instruments of sound_synth.gd.
#
#   render   notes to sound, one thread for each layer
#   measure  what can be said of the result without ears
#   save     files an ordinary Godot project can play, and a .mid file
#
# Each layer is a loop of the same length. An AudioStreamSynchronized plays them
# together, so a game can bring them in and out without losing the beat.

const Synth = preload("res://addons/dcc_mcp_godot/sound_synth.gd")
const Styles = preload("res://addons/dcc_mcp_godot/music_styles.gd")
const Composer = preload("res://addons/dcc_mcp_godot/music_composer.gd")

const RATE := Synth.RATE
# How loud each layer is where it plays, in decibels, how far it is spread, how
# much of the room is heard on it, and how much its high notes are lifted.
const MIX := {
	"chords": [-25.0, 0.45, 0.35, 1.1], "melody": [-19.5, 0.12, 0.3, 1.0], "bass": [-20.5, 0.0, 0.0, 0.3],
	"drums": [-20.0, 0.3, 0.1, 1.3], "extra": [-25.0, 0.6, 0.4, 1.4],
}
const LOUDEST := 0.89


# --- Instruments ----------------------------------------------------------------

static func tone(name: String, pitch: float, hold: float) -> PackedFloat32Array:
	var f := Synth.hertz(pitch)
	match name:
		"xylophone": return Synth.struck(f, 0.7, [[1.0, 0.8, 0.16], [3.0, 0.35, 0.07], [6.1, 0.18, 0.03]], 0.25)
		"marimba": return Synth.struck(f, 1.0, [[1.0, 0.9, 0.3], [3.93, 0.28, 0.08], [9.2, 0.1, 0.03]], 0.12)
		"vibes": return Synth.struck(f, 2.4, [[1.0, 0.8, 0.9], [4.0, 0.16, 0.35], [10.0, 0.05, 0.06]], 0.04)
		"musicbox": return Synth.struck(f, 1.8, [[1.0, 0.7, 0.55], [2.003, 0.2, 0.3], [5.4, 0.16, 0.12], [8.9, 0.07, 0.05]], 0.06)
		"celesta": return Synth.struck(f, 1.4, [[1.0, 0.8, 0.45], [2.0, 0.12, 0.2], [4.0, 0.2, 0.12]], 0.05)
		"bell": return Synth.struck(f, 2.6, [[1.0, 0.7, 0.9], [2.0, 0.3, 0.6], [3.01, 0.2, 0.35], [4.2, 0.15, 0.2], [6.8, 0.07, 0.08]], 0.03)
		"steel": return Synth.struck(f, 1.0, [[1.0, 0.7, 0.28], [2.01, 0.42, 0.2], [3.02, 0.24, 0.12], [4.1, 0.14, 0.07]], 0.08)
		"clarinet": return Synth.synth(f, hold, {"wave": "square", "attack": 0.03, "decay": 0.2, "sustain": 0.8, "release": 0.07, "cutoff": f * 3.5 + 500, "resonance": 0.1, "breath": 0.03, "vibrato": 0.12})
		"flute": return Synth.synth(f, hold, {"wave": "triangle", "attack": 0.05, "decay": 0.2, "sustain": 0.8, "release": 0.09, "cutoff": f * 4.0 + 900, "breath": 0.09, "vibrato": 0.2, "vibrato_after": 0.2, "scoop": 0.3})
		"piccolo": return Synth.synth(f, hold, {"wave": "triangle", "attack": 0.02, "sustain": 0.8, "release": 0.06, "breath": 0.05, "cutoff": f * 5.0, "vibrato": 0.15})
		"whistle": return Synth.synth(f, hold, {"wave": "sine", "attack": 0.05, "sustain": 0.9, "release": 0.12, "breath": 0.03, "cutoff": 9000.0, "vibrato": 0.3, "vibrato_after": 0.18, "scoop": 1.6, "scoop_time": 0.045})
		"kazoo": return Synth.driven(Synth.voice(f, hold + 0.06, [[0.0, "o", -1.2, 0.0], [0.08, "a", 0.0, 1.0], [0.85, "a", 0.0, 0.9], [1.0, "o", -0.4, 0.0]], {"narrow": 4.0, "breath": 0.25, "rasp": 0.05, "size": 1.15, "vibrato": 0.18}), 2.6)
		"meow": return Synth.voice(f, maxf(0.28, hold + 0.1), [[0.0, "m", -3.0, 0.0], [0.12, "i", 0.0, 0.8], [0.45, "a", 0.0, 1.0], [0.8, "o", 0.0, 0.8], [1.0, "u", -4.0, 0.0]], {"size": 1.35, "breath": 0.06, "vibrato": 0.15, "narrow": 8.0})
		"duck": return Synth.voice(f * 0.5, 0.17, [[0.0, "e", 2.0, 0.0], [0.15, "a", 1.0, 1.0], [0.7, "e", -1.0, 0.8], [1.0, "e", -3.0, 0.0]], {"size": 1.5, "rasp": 0.35, "breath": 0.3, "narrow": 6.0})
		"trumpet": return _brass(f, hold, 7.0, 0.018, 0.5)
		"horn": return _brass(f, hold, 3.6, 0.06, 0.25)
		"brass": return _brass(f, hold, 5.0, 0.025, 0.35)
		"tuba": return _brass(f, hold, 4.5, 0.03, 0.4)
		"sadhorn": return Synth.synth(f, hold, {"wave": "saw", "attack": 0.05, "sustain": 0.9, "release": 0.15, "cutoff": f * 3.0, "sweep": f * 3.0, "sweep_time": 0.2, "scoop": 1.0, "scoop_time": 0.08, "vibrato": 0.75, "vibrato_after": 0.25, "vibrato_speed": 5.0, "drive": 0.3})
		"strings": return Synth.synth(f, hold, {"voices": 5, "detune": 14.0, "attack": 0.16, "sustain": 0.9, "release": 0.35, "cutoff": 2600.0, "vibrato": 0.1, "seed": 4})
		"spiccato": return Synth.synth(f, minf(hold, 0.09), {"voices": 4, "detune": 12.0, "attack": 0.006, "decay": 0.07, "sustain": 0.35, "release": 0.12, "cutoff": 2400.0, "sweep": 2600.0, "sweep_time": 0.05})
		"tremolo": return _shaken(Synth.synth(f, hold, {"voices": 5, "detune": 18.0, "attack": 0.4, "sustain": 0.9, "release": 0.5, "cutoff": 3200.0}), 13.0, 0.75)
		"fiddle": return Synth.synth(f, hold, {"voices": 2, "detune": 5.0, "attack": 0.035, "sustain": 0.9, "release": 0.09, "cutoff": 3400.0, "resonance": 0.35, "vibrato": 0.22, "vibrato_after": 0.12, "breath": 0.03, "scoop": 0.5})
		"cello": return Synth.synth(f, hold, {"voices": 3, "detune": 8.0, "attack": 0.05, "sustain": 0.85, "release": 0.18, "cutoff": 1100.0, "resonance": 0.3, "vibrato": 0.12})
		"pizzicato": return Synth.plucked(f, 0.45, 0.35, 0.13)
		"harp": return Synth.plucked(f, 1.6, 0.42, 0.6)
		"guitar": return Synth.plucked(f, minf(1.2, hold + 0.35), 0.62, 0.4)
		"twang": return Synth.driven(Synth.plucked(f, minf(1.6, hold + 0.4), 0.85, 0.7), 1.6)
		"twangbass": return Synth.driven(Synth.plucked(f, minf(1.0, hold + 0.3), 0.7, 0.5), 1.8)
		"upright": return Synth.add(Synth.plucked(f, minf(1.1, hold + 0.25), 0.22, 0.45), Synth.slide(minf(0.6, hold + 0.15), f, f, 1.0, 0.25), 0.0, 0.5)
		"funkbass": return Synth.synth(f, hold * 0.8, {"wave": "saw", "voices": 2, "detune": 5.0, "attack": 0.003, "decay": 0.16, "sustain": 0.45, "release": 0.05, "cutoff": 320.0, "sweep": 2600.0, "sweep_time": 0.07, "resonance": 0.55, "drive": 0.25})
		"drivebass": return Synth.synth(f, hold * 0.85, {"wave": "saw", "voices": 2, "detune": 9.0, "attack": 0.002, "decay": 0.12, "sustain": 0.7, "release": 0.03, "cutoff": 700.0, "sweep": 1800.0, "sweep_time": 0.05, "resonance": 0.4, "drive": 0.8})
		"subbass": return Synth.synth(f, hold, {"wave": "triangle", "attack": 0.08, "sustain": 0.95, "release": 0.4, "cutoff": 420.0})
		"epiano": return Synth.add(Synth.fm(f, minf(2.4, hold + 0.5), 1.0, 0.9, 0.5, 0.9), Synth.fm(f, 0.5, 14.0, 0.5, 0.04, 0.12), 0.0, 0.25)
		"pad": return Synth.synth(f, hold, {"voices": 6, "detune": 16.0, "attack": 0.7, "sustain": 1.0, "release": 1.2, "cutoff": 900.0, "sweep": 500.0, "sweep_time": 1.5, "seed": 9})
		"choir": return Synth.voice(f, hold + 0.8, [[0.0, "u", 0.0, 0.0], [0.25, "o", 0.05, 0.9], [0.75, "a", 0.0, 0.9], [1.0, "u", 0.0, 0.0]], {"breath": 0.35, "vibrato": 0.16, "narrow": 5.0, "rasp": 0.03})
		"power": return Synth.driven(Synth.synth(f, hold, {"voices": 3, "detune": 11.0, "attack": 0.004, "decay": 0.3, "sustain": 0.75, "release": 0.05, "cutoff": 2600.0}), 3.0)
		"pulse": return Synth.synth(f, hold, {"wave": "square", "width": 0.25, "attack": 0.002, "decay": 0.12, "sustain": 0.65, "release": 0.03, "vibrato": 0.2, "vibrato_after": 0.18})
		"pulse_thin": return Synth.synth(f, hold, {"wave": "square", "width": 0.125, "attack": 0.002, "decay": 0.08, "sustain": 0.5, "release": 0.03})
		"chipbass": return Synth.synth(f, hold * 0.9, {"wave": "triangle", "attack": 0.002, "decay": 0.2, "sustain": 0.8, "release": 0.02})
		"chiparp": return Synth.synth(f, hold * 0.7, {"wave": "square", "attack": 0.001, "decay": 0.06, "sustain": 0.35, "release": 0.02})
		"sawlead": return Synth.synth(f, hold, {"voices": 3, "detune": 10.0, "attack": 0.006, "decay": 0.2, "sustain": 0.7, "release": 0.08, "cutoff": 2200.0, "sweep": 3500.0, "sweep_time": 0.12, "resonance": 0.35, "vibrato": 0.18, "vibrato_after": 0.2})
		"softlead": return Synth.synth(f, hold, {"wave": "triangle", "voices": 2, "detune": 6.0, "attack": 0.09, "sustain": 0.9, "release": 0.35, "cutoff": 2400.0, "vibrato": 0.15})
		"pluckarp": return Synth.synth(f, 0.08, {"voices": 2, "detune": 7.0, "attack": 0.002, "decay": 0.09, "sustain": 0.25, "release": 0.3, "cutoff": 900.0, "sweep": 3200.0, "sweep_time": 0.06, "resonance": 0.4})
	return Synth.synth(f, hold)


# Louder brass is also brighter, and the lips need a moment to find the note.
static func _brass(f: float, hold: float, bright: float, attack: float, buzz: float) -> PackedFloat32Array:
	return Synth.synth(f, hold, {"wave": "saw", "voices": 2, "detune": 4.0, "attack": attack, "decay": 0.18, "sustain": 0.72, "release": 0.07, "cutoff": f * bright * 0.55 + 250.0, "sweep": f * bright, "sweep_time": 0.09, "resonance": 0.25, "scoop": 0.6, "scoop_time": 0.018, "vibrato": 0.14, "vibrato_after": 0.3, "drive": buzz})


static func _shaken(samples: PackedFloat32Array, speed: float, depth: float) -> PackedFloat32Array:
	var step := TAU * speed / RATE
	for index in samples.size(): samples[index] *= 1.0 - depth * (0.5 + 0.5 * sin(step * index))
	return samples


static func drum(name: String) -> PackedFloat32Array:
	match name:
		"kick": return Synth.driven(Synth.add(Synth.slide(0.34, 170.0, 46.0, 7.0, 0.11, 0.001), Synth.noise(0.012, 3000.0, 800.0, "low", 0.7, 0.0005, 0.004), 0.0, 0.6), 1.7)
		"softkick": return Synth.slide(0.3, 110.0, 48.0, 5.0, 0.1, 0.003)
		"heart": return Synth.slide(0.4, 72.0, 38.0, 3.0, 0.12, 0.006)
		"taiko": return Synth.driven(Synth.add(Synth.slide(0.9, 130.0, 58.0, 6.0, 0.28, 0.002), Synth.noise(0.09, 900.0, 200.0, "low", 0.8, 0.001, 0.03), 0.0, 0.9), 1.5)
		"tom": return Synth.add(Synth.slide(0.4, 210.0, 95.0, 4.0, 0.13, 0.001), Synth.noise(0.03, 2500.0, 700.0, "band", 1.0, 0.001, 0.01), 0.0, 0.4)
		"snare": return Synth.driven(Synth.add(Synth.noise(0.24, 5200.0, 3200.0, "band", 0.6, 0.001, 0.07), Synth.slide(0.13, 240.0, 175.0, 3.0, 0.05, 0.001), 0.0, 0.7), 1.6)
		"brush": return Synth.noise(0.16, 3800.0, 5200.0, "band", 0.7, 0.012, 0.05)
		"clap":
			var out := Synth.silence(0.3)
			for at in [0.0, 0.011, 0.023]: out = Synth.add(out, Synth.noise(0.02, 1500.0, 1300.0, "band", 1.6, 0.0005, 0.006), at, 0.8)
			return Synth.add(out, Synth.noise(0.22, 1400.0, 1200.0, "band", 1.2, 0.001, 0.07), 0.032, 1.0)
		"snap": return Synth.add(Synth.noise(0.09, 2300.0, 1900.0, "band", 5.0, 0.0005, 0.018), Synth.slide(0.02, 1600.0, 1100.0, 1.0, 0.006), 0.0, 0.5)
		"hat": return Synth.noise(0.07, 9000.0, 9500.0, "high", 0.9, 0.0005, 0.018)
		"crash": return Synth.noise(1.5, 5200.0, 7000.0, "high", 0.6, 0.001, 0.42)
		"shaker": return Synth.noise(0.09, 7200.0, 6500.0, "band", 1.3, 0.018, 0.022)
		"tambourine": return Synth.add(Synth.noise(0.14, 8800.0, 8800.0, "band", 3.0, 0.001, 0.045), Synth.struck(5200.0, 0.12, [[1.0, 0.4, 0.03], [1.37, 0.3, 0.03]]), 0.0, 0.4)
		"wood": return Synth.struck(920.0, 0.14, [[1.0, 0.9, 0.022], [1.51, 0.4, 0.014]], 0.3)
		"rim": return Synth.struck(1650.0, 0.08, [[1.0, 0.7, 0.01], [0.42, 0.5, 0.014]], 0.4)
		"clave": return Synth.struck(2480.0, 0.16, [[1.0, 0.9, 0.028]], 0.08)
		"conga": return Synth.add(Synth.slide(0.3, 330.0, 245.0, 5.0, 0.085, 0.001), Synth.noise(0.012, 2400.0, 1200.0, "band", 1.0, 0.0005, 0.004), 0.0, 0.5)
		"dust":
			# The crackle of an old record, for a whole phrase.
			var out := Synth.silence(8.0)
			var random := RandomNumberGenerator.new()
			random.seed = 11
			for index in 90: out = Synth.add(out, Synth.noise(0.003, 6000.0, 2000.0, "band", 1.0, 0.0002, 0.0008, index), random.randf() * 7.9, random.randf_range(0.05, 0.4))
			return out
		"chipkick": return Synth.slide(0.14, 320.0, 50.0, 4.0, 0.06, 0.001, "square")
		"chipsnare": return Synth.crushed(Synth.noise(0.13, 6000.0, 3000.0, "band", 0.5, 0.0005, 0.045), 4, 6.0)
		"chiphat": return Synth.crushed(Synth.noise(0.035, 9000.0, 9000.0, "high", 0.7, 0.0005, 0.01), 2, 8.0)
	return Synth.noise(0.1, 4000.0, 4000.0)


# --- Mixing ---------------------------------------------------------------------

# Every layer at once, one thread each. `results` receives [left, right] by name.
static func render(piece: Dictionary, results: Dictionary, cancelled := Callable()) -> int:
	var names: Array = piece.layers.keys()
	names.append("stingers")
	for name in names: results[name] = null
	return WorkerThreadPool.add_group_task(func(index: int) -> void:
		if cancelled.is_valid() and cancelled.call(): return
		var made = _stingers(piece) if names[index] == "stingers" else layer(piece, names[index])
		results[names[index]] = made, names.size(), names.size(), false, "Composing")


static func layer(piece: Dictionary, name: String) -> Array:
	var part: Dictionary = piece.layers[name]
	var beat: float = 60.0 / piece.tempo
	var left := Synth.silence(piece.beats * beat)
	var right := left.duplicate()
	var mix: Array = MIX[name]
	_play(left, right, part.notes, part.instrument, beat, mix[1], true)
	if part.has("double"): _play(left, right, part.double.notes, part.double.instrument, beat, 0.5, true)
	if mix[2] > 0.0:
		var heard := Synth.room(left, right, 0.7, mix[2], true)
		left = heard[0]
		right = heard[1]
	# Instruments made of few harmonics are dull together: lift what is above 2.5 kHz.
	var air: float = mix[3]
	var low_a := left[-1]
	var low_b := right[-1]
	for index in left.size():
		var a := left[index]
		var b := right[index]
		low_a += (a - low_a) * 0.3
		low_b += (b - low_b) * 0.3
		left[index] = a + (a - low_a) * air
		right[index] = b + (b - low_b) * air
	var gain := db_to_linear(mix[0]) / maxf(0.00001, _active_level(left, right))
	for index in left.size():
		# Only the highest peaks are rounded: the rest passes untouched.
		var a := left[index] * gain
		var b := right[index] * gain
		left[index] = a if absf(a) < 0.35 else signf(a) * (0.35 + 0.3 * tanh((absf(a) - 0.35) / 0.3))
		right[index] = b if absf(b) < 0.35 else signf(b) * (0.35 + 0.3 * tanh((absf(b) - 0.35) / 0.3))
	return [left, right]


static func _play(left: PackedFloat32Array, right: PackedFloat32Array, notes: Array, instrument: String, beat: float, spread: float, loops: bool) -> void:
	var known := {}
	for index in notes.size():
		var note: Dictionary = notes[index]
		var with: String = note.get("with", instrument)
		var hold := snappedf(note.length * beat, 0.01)
		var name: String = note.drum if note.has("drum") else "%s %s %s" % [with, note.pitch, hold]
		if not known.has(name): known[name] = Synth.levelled(drum(note.drum) if note.has("drum") else tone(with, note.pitch, hold), 0.8)
		var pan := 0.0
		if note.has("drum"): pan = {"hat": 0.35, "shaker": -0.5, "tambourine": 0.45, "wood": -0.4, "clave": 0.4, "conga": -0.35, "tom": 0.2, "brush": 0.15, "chiphat": 0.3}.get(note.drum, 0.0)
		elif note.has("place"): pan = [-1.0, 0.6, -0.35, 1.0, -0.7, 0.3, 0.8, -0.5][int(note.place) % 8]
		else: pan = -0.5 if index % 2 == 0 else 0.5
		pan *= spread * (2.0 if note.has("drum") else 1.0)
		var quiet: float = {"hat": 0.55, "crash": 0.4, "shaker": 0.5, "chiphat": 0.35, "tambourine": 0.5, "dust": 0.25, "wood": 0.5, "clave": 0.4, "rim": 0.55, "snap": 0.6, "brush": 0.6}.get(note.get("drum", ""), 1.0)
		var level: float = note.level * quiet
		Synth.add(left, known[name], note.at * beat, level * minf(1.0, 1.0 - pan), loops)
		Synth.add(right, known[name], note.at * beat, level * minf(1.0, 1.0 + pan), loops)


# Short phrases. They end by themselves, so nothing comes back at the start.
static func _stingers(piece: Dictionary) -> Dictionary:
	var made := {}
	var beat: float = 60.0 / clampf(piece.tempo, 90.0, 140.0)
	for name in piece.stingers:
		var end := 0.0
		for note in piece.stingers[name]: end = maxf(end, note.at + note.length)
		var left := Synth.silence(end * beat + 1.2)
		var right := left.duplicate()
		_play(left, right, piece.stingers[name], "", beat, 0.2, false)
		var heard := Synth.room(left, right, 0.7, 0.3)
		var gain := 0.7 / maxf(0.00001, maxf(Synth.peak(heard[0]), Synth.peak(heard[1])))
		made[name] = [Synth.scaled(heard[0], gain), Synth.scaled(heard[1], gain)]
	return made


# The level where something plays: silence between the notes does not count.
static func _active_level(left: PackedFloat32Array, right: PackedFloat32Array) -> float:
	var block := RATE / 20
	var total := 0.0
	var count := 0
	for start in range(0, left.size() - block, block):
		var sum := 0.0
		for index in range(start, start + block, 4): sum += left[index] * left[index] + right[index] * right[index]
		sum /= block / 2.0
		if sum < 0.0000001: continue
		total += sum
		count += 1
	return sqrt(total / maxi(1, count))


# Bring the whole piece just under the limit, every layer by the same amount.
# Returns what was measured, with what is wrong under "problems".
static func finish(piece: Dictionary, layers: Dictionary) -> Dictionary:
	var size: int = layers.melody[0].size()
	var highest := 0.0
	var energy := 0.0
	for side in 2:
		var all: Array = Composer.LAYERS.map(func(name): return layers[name][side])
		var a: PackedFloat32Array = all[0]
		var b: PackedFloat32Array = all[1]
		var c: PackedFloat32Array = all[2]
		var d: PackedFloat32Array = all[3]
		var e: PackedFloat32Array = all[4]
		for index in size:
			var sum := absf(a[index] + b[index] + c[index] + d[index] + e[index])
			if sum > highest: highest = sum
			energy += sum * sum
	var gain := LOUDEST / maxf(0.00001, highest)
	for name in Composer.LAYERS:
		for side in 2: layers[name][side] = Synth.scaled(layers[name][side], gain)
	var problems := []
	var levels := {}
	for name in Composer.LAYERS:
		var level := linear_to_db(_active_level(layers[name][0], layers[name][1]))
		levels[name] = snappedf(level, 0.1)
		if level < -50.0: problems.append("The layer %s is almost silent" % name)
	# A loop that jumps from its last sample to its first one clicks every time.
	var jump := 0.0
	var usual := 0.0
	for name in Composer.LAYERS:
		var samples: PackedFloat32Array = layers[name][0]
		jump = maxf(jump, absf(samples[0] - samples[size - 1]))
		for index in range(1, size, 97): usual = maxf(usual, absf(samples[index] - samples[index - 1]))
	if jump > maxf(0.05, usual * 1.5): problems.append("The loop clicks when it starts again")
	if piece.checks.agrees_with_chords < 0.85: problems.append("The tune often disagrees with the chords")
	return {"seconds": snappedf(size / float(RATE), 0.01), "peak_db": snappedf(linear_to_db(highest * gain), 0.1), "loudness_db": snappedf(linear_to_db(sqrt(energy / (size * 2)) * gain), 0.1), "layers_db": levels, "loop_jump": snappedf(jump, 0.0001), "tune": piece.checks, "problems": problems}


# --- Files ----------------------------------------------------------------------

# The mix of one layer or of all of them, for a player or a .wav file.
static func mixed(layers: Dictionary, names: Array) -> Array:
	var left: PackedFloat32Array = layers[names[0]][0].duplicate()
	var right: PackedFloat32Array = layers[names[0]][1].duplicate()
	for name in names.slice(1):
		Synth.add(left, layers[name][0])
		Synth.add(right, layers[name][1])
	return [left, right]


# One stream that holds every layer. Its metadata tells a game where the beats are.
static func stream(piece: Dictionary, streams: Dictionary) -> AudioStreamSynchronized:
	var all := AudioStreamSynchronized.new()
	all.stream_count = Composer.LAYERS.size()
	for index in Composer.LAYERS.size():
		all.set_sync_stream(index, streams[Composer.LAYERS[index]])
		all.set_sync_stream_volume(index, 0.0)
	all.set_meta("tempo", piece.tempo)
	all.set_meta("beats", piece.beats)
	all.set_meta("layers", Composer.LAYERS)
	all.set_meta("steps", Composer.LAYERS.map(func(name): return piece.layers[name].step))
	all.set_meta("title", "%s in %s, seed %d" % [piece.style, piece.key, piece.seed])
	return all


# The notes, for any music program: a person can go on from here.
static func midi(piece: Dictionary) -> PackedByteArray:
	const TICKS := 480
	var tracks := []
	var tempo := int(60000000.0 / piece.tempo)
	tracks.append(PackedByteArray([0, 0xFF, 0x51, 3, tempo >> 16 & 255, tempo >> 8 & 255, tempo & 255, 0, 0xFF, 0x58, 4, 4, 2, 24, 8, 0, 0xFF, 0x2F, 0]))
	var channel := 0
	for name in Composer.LAYERS:
		var part: Dictionary = piece.layers[name]
		for voice in [part, part.get("double", {})]:
			if voice.is_empty(): continue
			var drums: bool = voice.instrument == "drums"
			var on := 9 if drums else channel
			var events := []
			for note in voice.notes:
				if note.has("drum") and not Styles.DRUM_KEYS.has(note.drum): continue
				var pitch: int = Styles.DRUM_KEYS[note.drum] if note.has("drum") else clampi(note.pitch, 0, 127)
				events.append([roundi(note.at * TICKS), 1, 0x90 | on, pitch, clampi(roundi(note.level * 110.0), 1, 127)])
				events.append([roundi((note.at + maxf(0.05, note.length)) * TICKS), 0, 0x80 | on, pitch, 0])
			events.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
			var title := ("%s - %s" % [name, voice.instrument]).to_ascii_buffer()
			var bytes := PackedByteArray([0, 0xFF, 0x03, title.size()]) + title
			if not drums:
				bytes.append_array([0, 0xC0 | on, Styles.PROGRAMS.get(voice.instrument, 0)])
				channel += 1
				if channel == 9: channel += 1
			var now := 0
			for event in events:
				bytes.append_array(_variable(maxi(0, event[0] - now)))
				now = maxi(now, event[0])
				bytes.append_array([event[2], event[3], event[4]])
			bytes.append_array([0, 0xFF, 0x2F, 0])
			tracks.append(bytes)
	var out := "MThd".to_ascii_buffer() + PackedByteArray([0, 0, 0, 6, 0, 1, 0, tracks.size(), TICKS >> 8, TICKS & 255])
	for track in tracks: out += "MTrk".to_ascii_buffer() + PackedByteArray([track.size() >> 24 & 255, track.size() >> 16 & 255, track.size() >> 8 & 255, track.size() & 255]) + track
	return out


static func _variable(value: int) -> PackedByteArray:
	var bytes := PackedByteArray([value & 127])
	value >>= 7
	while value > 0:
		bytes.insert(0, value & 127 | 128)
		value >>= 7
	return bytes
