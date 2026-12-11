extends Node
## Audio playback: pooled sound effects, an announcer voice channel, and crossfading
## music, on the Music / SFX / Voice / Ambience buses (created here; Ambience carries each
## stage's background sound and crowd, so it can be turned down on its own). Every Button in the game gets
## focus/press sounds automatically. Purely cosmetic: nothing here affects gameplay.

const SFX_DIR := "res://assets/audio/sfx/"
const FIGHTER_VOICE_DIR := "res://assets/audio/voice/fighters/"
const VOICE_DIR := "res://assets/audio/voice/"
## Fighter voice files: drop-ins can be Ogg Vorbis, WAV or MP3.
const SHOUT_EXTENSIONS := ["ogg", "wav", "mp3"]
const MUSIC_DIR := "res://assets/audio/music/"
## Synthesized announcer stingers (tools/make_announcer_sfx.py): one short WAV per
## call-out, played quietly on the SFX bus at the matching HUD moment.
const ANNOUNCER_DIR := "res://assets/audio/announcer/"
const ANNOUNCER := {
	&"round_start": "round_start",
	&"fight_go": "fight_go",
	&"ko_boom": "ko_boom",
	&"perfect": "perfect",
	&"time_up": "time_up",
}
const SFX := {
	&"hit_light": ["impactPunch_medium_000", "impactPunch_medium_001", "impactPunch_medium_002", "impactPunch_medium_003", "impactPunch_medium_004"],
	&"hit_heavy": ["impactPunch_heavy_000", "impactPunch_heavy_001", "impactPunch_heavy_002", "impactPunch_heavy_003", "impactPunch_heavy_004"],
	&"block": ["impactPlate_light_000", "impactPlate_light_001", "impactPlate_light_002", "impactPlate_light_003", "impactPlate_light_004"],
	&"fall": ["impactSoft_heavy_000", "impactSoft_heavy_001", "impactSoft_heavy_002", "impactSoft_heavy_003", "impactSoft_heavy_004"],
	&"bell": ["impactBell_heavy_000", "impactBell_heavy_001"],
	&"armor": ["impactPlate_light_000", "impactPlate_light_002", "impactPlate_light_004"], # played pitched down
	&"swing_light": ["swing_light.wav"],
	&"swing_heavy": ["swing_heavy.wav"],
	&"energy": ["energy.wav"],
	&"super": ["super.wav"],
	&"ui_focus": ["select_001", "select_002", "select_003"],
	&"ui_accept": ["confirmation_001"],
	&"ui_back": ["back_001"],
}
const MUSIC := {
	&"menu": "menu_space_battle",
	&"fight": "fight_heavy_battle_2",
	&"dojo": "fight_dojo_determination",
	&"rooftop": "fight_rooftop_midnight_drive",
	&"temple": "fight_temple_boss_koto",
	&"beach": "fight_beach_funky_house",
	&"market": "fight_market_jazzy_battle",
	&"train": "fight_train_determined_pursuit",
	&"courtyard": "fight_courtyard_dragon_dance",
}
const SFX_VOICES := 16
const MUSIC_FADE := 1.2

var _sfx: Dictionary = {} # name -> Array[AudioStream]
var _announcer := {} # name -> AudioStream (one stinger each)
var _pool: Array[AudioStreamPlayer] = []
var _next_player := 0
var _stinger: AudioStreamPlayer
var _stinger_queue: Array[Array] = []
var _voice: AudioStreamPlayer
var _music: Array[AudioStreamPlayer] = []
var _music_name: StringName
var _active_music := 0
var _music_tween: Tween
var _music_loops := {} # StringName -> { start: float, end: float, fade: float }
var _rng := RandomNumberGenerator.new() # cosmetic only, never gameplay RNG
var _voice_queue: Array[String] = []
var _shouts := {} # "<id>_<kind>" -> Array[AudioStream]

const LIMITER_CEILING_DB := -1.0


func _has_limiter() -> bool:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			return true
	return false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "SFX", "Voice", "Ambience"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	# Announcer, hits and music together used to reach 0 dBFS and clip. A limiter on the
	# master keeps peaks just under it and leaves everything quieter untouched.
	if not _has_limiter():
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = LIMITER_CEILING_DB
		limiter.release = 0.12
		AudioServer.add_bus_effect(0, limiter)
	for sound: StringName in SFX:
		var streams: Array[AudioStream] = []
		for file: String in SFX[sound]:
			streams.append(load(SFX_DIR + (file if file.contains(".") else file + ".ogg")))
		_sfx[sound] = streams
	for name: StringName in ANNOUNCER:
		var path: String = ANNOUNCER_DIR + String(ANNOUNCER[name]) + ".wav"
		if ResourceLoader.exists(path):
			_announcer[name] = load(path)
	for i in SFX_VOICES:
		_pool.append(_make_player("SFX"))
	_stinger = _make_player("SFX")
	_stinger.finished.connect(_play_next_stinger)
	_voice = _make_player("Voice")
	_voice.finished.connect(_play_next_voice)
	for i in 2:
		_music.append(_make_player("Music"))
	get_tree().node_added.connect(_on_node_added)


