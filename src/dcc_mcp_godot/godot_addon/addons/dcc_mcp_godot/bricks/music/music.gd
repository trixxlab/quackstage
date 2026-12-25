extends Node
## Music that follows the game. Made by compose_music or by you: any sound works,
## and a music in layers grows and calms down with [member intensity].
##
## [codeblock]
## Music.play("res://music/village/village.tres")
## Music.intensity = 0.9          # danger: every layer plays
## Music.stinger("win")           # a short phrase, in the key of the music
## Music.beat.connect(func(number): $Sprite.scale = Vector2.ONE * 1.2)
## [/codeblock]

## A beat of the music that plays. Count from 0.
signal beat(number: int)
## The first beat of each bar.
signal bar(number: int)

const SILENT := -60.0

## Played as soon as the game starts.
@export var start_with: AudioStream
## 0 is calm, 1 is danger. Layers come in one after another.
@export_range(0.0, 1.0, 0.01) var intensity := 0.6
## Volume of the music, in decibels.
@export_range(-40.0, 6.0, 0.5) var volume := -8.0
## The audio bus. It is created when the project has none of that name.
@export var bus := &"Music"
## Seconds for a layer to come in or to go out.
@export_range(0.05, 10.0, 0.05) var fade := 1.2
@export_group("Danger")
## When filled, the music grows with the number of nodes of this group.
@export var danger_group := &""
## How many of them make the music as intense as it can be.
@export_range(1, 200) var danger_count := 5
## Only those this close to the player count: metres, or pixels in 2D. 0 counts all.
@export var danger_distance := 0.0
## The group of the player, to measure that distance.
@export var player_group := &"player"

var _player: AudioStreamPlayer
var _leaving: AudioStreamPlayer
var _voice: AudioStreamPlayer
var _levels := []
var _steps := []
var _tempo := 0.0
var _beats := 0
var _last := -1
var _turns := 0
var _clock := 0.0
var _next := {}
var _duck := 0.0
var _duck_left := 0.0
var _count_in := 0.0
# A machine without sound has no audio clock: the game's own time replaces it.
var _silent_machine := AudioServer.get_driver_name() == "Dummy"


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	if AudioServer.get_bus_index(bus) < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	_player = _new_player()
	_leaving = _new_player()
	_voice = _new_player()
	if start_with != null: play(start_with)


func _new_player() -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


## Play a music: a path, or a stream. It waits for the end of the bar, unless
## nothing plays or [param now] is true.
func play(music: Variant, now := false) -> void:
	var stream: AudioStream = load(music) if music is String else music
	if stream == null:
		push_warning("Music: %s cannot be played" % music)
		return
	if _player.playing and _player.has_meta("source") and _player.get_meta("source") == stream: return
	if _player.playing and not now and _tempo > 0.0: _next = {"stream": stream}
	else: _start(stream)


func stop(seconds := 1.0) -> void:
	_next = {}
	_tempo = 0.0
	_let_go(seconds)


func is_playing() -> bool:
	return _player.playing


## A short phrase on the next beat, while the music steps back. [param what] is
## "win", "lose", "surprise", the name of a file next to the music, or a stream.
func stinger(what: Variant) -> void:
	var stream: AudioStream = what if what is AudioStream else null
	if stream == null:
		var folder := ""
		if _player.has_meta("source"): folder = _player.get_meta("source").resource_path.get_base_dir()
		for path in [str(what), folder.path_join(str(what) + ".res")]:
			if ResourceLoader.exists(path): stream = load(path)
	if stream == null:
		push_warning("Music: no phrase named %s next to the music" % what)
		return
	var wait := 0.0
	if _tempo > 0.0 and _player.playing: wait = (1.0 - fposmod(position_in_beats(), 1.0)) * 60.0 / _tempo
	if wait > 0.03: await get_tree().create_timer(wait, true, false, true).timeout
	_voice.stream = stream
	_voice.volume_db = volume + 3.0
	_voice.play()
	duck(-14.0, stream.get_length() * 0.8)


## Lower the music for a while: a dialogue, an announcement.
func duck(decibels := -10.0, seconds := 1.0) -> void:
	_duck = minf(decibels, 0.0)
	_duck_left = maxf(_duck_left, seconds)


