@tool
extends RefCounted
# Sound effects made by sound_synth.gd: what most games need, and what makes
# people laugh. A game that repeats the same sample a hundred times sounds like a
# machine, so each effect comes in a few variations.

const Synth = preload("res://addons/dcc_mcp_godot/sound_synth.gd")
const Maker = preload("res://addons/dcc_mcp_godot/music_maker.gd")

const SOUNDS := {
	"game": ["jump", "double_jump", "land", "step", "coin", "gem", "power_up", "heal", "hit", "punch", "slash", "hurt", "explosion", "shoot", "laser", "dash", "door", "chest", "splash", "win", "lose"],
	"interface": ["click", "hover", "confirm", "cancel", "error", "notify", "tick", "type"],
	"funny": ["boing", "pop", "splat", "fart", "burp", "quack", "meow", "woof", "squeak", "slide_down", "slide_up", "sad_trombone", "ta_da", "drum_joke", "air_horn", "record_scratch", "cuckoo", "cartoon_run", "honk", "laugh", "uh_oh", "wow", "gulp", "snore", "crickets", "zap"],
}
# These would be odd if they changed each time.
const ALWAYS_THE_SAME := ["win", "lose", "sad_trombone", "ta_da", "drum_joke", "air_horn", "cuckoo", "hover", "tick", "confirm", "cancel", "error", "notify", "crickets", "snore"]
# In decibels under full scale: a footstep must not be as loud as a bomb.
const QUIET := {"step": -14.0, "hover": -16.0, "tick": -12.0, "type": -13.0, "click": -9.0, "land": -7.0, "crickets": -14.0, "splash": -5.0, "dash": -6.0, "door": -5.0}


static func names() -> Array:
	return SOUNDS.game + SOUNDS.interface + SOUNDS.funny


static func make(name: String, variation := 0, number := 1) -> PackedFloat32Array:
	var random := RandomNumberGenerator.new()
	random.seed = hash("%s %d %d" % [name, variation, number])
	var still: bool = name in ALWAYS_THE_SAME or variation == 0
	# Pitch and length move by a few percent, never by enough to be another sound.
	var p := 1.0 if still else random.randf_range(0.92, 1.09)
	var l := 1.0 if still else random.randf_range(0.93, 1.08)
	var noise := random.randi() % 10000
	var made := _make(name, p, l, noise, variation)
	# As loud as each other to the ear, whatever the shape of the wave.
	var gain := minf(0.92 / maxf(0.00001, Synth.peak(made)), 0.3 / maxf(0.00001, Synth.loudest(made)))
	return Synth.cut(Synth.scaled(made, gain * db_to_linear(QUIET.get(name, 0.0))), made.size() / float(Synth.RATE) + 0.01)


