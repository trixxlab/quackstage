extends SceneTree
# Composes the extracts of the web site with the real tools of the addon.
# In a project that holds the addon:
#   godot --headless --path <project> --script <this file> -- <output folder>
# It writes .wav files. For each of them, in website/assets/audio:
#   ffmpeg -i <name>.wav -b:a 64k -map_metadata -1 <name>.mp3   (sounds: add -ac 1)

const Composer = preload("res://addons/dcc_mcp_godot/music_composer.gd")
const Maker = preload("res://addons/dcc_mcp_godot/music_maker.gd")
const Synth = preload("res://addons/dcc_mcp_godot/sound_synth.gd")
const Sounds = preload("res://addons/dcc_mcp_godot/sound_library.gd")

# Style, seed, bars.
const MUSICS := [["kazoo", 4, 8], ["horror", 7, 4], ["epic", 2, 8]]
const SOUNDS := ["quack", "sad_trombone", "air_horn", "boing", "fart", "ta_da", "uh_oh", "honk", "drum_joke", "laugh", "splat", "coin"]
# Each loop is written with a little of its other end on both sides. A player can
# then loop inside, whatever silence the .mp3 format adds at the start.
const MARGIN_S := 0.25


func _init() -> void:
	var folder: String = OS.get_cmdline_user_args()[0]
	var musics := {}
	for wanted in MUSICS:
		var piece := Composer.compose({"style": wanted[0], "seed": wanted[1], "bars": wanted[2]})
		var layers := {}
		WorkerThreadPool.wait_for_group_task_completion(Maker.render(piece, layers))
		var measured := Maker.finish(piece, layers)
		if not measured.problems.is_empty(): push_error("%s: %s" % [wanted[0], measured.problems])
		for name in Composer.LAYERS:
			_write(folder.path_join("%s-%s.wav" % [wanted[0], name]), _wrapped(layers[name][0]), _wrapped(layers[name][1]))
		musics[wanted[0]] = {"seed": wanted[1], "tempo": piece.tempo, "key": piece.key, "scale": piece.scale, "seconds": layers.melody[0].size() / float(Synth.RATE), "steps": Composer.LAYERS.map(func(name): return piece.layers[name].step)}
	for name in SOUNDS: _write(folder.path_join("sound-%s.wav" % name), Sounds.make(name), PackedFloat32Array())
	var file := FileAccess.open(folder.path_join("audio.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"margin": MARGIN_S, "layers": Composer.LAYERS, "musics": musics, "sounds": SOUNDS}, "  ") + "\n")
	print("AUDIO_OK ", musics)
	quit()


func _wrapped(samples: PackedFloat32Array) -> PackedFloat32Array:
	var margin := int(MARGIN_S * Synth.RATE)
	return samples.slice(samples.size() - margin) + samples + samples.slice(0, margin)


func _write(path: String, left: PackedFloat32Array, right: PackedFloat32Array) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(Synth.wav(Synth.to_bytes(left, right), not right.is_empty()))