## Where the music is, in beats since it started. -1 without music in rhythm.
func position_in_beats() -> float:
	if _tempo <= 0.0 or not _player.playing: return -1.0
	return _turns * _beats + _time() * _tempo / 60.0


## How close the next beat is, from 0 (just after) to 1. For things that dance.
func beat_phase() -> float:
	return maxf(0.0, fposmod(position_in_beats(), 1.0)) if _tempo > 0.0 else 0.0


func tempo() -> float:
	return _tempo


## Is this moment on the beat? For a game of rhythm, or a bonus nobody expects.
func on_beat(tolerance := 0.12) -> bool:
	if _tempo <= 0.0 or not _player.playing: return false
	var phase := beat_phase() * 60.0 / _tempo
	return phase < tolerance or 60.0 / _tempo - phase < tolerance


func _time() -> float:
	if _silent_machine: return _clock
	return maxf(0.0, _player.get_playback_position() + AudioServer.get_time_since_last_mix() - _count_in)


func _start(stream: AudioStream) -> void:
	_let_go(0.6 if _tempo > 0.0 else 0.25)
	# Its own copy: two players of the same music must not share their volumes.
	_player.stream = stream.duplicate() if stream is AudioStreamSynchronized else stream
	_player.set_meta("source", stream)
	_tempo = float(stream.get_meta("tempo", 0.0))
	_beats = int(stream.get_meta("beats", 0))
	_steps = stream.get_meta("steps", [])
	_levels = _steps.map(func(step): return 1.0 if intensity >= step else 0.0)
	_apply_levels()
	_player.volume_db = volume
	_player.play()
	_count_in = AudioServer.get_output_latency()
	_last = -1
	_turns = 0
	_clock = 0.0


func _let_go(seconds: float) -> void:
	if not _player.playing: return
	var old := _player
	_player = _leaving
	_leaving = old
	_player.stop()
	var tween := create_tween().set_ignore_time_scale(true)
	tween.tween_property(old, "volume_db", SILENT, maxf(0.05, seconds)).set_ease(Tween.EASE_IN)
	tween.tween_callback(old.stop)


func _process(delta: float) -> void:
	# The music keeps its pace when the game slows down.
	delta /= maxf(0.01, Engine.time_scale)
	if not danger_group.is_empty(): _follow_danger(delta)
	_duck_left -= delta
	if _duck_left <= 0.0: _duck = move_toward(_duck, 0.0, delta * 20.0)
	if not _player.playing: return
	_player.volume_db = move_toward(_player.volume_db, volume + _duck, delta * 60.0)
	for index in _levels.size(): _levels[index] = move_toward(_levels[index], 1.0 if intensity >= _steps[index] else 0.0, delta / fade)
	_apply_levels()
	if _tempo <= 0.0: return
	_clock += delta
	var length := _beats * 60.0 / _tempo
	if _silent_machine and _clock >= length: _clock -= length
	var number := int(_time() * _tempo / 60.0)
	if number < _last - 1: _turns += 1
	if number == _last: return
	_last = number
	var total := _turns * _beats + number
	beat.emit(total)
	if number % 4 != 0: return
	bar.emit(total / 4)
	if not _next.is_empty():
		var stream: AudioStream = _next.stream
		_next = {}
		_start(stream)


func _apply_levels() -> void:
	if not _player.stream is AudioStreamSynchronized: return
	for index in mini(_levels.size(), _player.stream.stream_count):
		_player.stream.set_sync_stream_volume(index, linear_to_db(maxf(0.001, _levels[index])) if _levels[index] > 0.0 else -80.0)


func _follow_danger(delta: float) -> void:
	var near := get_tree().get_nodes_in_group(danger_group)
	var player := get_tree().get_first_node_in_group(player_group)
	if danger_distance > 0.0 and player != null and "global_position" in player:
		near = near.filter(func(node): return "global_position" in node and typeof(node.global_position) == typeof(player.global_position) and node.global_position.distance_to(player.global_position) < danger_distance)
	var wanted := clampf(0.35 + 0.65 * near.size() / danger_count, 0.0, 1.0) if not near.is_empty() else 0.3
	# Quick to worry, slow to calm down.
	intensity = move_toward(intensity, wanted, delta * (0.8 if wanted > intensity else 0.12))