static func _make(name: String, p: float, l: float, noise: int, variation: int) -> PackedFloat32Array:
	match name:
		"jump": return Synth.add(Synth.slide(0.24 * l, 260.0 * p, 640.0 * p, 1.6, 0.11, 0.004, "triangle"), Synth.noise(0.09, 1200.0, 3000.0, "band", 0.8, 0.004, 0.03, noise), 0.0, 0.16)
		"double_jump": return Synth.add(Synth.slide(0.13, 380.0 * p, 720.0 * p, 1.5, 0.07, 0.003, "triangle"), Synth.slide(0.2 * l, 560.0 * p, 1080.0 * p, 1.5, 0.08, 0.003, "triangle"), 0.07)
		"land": return Synth.add(Synth.slide(0.16 * l, 150.0 * p, 58.0 * p, 4.0, 0.045), Synth.noise(0.12, 900.0, 250.0, "low", 0.7, 0.002, 0.035, noise), 0.0, 0.8)
		"step": return Synth.add(Synth.noise(0.07 * l, 1500.0 * p, 500.0, "band", 0.9, 0.003, 0.016, noise), Synth.slide(0.05, 120.0 * p, 70.0, 2.0, 0.02), 0.0, 0.7)
		"coin": return Synth.joined([Synth.synth(988.0 * p, 0.05, {"wave": "square", "width": 0.3, "release": 0.01, "attack": 0.001}), Synth.synth(1319.0 * p, 0.05, {"wave": "square", "width": 0.3, "attack": 0.001, "decay": 0.12, "sustain": 0.35, "release": 0.38})])
		"gem":
			var out := Synth.silence(0.9)
			for index in 4: out = Synth.add(out, Maker.tone("musicbox", 84 + [0, 4, 7, 12][index] + 12.0 * log(p) / log(2.0), 0.3), index * 0.055, 0.7)
			return out
		"power_up":
			var out := Synth.silence(0.95)
			for index in 8: out = Synth.add(out, Synth.synth(Synth.hertz(60 + [0, 4, 7, 12, 4, 7, 12, 16][index]) * p, 0.05, {"wave": "square", "width": 0.25, "release": 0.12 if index < 7 else 0.4, "attack": 0.002}), index * 0.062, 0.5 + index * 0.06)
			return out
		"heal": return Synth.add(Maker.tone("celesta", 76, 0.4), Synth.add(Maker.tone("celesta", 83, 0.6), Synth.noise(0.7, 5000.0, 9000.0, "band", 2.0, 0.2, 0.2, noise), 0.0, 0.12), 0.11)
		"hit": return Synth.driven(Synth.add(Synth.slide(0.12 * l, 320.0 * p, 80.0 * p, 5.0, 0.04), Synth.noise(0.09, 3200.0, 900.0, "band", 0.7, 0.001, 0.025, noise), 0.0, 1.1), 1.8)
		"punch": return Synth.driven(Synth.add(Synth.slide(0.2 * l, 190.0 * p, 48.0, 5.0, 0.06), Synth.noise(0.06, 1800.0, 400.0, "low", 0.7, 0.001, 0.018, noise), 0.0, 1.4), 2.4)
		"slash": return Synth.noise(0.24 * l, 1500.0 * p, 6500.0 * p, "band", 1.6, 0.05, 0.07, noise)
		"hurt": return Synth.voice(210.0 * p, 0.26 * l, [[0.0, "o", 4.0, 0.0], [0.08, "a", 5.0, 1.0], [0.5, "e", 0.0, 0.8], [1.0, "u", -6.0, 0.0]], {"rasp": 0.25, "breath": 0.25, "size": 1.12})
		"explosion":
			var out := Synth.noise(1.5 * l, 2600.0 * p, 70.0, "low", 0.7, 0.002, 0.38, noise)
			out = Synth.add(out, Synth.slide(0.9, 110.0 * p, 28.0, 4.0, 0.3), 0.0, 1.1)
			for index in 6: out = Synth.add(out, Synth.noise(0.09, 2400.0, 500.0, "band", 1.0, 0.001, 0.025, noise + index), 0.16 + index * 0.09 * l, 0.35 - index * 0.04)
			return Synth.driven(out, 2.6)
		"shoot": return Synth.driven(Synth.add(Synth.noise(0.2 * l, 5000.0 * p, 500.0, "low", 0.8, 0.0005, 0.04, noise), Synth.slide(0.13, 420.0 * p, 70.0, 5.0, 0.035), 0.0, 1.0), 2.2)
		"laser": return Synth.slide(0.26 * l, 2100.0 * p, 180.0 * p, 2.6, 0.12, 0.001, "square")
		"dash": return Synth.noise(0.3 * l, 700.0 * p, 3800.0 * p, "band", 1.1, 0.06, 0.09, noise)
		"door":
			# Wood that sticks, then lets go, faster and faster.
			var out := Synth.silence(0.9)
			var at := 0.0
			for index in 26:
				out = Synth.add(out, Synth.struck(300.0 * p + index * 9.0, 0.05, [[1.0, 0.6, 0.009], [2.7, 0.3, 0.005]], 0.3), at, 0.4 + (index % 3) * 0.1)
				at += 0.045 - index * 0.0011
			return Synth.add(out, Synth.slide(0.12, 130.0, 55.0, 4.0, 0.04), 0.78, 1.2)
		"chest": return Synth.add(_make("door", p * 1.2, l, noise, variation), Synth.add(Maker.tone("harp", 72, 0.5), Maker.tone("harp", 79, 0.6), 0.09), 0.55, 0.8)
		"splash": return Synth.add(Synth.noise(0.6 * l, 3200.0 * p, 700.0, "band", 0.7, 0.012, 0.13, noise), _bubbles(5, p, noise), 0.1, 0.6)
		"win": return Synth.add(_tune("trumpet", [67, 67, 67, 72], [0.0, 0.13, 0.26, 0.39], [0.1, 0.1, 0.1, 0.7]), _tune("brass", [60, 64, 67], [0.39, 0.39, 0.39], [0.7, 0.7, 0.7]), 0.0, 0.5)
		"lose": return _tune("clarinet", [67, 64, 60, 55], [0.0, 0.2, 0.4, 0.62], [0.17, 0.17, 0.19, 0.6])
		"click": return Synth.struck(1900.0 * p, 0.05, [[1.0, 0.8, 0.006], [0.45, 0.5, 0.009]], 0.25)
		"hover": return Synth.struck(1250.0, 0.05, [[1.0, 0.8, 0.01]])
		"confirm": return Synth.joined([Synth.cut(Maker.tone("celesta", 79, 0.05), 0.075), Maker.tone("celesta", 84, 0.3)])
		"cancel": return Synth.joined([Synth.cut(Maker.tone("celesta", 76, 0.05), 0.075), Synth.cut(Maker.tone("celesta", 69, 0.25), 0.35)])
		"error": return Synth.joined([Synth.synth(155.0, 0.09, {"wave": "square", "release": 0.02}), Synth.synth(116.0, 0.2, {"wave": "square", "release": 0.05})], 0.03)
		"notify": return _tune("vibes", [76, 83], [0.0, 0.12], [0.2, 0.5])
		"tick": return Synth.struck(2600.0, 0.03, [[1.0, 0.7, 0.004]], 0.2)
		"type": return Synth.add(Synth.noise(0.03 * l, 4200.0 * p, 2500.0, "band", 1.4, 0.0005, 0.005, noise), Synth.struck(900.0 * p, 0.03, [[1.0, 0.5, 0.005]]), 0.0, 0.5)

		"boing":
			# A ruler on the edge of a table: the pitch shakes, slower and slower.
			var out := Synth.silence(0.75 * l)
			var phase := 0.0
			for index in out.size():
				var time := index / float(Synth.RATE)
				phase += (190.0 + 190.0 * time) * p * (1.0 + 0.42 * exp(-time * 2.2) * sin(TAU * (17.0 - 9.0 * time) * time)) / Synth.RATE
				out[index] = (sin(TAU * phase) + 0.35 * sin(TAU * phase * 2.0) + 0.2 * sin(TAU * phase * 3.0)) * exp(-time * 4.2) * minf(1.0, time * 300.0)
			return out
		"pop": return Synth.slide(0.075 * l, 340.0 * p, 1150.0 * p, 0.6, 0.025, 0.002)
		"splat": return Synth.driven(Synth.add(Synth.noise(0.32 * l, 2100.0 * p, 260.0, "band", 1.5, 0.002, 0.07, noise), _bubbles(7, p * 0.7, noise), 0.01, 0.8), 1.7)
		"fart": return _fart(p, l, noise)
		"burp": return Synth.voice(92.0 * p, 0.75 * l, [[0.0, "u", 0.0, 0.0], [0.08, "o", 1.0, 1.0], [0.5, "a", -2.0, 0.9], [0.8, "o", 1.0, 0.7], [1.0, "u", -4.0, 0.0]], {"rasp": 0.9, "breath": 0.35, "narrow": 6.0, "size": 0.9, "seed": noise})
		"quack":
			var one := Synth.voice(330.0 * p, 0.17 * l, [[0.0, "e", 3.0, 0.0], [0.12, "a", 2.0, 1.0], [0.6, "e", -1.0, 0.9], [1.0, "e", -4.0, 0.0]], {"size": 1.45, "rasp": 0.45, "breath": 0.35, "narrow": 6.0, "seed": noise})
			return Synth.joined([one, Synth.scaled(one.duplicate(), 0.75)], 0.05) if variation % 2 == 1 else one
		"meow": return Synth.voice(520.0 * p, 0.62 * l, [[0.0, "m", -5.0, 0.0], [0.14, "i", -1.0, 0.7], [0.4, "a", 3.0, 1.0], [0.75, "o", 0.0, 0.8], [1.0, "u", -6.0, 0.0]], {"size": 1.4, "breath": 0.06, "rasp": 0.06, "vibrato": 0.2, "seed": noise})
		"woof": return Synth.voice(170.0 * p, 0.2 * l, [[0.0, "u", -4.0, 0.0], [0.12, "o", 5.0, 1.0], [0.5, "a", 1.0, 0.9], [1.0, "u", -8.0, 0.0]], {"rasp": 0.5, "breath": 0.4, "size": 1.05, "narrow": 6.0, "seed": noise})
		"squeak": return Synth.joined([Synth.slide(0.1 * l, 1100.0 * p, 1750.0 * p, 1.5, 0.09, 0.008, "sine", 0.03), Synth.slide(0.12 * l, 1500.0 * p, 950.0 * p, 1.0, 0.07, 0.01, "sine", 0.05)], 0.02)
		"slide_down": return Synth.slide(0.95 * l, 1500.0 * p, 260.0 * p, 1.0, 1.6, 0.03, "sine", 0.025)
		"slide_up": return Synth.slide(0.75 * l, 300.0 * p, 1650.0 * p, 1.0, 1.6, 0.03, "sine", 0.025)
		"sad_trombone": return _tune("sadhorn", [58, 57, 56, 55], [0.0, 0.42, 0.84, 1.26], [0.34, 0.34, 0.34, 1.3])
		"ta_da": return Synth.add(_tune("brass", [60, 64, 67], [0.0, 0.0, 0.0], [0.1, 0.1, 0.1]), Synth.add(_tune("brass", [60, 64, 67, 72], [0.0, 0.0, 0.0, 0.0], [1.0, 1.0, 1.0, 1.0]), Maker.drum("crash"), 0.0, 0.5), 0.2)
		"drum_joke":
			var out := Synth.silence(2.0)
			for hit in [["snare", 0.0, 0.9], ["snare", 0.11, 0.7], ["tom", 0.3, 1.0], ["kick", 0.62, 0.9], ["crash", 0.62, 0.8]]: out = Synth.add(out, Synth.levelled(Maker.drum(hit[0]), 0.8), hit[1], hit[2])
			return out
		"air_horn":
			var blast := func(seconds: float) -> PackedFloat32Array:
				var out := Synth.synth(440.0, seconds, {"voices": 3, "detune": 14.0, "attack": 0.012, "sustain": 1.0, "release": 0.06, "cutoff": 3800.0, "scoop": -0.8, "scoop_time": 0.03})
				return Synth.driven(Synth.add(out, Synth.synth(554.4, seconds, {"voices": 3, "detune": 14.0, "attack": 0.012, "sustain": 1.0, "release": 0.06, "cutoff": 3800.0})), 3.5)
			return Synth.joined([blast.call(0.09), blast.call(0.09), blast.call(0.09), blast.call(0.75)], 0.02)
		"record_scratch": return Synth.joined([Synth.noise(0.13 * l, 700.0 * p, 3600.0 * p, "band", 3.2, 0.01, 0.4, noise), Synth.noise(0.2 * l, 4200.0 * p, 420.0 * p, "band", 3.2, 0.01, 0.4, noise + 1)])
		"cuckoo": return _tune("flute", [79, 75, 79, 75], [0.0, 0.32, 0.95, 1.27], [0.22, 0.4, 0.22, 0.4])
		"cartoon_run":
			var out := Synth.silence(0.95 * l)
			for index in 13: out = Synth.add(out, Maker.drum("conga" if index % 2 == 0 else "wood"), index * 0.062, 0.8)
			return Synth.add(out, Synth.noise(0.35, 700.0, 4200.0, "band", 1.2, 0.08, 0.1, noise), 0.62 * l, 0.8)
		"honk": return Synth.driven(Synth.voice(270.0 * p, 0.32 * l, [[0.0, "o", -2.0, 0.0], [0.08, "a", 0.0, 1.0], [0.8, "o", 0.5, 0.9], [1.0, "u", -2.0, 0.0]], {"size": 1.1, "narrow": 5.0, "breath": 0.1, "rasp": 0.05}), 2.5)
		"laugh":
			var out := Synth.silence(1.1 * l)
			for index in 6: out = Synth.add(out, Synth.voice(250.0 * p * (1.12 - index * 0.045), 0.13, [[0.0, "a", 3.0, 0.0], [0.2, "a", 2.0, 1.0], [1.0, "a", -3.0, 0.0]], {"breath": 0.5, "size": 1.15, "seed": noise + index}), index * 0.155 * l, 1.0 - index * 0.11)
			return out
		"uh_oh": return Synth.joined([Synth.voice(270.0 * p, 0.16, [[0.0, "a", 0.0, 0.0], [0.15, "a", 1.0, 1.0], [1.0, "a", -1.0, 0.0]], {"size": 1.15}), Synth.voice(205.0 * p, 0.34, [[0.0, "o", 0.0, 0.0], [0.12, "o", 1.0, 1.0], [0.8, "u", -2.0, 0.7], [1.0, "u", -3.0, 0.0]], {"size": 1.15})], 0.06)
		"wow": return Synth.voice(220.0 * p, 0.75 * l, [[0.0, "u", -3.0, 0.0], [0.2, "u", 0.0, 0.8], [0.5, "a", 7.0, 1.0], [0.85, "u", -2.0, 0.6], [1.0, "u", -5.0, 0.0]], {"size": 1.1, "vibrato": 0.2, "seed": noise})
		"gulp": return Synth.add(Synth.slide(0.13 * l, 420.0 * p, 130.0 * p, 2.0, 0.06), Synth.slide(0.12 * l, 170.0 * p, 520.0 * p, 0.7, 0.05), 0.13, 0.9)
		"snore": return Synth.joined([Synth.voice(70.0, 0.9, [[0.0, "o", 0.0, 0.0], [0.4, "a", 2.0, 1.0], [1.0, "o", 4.0, 0.0]], {"rasp": 1.0, "breath": 0.9, "narrow": 4.0}), Synth.scaled(Synth.slide(0.8, 900.0, 520.0, 1.0, 2.0, 0.15, "sine", 0.02), 0.25)], 0.15)
		"crickets":
			var out := Synth.silence(2.4)
			for chirp in 3:
				for index in 4: out = Synth.add(out, Synth.scaled(Synth.slide(0.035, 4300.0, 4450.0, 1.0, 0.03, 0.006), 0.6), 0.15 + chirp * 0.8 + index * 0.055)
			return out
		"zap": return Synth.driven(Synth.add(Synth.slide(0.3 * l, 1700.0 * p, 90.0 * p, 1.4, 0.12, 0.001, "square", 0.35), Synth.noise(0.3, 6000.0, 1800.0, "band", 1.0, 0.001, 0.09, noise), 0.0, 0.6), 1.5)
	return Synth.silence(0.1)