func _make_player(bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


## Plays a named effect (random variant, slight pitch variation).
func sfx(sound: StringName, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	var streams: Array = _sfx.get(sound, [])
	if streams.is_empty():
		return
	var player := _pool[_next_player]
	_next_player = (_next_player + 1) % _pool.size()
	player.stream = streams[_rng.randi() % streams.size()]
	player.volume_db = volume_db
	player.pitch_scale = pitch * _rng.randf_range(0.94, 1.06)
	player.play()


## A short synthesized announcer stinger (assets/audio/announcer/<name>.wav) on the SFX
## bus, for the ROUND / FIGHT! / K.O. / TIME / PERFECT call-outs. A new stinger cuts off
## the old one and cancels any queued sequence, so stingers never overlap.
func stinger(name: StringName, volume_db: float = 0.0) -> void:
	_stinger_queue.clear()
	if not _play_stinger(name, volume_db):
		_stinger.stop()


## Plays announcer stingers back to back ([&"ko_boom", -1.0], [&"perfect", -4.0]).
## Replaces any queued stingers.
func stinger_sequence(entries: Array) -> void:
	_stinger_queue.clear()
	for entry in entries:
		if entry is Array and entry.size() >= 1:
			_stinger_queue.append([entry[0] as StringName, float(entry[1]) if entry.size() > 1 else 0.0])
	_play_next_stinger()


func _play_stinger(name: StringName, volume_db: float) -> bool:
	var stream: AudioStream = _announcer.get(name)
	if stream == null:
		return false
	_stinger.stream = stream
	_stinger.volume_db = volume_db
	_stinger.pitch_scale = 1.0
	_stinger.play()
	return true


func _play_next_stinger() -> void:
	while not _stinger_queue.is_empty():
		var next: Array = _stinger_queue.pop_front()
		if _play_stinger(next[0], next[1]):
			return
	_stinger.stop()


## A fighter's shout: a random take of assets/audio/voice/fighters/<id>_<kind>_N.ogg
## (or .wav / .mp3; kinds: "special", "super", "ko"). With none of its own, the takes of
## `fallback_id` are used for every kind but "super" (a super's shout names the move).
## Silently does nothing if there are none. Returns the player it started
## (FighterModel.speak moves the mouth with it), or null.
func shout(fighter_id: StringName, kind: String, volume_db: float = 0.0, fallback_id: StringName = &"") -> AudioStreamPlayer:
	var key := "%s_%s" % [fighter_id, kind]
	if not _shouts.has(key):
		_shouts[key] = _shout_takes(key)
	if (_shouts[key] as Array).is_empty() and fallback_id != &"" and kind != "super":
		key = "%s_%s" % [fallback_id, kind]
		if not _shouts.has(key):
			_shouts[key] = _shout_takes(key)
	var streams: Array = _shouts[key]
	if streams.is_empty():
		return null
	var player := _pool[_next_player]
	_next_player = (_next_player + 1) % _pool.size()
	player.stream = streams[_rng.randi() % streams.size()]
	player.volume_db = volume_db
	player.pitch_scale = _rng.randf_range(0.97, 1.03)
	player.play()
	return player


## The takes <key>_1 .. <key>_8 in FIGHTER_VOICE_DIR, in any of SHOUT_EXTENSIONS (the first
## found per take number).
func _shout_takes(key: String) -> Array[AudioStream]:
	var takes: Array[AudioStream] = []
	for n in range(1, 9):
		for extension in SHOUT_EXTENSIONS:
			var path := FIGHTER_VOICE_DIR + "%s_%d.%s" % [key, n, extension]
			if ResourceLoader.exists(path):
				takes.append(load(path))
				break
	return takes


## Announcer line from assets/audio/voice/<line>.ogg. A new line cuts off the old one
## and cancels any queued sequence.
func voice(line: String) -> void:
	_voice_queue.clear()
	if not _play_voice(line):
		_voice.stop()


func _play_voice(line: String) -> bool:
	if line == "":
		return false
	var path := VOICE_DIR + line + ".ogg"
	if not ResourceLoader.exists(path):
		return false
	_voice.stream = load(path)
	_voice.play()
	return true


## Plays announcer lines back to back ("player_1", "winner"). Replaces any queued lines.
func voice_sequence(lines: Array) -> void:
	_voice_queue.clear()
	for line in lines:
		_voice_queue.append(String(line))
	_play_next_voice()


func _play_next_voice() -> void:
	while not _voice_queue.is_empty():
		if _play_voice(_voice_queue.pop_front()):
			return
	_voice.stop()


## Crossfades to a looping track; does nothing if it's already playing.
func music(track: StringName) -> void:
	if _music.size() < 2 or not MUSIC.has(track):
		return
	if track == _music_name and _music[_active_music].playing:
		return
	_music_name = track
	var stream := load(MUSIC_DIR + MUSIC[track] + ".ogg") as AudioStreamOggVorbis
	if stream == null:
		return
	if not _music_loops.has(track):
		_music_loops[track] = _music_loop_window(stream)
	var loop: Dictionary = _music_loops[track]
	stream.loop = true
	stream.loop_offset = loop.get("start", 0.0)
	_play_music_stream(stream, 0.0, MUSIC_FADE)


func _process(_delta: float) -> void:
	if _music.size() < 2 or _music_name == &"" or (_music_tween and _music_tween.is_running()):
		return
	var player := _music[_active_music]
	if not player.playing:
		return
	var loop: Dictionary = _music_loops.get(_music_name, {})
	var fade: float = loop.get("fade", 0.0)
	if fade <= 0.0:
		return
	var end_pos: float = loop.get("end", 0.0)
	if end_pos > fade and player.get_playback_position() >= end_pos - fade:
		_play_music_stream(player.stream as AudioStreamOggVorbis, loop.get("start", 0.0), fade)


func _play_music_stream(stream: AudioStreamOggVorbis, from_pos: float, fade: float) -> void:
	if _music_tween:
		_music_tween.kill()
	# Stop any leftover non-active player from an interrupted crossfade before swapping.
	var stale := _music[1 - _active_music]
	if stale.playing:
		stale.stop()
	var old := _music[_active_music]
	_active_music = 1 - _active_music
	var new := _music[_active_music]
	new.stream = stream
	new.volume_db = -40.0
	new.play(from_pos)
	_music_tween = create_tween().set_parallel()
	_music_tween.tween_property(new, "volume_db", 0.0, fade)
	if old.playing:
		_music_tween.tween_property(old, "volume_db", -40.0, fade)
		_music_tween.chain().tween_callback(old.stop)


## Finds the active audio window of a music OGG so looping skips leading encoder padding
## and crossfades before any trailing fade-out or silence.
func _music_loop_window(stream: AudioStreamOggVorbis) -> Dictionary:
	var dur := stream.get_length()
	if dur <= 0.2:
		return {"start": 0.0, "end": dur, "fade": 0.0}
	var sr := AudioServer.get_mix_rate()
	var pb := stream.instantiate_playback()
	if pb == null:
		return {"start": 0.0, "end": dur, "fade": 0.0}
	pb.start(0.0)
	var lead_frames := pb.mix_audio(1.0, int(sr * 0.5))
	var first_idx := 0
	for i in lead_frames.size():
		if maxf(absf(lead_frames[i].x), absf(lead_frames[i].y)) >= 0.003:
			first_idx = i
			break
	var loop_start := first_idx / sr
	if loop_start < 0.01:
		loop_start = 0.0
	var scan_s := minf(8.0, dur)
	pb.start(maxf(0.0, dur - scan_s))
	var tail_frames := pb.mix_audio(1.0, int(sr * (scan_s + 0.5)))
	pb.stop()
	if tail_frames.is_empty():
		return {"start": loop_start, "end": dur, "fade": 0.0}
	var win := maxi(int(sr * 0.1), 1)
	var last_loud_end := tail_frames.size()
	for end_i in range(tail_frames.size(), 0, -win):
		var start_i := maxi(0, end_i - win)
		var mx := 0.0
		for j in range(start_i, end_i):
			mx = maxf(mx, maxf(absf(tail_frames[j].x), absf(tail_frames[j].y)))
		if mx >= 0.15:
			last_loud_end = end_i
			break
	var exact_end := last_loud_end
	for j in range(last_loud_end - 1, maxi(0, last_loud_end - win) - 1, -1):
		if maxf(absf(tail_frames[j].x), absf(tail_frames[j].y)) >= 0.005:
			exact_end = j + 1
			break
	var tail_trim := (tail_frames.size() - exact_end) / sr
	var loop_end := dur - tail_trim
	var fade := 0.0
	if tail_trim > 0.25:
		fade = minf(MUSIC_FADE, maxf(0.2, (loop_end - loop_start) * 0.25))
	elif tail_trim >= 0.01 or loop_start >= 0.01:
		fade = 0.04
	return {"start": loop_start, "end": loop_end, "fade": fade}


func set_bus_volume(bus: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(index, linear <= 0.001)


func _on_node_added(node: Node) -> void:
	# node_added also fires when a node is reparented; connect each button only once.
	if node is BaseButton and not node.has_meta(&"ui_sounds"):
		node.set_meta(&"ui_sounds", true)
		var button := node as BaseButton
		button.focus_entered.connect(sfx.bind(&"ui_focus", -6.0))
		button.pressed.connect(sfx.bind(&"ui_accept", -4.0))
