@tool
extends RefCounted
# Makes sound out of nothing: instruments, drums, voices. No sample, no download
# and no licence to read. Every function returns mono samples between -1 and 1 as
# a PackedFloat32Array, and the same arguments always give the same sound.
#
# These loops run for each sample, forty-four thousand times a second: they avoid
# calls and keep their state in local variables. music_composer.gd and
# sound_library.gd run them in several threads.

const RATE := 44100

# The first resonances of a mouth, in hertz, that make a vowel.
const VOWELS := {
	"a": [800.0, 1200.0, 2600.0], "e": [450.0, 1900.0, 2600.0], "i": [290.0, 2300.0, 3100.0],
	"o": [480.0, 850.0, 2500.0], "u": [320.0, 720.0, 2300.0], "y": [300.0, 1750.0, 2300.0],
	"m": [250.0, 900.0, 2200.0], "n": [270.0, 1500.0, 2400.0],
}


static func silence(seconds: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(maxi(1, int(seconds * RATE)))
	return out


static func hertz(note: float) -> float:
	return 440.0 * pow(2.0, (note - 69.0) / 12.0)


# --- Oscillators and filter -----------------------------------------------------

# One voice of a classic synthesizer.
#   wave     saw, square, triangle, sine
#   voices   how many oscillators, `detune` apart in cents
#   attack, decay, sustain, release   of the volume; `hold` is how long the key is down
#   cutoff   of the low-pass filter in hertz, `sweep` more at the start, gone after `sweep_time`
#   scoop    semitones below the note at the start; vibrato in semitones, from `vibrato_after`
static func synth(frequency: float, hold: float, options := {}) -> PackedFloat32Array:
	var wave: String = options.get("wave", "saw")
	var voices: int = options.get("voices", 1)
	var detune: float = options.get("detune", 9.0)
	var attack: float = maxf(0.0005, options.get("attack", 0.005))
	var decay: float = maxf(0.0005, options.get("decay", 0.1))
	var sustain: float = options.get("sustain", 0.7)
	var release: float = maxf(0.002, options.get("release", 0.08))
	var cutoff: float = options.get("cutoff", 18000.0)
	var sweep: float = options.get("sweep", 0.0)
	var sweep_time: float = maxf(0.001, options.get("sweep_time", 0.2))
	var resonance: float = options.get("resonance", 0.2)
	var scoop: float = options.get("scoop", 0.0)
	var scoop_time: float = maxf(0.001, options.get("scoop_time", 0.05))
	var vibrato: float = options.get("vibrato", 0.0)
	var vibrato_after: float = options.get("vibrato_after", 0.15)
	var vibrato_speed: float = options.get("vibrato_speed", 5.6)
	var width: float = options.get("width", 0.5)
	var drive: float = options.get("drive", 0.0)
	var breath: float = options.get("breath", 0.0)
	var random := RandomNumberGenerator.new()
	random.seed = int(options.get("seed", 1)) + int(frequency * 13.0)
	var out := silence(hold + release)
	var count := out.size()
	var phases := PackedFloat32Array()
	var ratios := PackedFloat32Array()
	for voice in voices:
		phases.append(random.randf() if voices > 1 else 0.0)
		ratios.append(pow(2.0, (0.0 if voices == 1 else (voice / float(voices - 1) - 0.5) * 2.0 * detune) / 1200.0))
	var level := 1.0 / sqrt(voices)
	# A narrow pulse is more often down than up.
	var center := 2.0 * width - 1.0
	var kind := ["saw", "square", "triangle", "sine"].find(wave)
	var filtered := cutoff < 16000.0
	var low := 0.0
	var band := 0.0
	var damping := 2.0 - 1.9 * clampf(resonance, 0.0, 0.98)
	var step := frequency / RATE
	var gain := 0.0
	var f := 0.0
	var g := 0.0
	for index in count:
		# Slow controls are only worked out every sixteen samples.
		if index & 15 == 0:
			var time := index / float(RATE)
			var bend := -scoop * exp(-time / scoop_time)
			if vibrato > 0.0 and time > vibrato_after: bend += vibrato * minf(1.0, (time - vibrato_after) * 4.0) * sin(TAU * vibrato_speed * time)
			step = frequency * pow(2.0, bend / 12.0) / RATE
			if time < attack: gain = time / attack
			else: gain = sustain + (1.0 - sustain) * exp(-(time - attack) / decay)
			if time > hold: gain *= pow(maxf(0.0, 1.0 - (time - hold) / release), 2.0)
			if filtered:
				f = tan(PI * minf(0.45, (cutoff + sweep * exp(-time / sweep_time)) / RATE))
				g = 1.0 / (1.0 + f * (f + damping))
		var sample := 0.0
		for voice in voices:
			var dt := step * ratios[voice]
			var phase := phases[voice] + dt
			if phase >= 1.0: phase -= 1.0
			phases[voice] = phase
			match kind:
				0:
					sample += 2.0 * phase - 1.0
					# Round the edge, which would otherwise ring as false notes.
					if phase < dt:
						var t := phase / dt
						sample -= t + t - t * t - 1.0
					elif phase > 1.0 - dt:
						var t := (phase - 1.0) / dt
						sample -= t * t + t + t + 1.0
				1:
					sample += (1.0 if phase < width else -1.0) - center
					var other := phase + 1.0 - width
					if other >= 1.0: other -= 1.0
					if phase < dt:
						var t := phase / dt
						sample += t + t - t * t - 1.0
					elif phase > 1.0 - dt:
						var t := (phase - 1.0) / dt
						sample += t * t + t + t + 1.0
					if other < dt:
						var t := other / dt
						sample -= t + t - t * t - 1.0
					elif other > 1.0 - dt:
						var t := (other - 1.0) / dt
						sample -= t * t + t + t + 1.0
				2: sample += 4.0 * absf(phase - 0.5) - 1.0
				3: sample += sin(TAU * phase)
		sample *= level
		if breath > 0.0: sample += (random.randf() * 2.0 - 1.0) * breath
		if filtered:
			var high := (sample - (f + damping) * band - low) * g
			var rise := f * high
			var middle := rise + band
			band = middle + rise
			var fall := f * middle
			sample = fall + low
			low = sample + fall
		if drive > 0.0: sample = tanh(sample * (1.0 + drive * 4.0)) / (1.0 + drive * 0.6)
		out[index] = sample * gain
	return out


# Sums of sines, each with its own fall: bars, bells, music boxes. `partials` is
# a list of [ratio, level, seconds to fall by two thirds].
static func struck(frequency: float, seconds: float, partials: Array, knock := 0.0) -> PackedFloat32Array:
	var out := silence(seconds)
	var count := out.size()
	for partial in partials:
		var pitch: float = frequency * partial[0]
		if pitch > RATE * 0.45: continue
		# A sine as a turning point: two products instead of a call to sin().
		var turn := 2.0 * cos(TAU * pitch / RATE)
		var before := -sin(TAU * pitch / RATE)
		var now := 0.0
		var level: float = partial[1]
		var fall := exp(-1.0 / (partial[2] * RATE))
		for index in count:
			out[index] += now * level
			var next := turn * now - before
			before = now
			now = next
			level *= fall
			if level < 0.0002: break
	if knock > 0.0:
		var random := RandomNumberGenerator.new()
		random.seed = 7
		var level := knock
		for index in mini(count, int(0.02 * RATE)):
			out[index] += (random.randf() * 2.0 - 1.0) * level
			level *= 0.992
	return _soften_ends(out, 24, 400)


# A plucked string: a burst of noise that goes round in circles and wears out.
#   bright   0 dull, 1 metallic; fall: seconds to fall by two thirds; body: how much wood
static func plucked(frequency: float, seconds: float, bright := 0.5, fall := 0.8, noise_seed := 3) -> PackedFloat32Array:
	var out := silence(seconds)
	var random := RandomNumberGenerator.new()
	random.seed = noise_seed
	var blend := 0.5 + 0.48 * bright
	# The loop below also delays by a part of a sample, which would sound flat.
	var period := RATE / frequency - (1.0 - blend)
	var size := int(period - 0.1)
	if size < 2: return out
	var shift := period - size
	var pass_through := (1.0 - shift) / (1.0 + shift)
	var line := PackedFloat32Array()
	line.resize(size)
	var last := 0.0
	var soft := 0.15 + 0.8 * bright
	for index in size:
		last += ((random.randf() * 2.0 - 1.0) - last) * soft
		line[index] = last
	# Plucked away from the middle: some harmonics are missing, as on a guitar.
	var pick := maxi(1, int(size * 0.18))
	var source := line.duplicate()
	for index in size: line[index] = (source[index] - source[(index + pick) % size]) * 0.8
	var keep := exp(-1.0 / (fall * frequency))
	var position := 0
	var previous := 0.0
	var tuned := 0.0
	var tuned_in := 0.0
	for index in out.size():
		var value := line[position]
		out[index] = value
		var smooth := (value * blend + previous * (1.0 - blend)) * keep
		previous = value
		tuned = pass_through * (smooth - tuned) + tuned_in
		tuned_in = smooth
		line[position] = tuned
		position += 1
		if position == size: position = 0
	return _soften_ends(out, 8, 500)


# Two sines, one shaking the pitch of the other: electric pianos, bells, basses.
static func fm(frequency: float, seconds: float, ratio: float, depth: float, depth_fall: float, fall: float) -> PackedFloat32Array:
	var out := silence(seconds)
	var step := TAU * frequency / RATE
	var level := 1.0
	var shake := depth
	var keep := exp(-1.0 / (fall * RATE))
	var shake_keep := exp(-1.0 / (depth_fall * RATE))
	for index in out.size():
		out[index] = sin(step * index + shake * sin(step * ratio * index)) * level
		level *= keep
		shake *= shake_keep
	return _soften_ends(out, 60, 600)


# --- Voices ---------------------------------------------------------------------

# Something with a mouth. `path` is a list of [time 0..1, vowel, semitones, level].
#   buzz     0 for a flute, 1 for a throat; rasp: how rough; size: 1 an adult, 1.4 a cat
static func voice(frequency: float, seconds: float, path: Array, options := {}) -> PackedFloat32Array:
	var out := silence(seconds)
	var count := out.size()
	var size: float = options.get("size", 1.0)
	var rasp: float = options.get("rasp", 0.0)
	var breath: float = options.get("breath", 0.02)
	var vibrato: float = options.get("vibrato", 0.0)
	var narrow: float = options.get("narrow", 9.0)
	var random := RandomNumberGenerator.new()
	random.seed = int(options.get("seed", 1))
	var phase := 0.0
	var step := frequency / RATE
	var level := 0.0
	var shake := 0.0
	var states := PackedFloat32Array([0, 0, 0, 0, 0, 0])
	var f := PackedFloat32Array([0, 0, 0])
	var g := PackedFloat32Array([0, 0, 0])
	var weights := PackedFloat32Array([1.0, 0.7, 0.35])
	var damping := 1.0 / narrow
	var place := 0
	for index in count:
		if index & 15 == 0:
			var time := index / float(count)
			while place < path.size() - 2 and time >= path[place + 1][0]: place += 1
			var from: Array = path[place]
			var to: Array = path[mini(place + 1, path.size() - 1)]
			var blend := 0.0 if to[0] <= from[0] else smoothstep(0.0, 1.0, (time - from[0]) / (to[0] - from[0]))
			var bend := lerpf(from[2], to[2], blend) + vibrato * sin(TAU * 6.0 * index / RATE)
			if rasp > 0.0: shake = lerpf(shake, random.randf_range(-1, 1), 0.35)
			step = frequency * pow(2.0, (bend + shake * rasp * 3.0) / 12.0) / RATE
			level = lerpf(from[3], to[3], blend) * (1.0 + shake * rasp)
			for part in 3:
				var formant := lerpf(VOWELS[from[1]][part], VOWELS[to[1]][part], blend) * size
				f[part] = tan(PI * minf(0.45, formant / RATE))
				g[part] = 1.0 / (1.0 + f[part] * (f[part] + damping))
		phase += step
		if phase >= 1.0: phase -= 1.0
		# A throat closes faster than it opens.
		var source := (phase / 0.7 if phase < 0.7 else (1.0 - phase) / 0.3) * 2.0 - 1.0
		source += (random.randf() * 2.0 - 1.0) * breath
		var sample := source * 0.12
		for part in 3:
			var low := states[part * 2]
			var band := states[part * 2 + 1]
			var high := (source - (f[part] + damping) * band - low) * g[part]
			var rise := f[part] * high
			var middle := rise + band
			states[part * 2 + 1] = middle + rise
			var fall := f[part] * middle
			states[part * 2] = fall + low + fall
			sample += middle * weights[part]
		out[index] = sample * level
	return _soften_ends(levelled(out, 0.9), 60, 300)


# --- Noise ----------------------------------------------------------------------

# Noise through a filter that moves from one pitch to another.
#   kind   low, band or high; q: how narrow; curve: how the volume falls
static func noise(seconds: float, from: float, to: float, kind := "band", q := 1.0, attack := 0.002, fall := 0.2, noise_seed := 5) -> PackedFloat32Array:
	var out := silence(seconds)
	var random := RandomNumberGenerator.new()
	random.seed = noise_seed
	var count := out.size()
	var damping := 1.0 / maxf(0.1, q)
	var low := 0.0
	var band := 0.0
	var f := 0.0
	var g := 0.0
	var level := 0.0
	var mode := ["low", "band", "high"].find(kind)
	for index in count:
		if index & 15 == 0:
			var time := index / float(RATE)
			f = tan(PI * minf(0.47, from * pow(to / from, index / float(count)) / RATE))
			g = 1.0 / (1.0 + f * (f + damping))
			level = time / attack if time < attack else exp(-(time - attack) / fall)
		var source := random.randf() * 2.0 - 1.0
		var high := (source - (f + damping) * band - low) * g
		var rise := f * high
		var middle := rise + band
		band = middle + rise
		var drop := f * middle
		var bottom := drop + low
		low = bottom + drop
		out[index] = (bottom if mode == 0 else (middle * damping if mode == 1 else high)) * level
	return _soften_ends(out, 8, 300)


# A sine that slides: drums, jumps, whistles. `bend` above 1 slides at once.
static func slide(seconds: float, from: float, to: float, bend := 1.0, fall := 0.3, attack := 0.002, wave := "sine", vibrato := 0.0) -> PackedFloat32Array:
	var out := silence(seconds)
	var count := out.size()
	var phase := 0.0
	var step := 0.0
	var level := 0.0
	var square := wave == "square"
	var triangle := wave == "triangle"
	for index in count:
		if index & 7 == 0:
			var time := index / float(RATE)
			var place := 1.0 - pow(1.0 - index / float(count), bend)
			step = from * pow(to / from, place) * (1.0 + vibrato * sin(TAU * 7.0 * time)) / RATE
			level = time / attack if time < attack else exp(-(time - attack) / fall)
		phase += step
		if phase >= 1.0: phase -= 1.0
		if square: out[index] = (0.6 if phase < 0.5 else -0.6) * level
		elif triangle: out[index] = (4.0 * absf(phase - 0.5) - 1.0) * level
		else: out[index] = sin(TAU * phase) * level
	return _soften_ends(out, 8, 400)


# --- Working on samples ---------------------------------------------------------

# Add `from` into `into`, starting at `at` seconds. What passes the end makes it
# longer, or comes back at the start when `loops`.
static func add(into: PackedFloat32Array, from: PackedFloat32Array, at := 0.0, gain := 1.0, loops := false) -> PackedFloat32Array:
	var start := int(at * RATE)
	var size := into.size()
	if not loops:
		if start + from.size() > size: into.resize(start + from.size())
		for index in from.size(): into[start + index] += from[index] * gain
		return into
	var position := posmod(start, size)
	for index in from.size():
		into[position] += from[index] * gain
		position += 1
		if position == size: position = 0
	return into


static func joined(parts: Array, gap := 0.0) -> PackedFloat32Array:
	var total := 0.0
	for part in parts: total += part.size() / float(RATE) + gap
	var out := silence(total)
	var at := 0.0
	for part in parts:
		out = add(out, part, at)
		at += part.size() / float(RATE) + gap
	return out


static func cut(samples: PackedFloat32Array, seconds: float) -> PackedFloat32Array:
	return _soften_ends(samples.slice(0, int(seconds * RATE)), 0, 300)


# The loudest twentieth of a second, which is what the ear remembers.
static func loudest(samples: PackedFloat32Array) -> float:
	var block := RATE / 20
	var highest := 0.0
	for start in range(0, samples.size(), block):
		var sum := 0.0
		for index in range(start, mini(samples.size(), start + block), 3): sum += samples[index] * samples[index]
		highest = maxf(highest, sum * 3.0 / block)
	return sqrt(highest)


static func peak(samples: PackedFloat32Array) -> float:
	var highest := 0.0
	for sample in samples:
		if sample > highest: highest = sample
		elif -sample > highest: highest = -sample
	return highest


static func scaled(samples: PackedFloat32Array, gain: float) -> PackedFloat32Array:
	for index in samples.size(): samples[index] *= gain
	return samples


static func levelled(samples: PackedFloat32Array, wanted := 0.9) -> PackedFloat32Array:
	var highest := peak(samples)
	return samples if highest < 0.00001 else scaled(samples, wanted / highest)


static func driven(samples: PackedFloat32Array, amount: float) -> PackedFloat32Array:
	for index in samples.size(): samples[index] = tanh(samples[index] * amount)
	return samples


# Fewer levels and fewer samples: an old console.
static func crushed(samples: PackedFloat32Array, hold: int, levels: float) -> PackedFloat32Array:
	var kept := 0.0
	for index in samples.size():
		if index % hold == 0: kept = roundf(samples[index] * levels) / levels
		samples[index] = kept
	return samples


static func reversed(samples: PackedFloat32Array) -> PackedFloat32Array:
	samples.reverse()
	return _soften_ends(samples, 200, 200)


# A room around the sound, as two channels. When `loops`, the end of the room is
# already there at the start, so that nobody hears where the music begins again.
static func room(left: PackedFloat32Array, right: PackedFloat32Array, size := 0.7, wet := 0.25, loops := false) -> Array:
	# The room is dark: half of the samples are enough for it.
	var half := left.size() / 2
	var source := PackedFloat32Array()
	source.resize(half)
	for index in half: source[index] = (left[index * 2] + left[index * 2 + 1] + right[index * 2] + right[index * 2 + 1]) * 0.25
	var results := []
	for side in 2:
		var wall: PackedFloat32Array = [left, right][side]
		var echo := PackedFloat32Array()
		echo.resize(half)
		var stretch := 1.0 if side == 0 else 1.037
		for length in [1116, 1188, 1277, 1356]:
			var delay := int(length * 0.5 * stretch * (0.6 + size))
			var line := PackedFloat32Array()
			line.resize(delay)
			var position := 0
			var dull := 0.0
			var keep := 0.70 + 0.25 * size
			for turn in (2 if loops else 1):
				var heard: bool = turn == 1 or not loops
				# The first turn only fills the room: its last seconds are enough.
				for index in range(0 if heard else maxi(0, half - RATE * 2), half):
					var value := line[position]
					dull = value * 0.72 + dull * 0.28
					line[position] = source[index] + dull * keep
					position += 1
					if position == delay: position = 0
					if heard: echo[index] += value
		for delay: int in [int(278 * stretch), int(170 * stretch)]:
			var line := PackedFloat32Array()
			line.resize(delay)
			var position := 0
			for index in half:
				var kept := line[position]
				var value := echo[index]
				line[position] = value + kept * 0.5
				echo[index] = kept - value * 0.5
				position += 1
				if position == delay: position = 0
		var gain := wet * 0.28
		var before := echo[half - 1] if loops else 0.0
		for index in half:
			var value := echo[index]
			wall[index * 2] += (before + value) * 0.5 * gain
			wall[index * 2 + 1] += value * gain
			before = value
		results.append(wall)
	return results


static func _soften_ends(samples: PackedFloat32Array, start: int, end: int) -> PackedFloat32Array:
	var count := samples.size()
	start = mini(start, count / 2)
	end = mini(end, count / 2)
	for index in start: samples[index] *= index / float(maxi(1, start))
	for index in end: samples[count - 1 - index] *= index / float(end)
	return samples


# --- Files ----------------------------------------------------------------------

# Two bytes for each sample. `right` makes it stereo.
static func to_bytes(left: PackedFloat32Array, right := PackedFloat32Array()) -> PackedByteArray:
	var bytes := PackedByteArray()
	var stereo := not right.is_empty()
	bytes.resize(left.size() * (4 if stereo else 2))
	for index in left.size():
		if stereo:
			bytes.encode_s16(index * 4, int(clampf(left[index], -1.0, 1.0) * 32767.0))
			bytes.encode_s16(index * 4 + 2, int(clampf(right[index], -1.0, 1.0) * 32767.0))
		else: bytes.encode_s16(index * 2, int(clampf(left[index], -1.0, 1.0) * 32767.0))
	return bytes


static func wav(bytes: PackedByteArray, stereo: bool) -> PackedByteArray:
	var channels := 2 if stereo else 1
	var header := StreamPeerBuffer.new()
	header.put_data("RIFF".to_ascii_buffer())
	header.put_u32(36 + bytes.size())
	header.put_data("WAVEfmt ".to_ascii_buffer())
	header.put_u32(16)
	header.put_u16(1)
	header.put_u16(channels)
	header.put_u32(RATE)
	header.put_u32(RATE * channels * 2)
	header.put_u16(channels * 2)
	header.put_u16(16)
	header.put_data("data".to_ascii_buffer())
	header.put_u32(bytes.size())
	return header.data_array + bytes


# A sound of the project. Compressed, it takes five times less room.
static func stream(bytes: PackedByteArray, stereo: bool, loops := false, compressed := true) -> AudioStreamWAV:
	var made: AudioStreamWAV
	if compressed and ClassDB.class_has_method("AudioStreamWAV", "load_from_buffer"):
		made = ClassDB.class_call_static("AudioStreamWAV", "load_from_buffer", wav(bytes, stereo), {"compress/mode": 2})
	if made == null:
		made = AudioStreamWAV.new()
		made.format = AudioStreamWAV.FORMAT_16_BITS
		made.stereo = stereo
		made.mix_rate = RATE
		made.data = bytes
	if loops:
		made.loop_mode = AudioStreamWAV.LOOP_FORWARD
		made.loop_begin = 0
		made.loop_end = bytes.size() / (4 if stereo else 2)
	return made