static func _tune(instrument: String, pitches: Array, times: Array, lengths: Array) -> PackedFloat32Array:
	var out := Synth.silence(times[-1] + lengths[-1])
	for index in pitches.size(): out = Synth.add(out, Synth.levelled(Maker.tone(instrument, pitches[index], lengths[index]), 0.6), times[index])
	return out


static func _bubbles(count: int, p: float, noise: int) -> PackedFloat32Array:
	var out := Synth.silence(0.5)
	var random := RandomNumberGenerator.new()
	random.seed = noise
	for index in count:
		var pitch := random.randf_range(350.0, 900.0) * p
		out = Synth.add(out, Synth.slide(0.06, pitch, pitch * 1.9, 0.7, 0.025, 0.003), random.randf() * 0.38, random.randf_range(0.4, 1.0))
	return out


# Two lips that flap: short bursts at an uncertain rate, heard through a tube.
static func _fart(p: float, l: float, noise: int) -> PackedFloat32Array:
	var out := Synth.silence(0.62 * l)
	var random := RandomNumberGenerator.new()
	random.seed = noise
	var count := out.size()
	var phase := 0.0
	var rate := 85.0 * p
	var low := 0.0
	var band := 0.0
	var wander := 0.0
	for index in count:
		var place := index / float(count)
		if index % 64 == 0:
			wander = lerpf(wander, random.randf_range(-1, 1), 0.3)
			rate = p * (78.0 + 55.0 * place * place) * (1.0 + 0.16 * wander)
		phase += rate / Synth.RATE
		if phase >= 1.0: phase -= 1.0
		var flap := pow(maxf(0.0, 1.0 - phase * 2.2), 1.5) * (1.0 + 0.35 * wander) + (random.randf() - 0.5) * 0.18
		var f := 0.075 + 0.05 * sin(place * 5.0)
		band += f * (flap - low - band * 0.35)
		low += f * band
		out[index] = band * minf(1.0, place * 30.0) * pow(1.0 - place, 0.5)
	return Synth.driven(Synth.levelled(out, 1.0), 1.9)


# What a character says instead of words. "b" is a mouth that opens at once, "m"
# one that opens slowly.
static func syllable(start: String, vowel: String) -> PackedFloat32Array:
	var opening: Array = {"": [[0.0, vowel, 0.0, 0.0], [0.18, vowel, 0.0, 1.0]], "b": [[0.0, "u", -4.0, 0.0], [0.05, "u", -3.0, 0.5], [0.22, vowel, 0.5, 1.0]], "m": [[0.0, "u", -1.0, 0.0], [0.1, "u", -1.0, 0.3], [0.4, vowel, 0.0, 1.0]]}[start]
	var made := Synth.voice(210.0, 0.135 if start == "m" else 0.115, opening + [[0.7, vowel, -0.3, 0.8], [1.0, vowel, -1.0, 0.0]], {"size": 1.1, "breath": 0.03, "seed": hash(start + vowel)})
	return Synth.scaled(made, minf(0.8 / maxf(0.00001, Synth.peak(made)), 0.22 / maxf(0.00001, Synth.loudest(made))))


# One stream that picks another variation each time and never the same twice.
static func stream(name: String, variations: int, number := 1) -> AudioStream:
	if name.begins_with("syllable:"): return Synth.stream(Synth.to_bytes(syllable(name.get_slice(":", 1), name.get_slice(":", 2))), false)
	var made := []
	for index in (1 if name in ALWAYS_THE_SAME else maxi(1, variations)): made.append(Synth.stream(Synth.to_bytes(make(name, index, number)), false))
	if made.size() == 1: return made[0]
	var all := AudioStreamRandomizer.new()
	all.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	for item in made: all.add_stream(-1, item)
	return all
