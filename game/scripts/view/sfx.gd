extends Node
## Autoload "Sfx". Two separate channels: personal sounds (only when the local player is involved)
## and spatial world sounds with distance falloff. Voices are limited and have cooldowns.
var _streams := {}
var _near: Array[AudioStreamPlayer] = []
var _world: Array[AudioStreamPlayer3D] = []
var _music := AudioStreamPlayer.new()
var _mouth := AudioStreamPlayer.new()      # your own character says one thing at a time
var _said := ""
var _picked := {}     # the variant that played last
var _last := {}
var _tune := ""
var muted := false
var played := {}      # counts, used by the tests

func _ready() -> void:
	if OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args():
		muted = true
		return
	for b in ["Sfx", "Music"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
	_mouth.bus = "Sfx"
	add_child(_mouth)
	for i in 12:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx"
		add_child(p)
		_near.append(p)
	for i in 12:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Sfx"
		p.unit_size = 7.0
		p.max_distance = 34.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.6
		add_child(p)
		_world.append(p)
	_music.bus = "Music"
	add_child(_music)

func set_volumes(sfx: float, music: float) -> void:
	if muted: return
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Sfx"), sfx)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Music"), music * 0.6)

## Every recording of a sound: name_1, name_2, ... or just the one called name.
func variants(n: String) -> Array:
	if not _streams.has(n):
		var list := []
		while ResourceLoader.exists("res://audio/%s_%d.res" % [n, list.size() + 1]): list.append(load("res://audio/%s_%d.res" % [n, list.size() + 1]))
		if list.is_empty() and ResourceLoader.exists("res://audio/%s.res" % n): list.append(load("res://audio/%s.res" % n))
		_streams[n] = list
	return _streams[n]

## One of them at random, never the same twice in a row.
func _stream(n: String) -> AudioStream:
	var list := variants(n)
	if list.is_empty(): return null
	var last: int = _picked.get(n, -1)
	var i := randi() % list.size()
	if i == last: i = (i + 1 + randi() % maxi(1, list.size() - 1)) % list.size()
	_picked[n] = i
	return list[i]

func _ready_to_play(n: String, gap: int) -> bool:
	if muted or variants(n).is_empty(): return false
	var now := Time.get_ticks_msec()
	if now - _last.get(n, -9999) < gap: return false
	_last[n] = now
	played[n] = played.get(n, 0) + 1
	return true

## Something that happened to, or was done by, the local player. Also menu sounds.
func personal(n: String, vol := 0.0, vary := 0.08, pitch := 1.0, recording := "") -> void:
	if not _ready_to_play(n, 50): return
	for p in _near:
		if not p.playing:
			p.stream = _stream(recording if recording else n)
			p.volume_db = vol
			p.pitch_scale = pitch * randf_range(1.0 - vary, 1.0 + vary)
			p.play()
			return

## A blow. Blows in quick succession climb half a tone each, like a combo, and get a little softer, so that a brawl does not
## become a drum roll. The ones you take yourself sound lower than the ones you deal.
var _heat := 0
var _blow_at := -9999
func blow(n: String, taken := false) -> void:
	var now := Time.get_ticks_msec()
	_heat = mini(_heat + 1, 4) if now - _blow_at < 800 else 0
	_blow_at = now
	personal(n, -0.8 * _heat, 0.025, (0.84 if taken else 1.0) * pow(2.0, _heat / 12.0))

## The voice of a character. Girls have recordings of their own (ouch_g next to ouch), and every look sounds a little higher or lower,
## always the same way.
## Your own voice cuts itself off, those of others (`mine` false) overlap softly.
func voice(n: String, avatar: int, mine := true, vol := 0.0) -> void:
	var girl := n + "_g"
	var said := girl if Avatar.pick(avatar, Avatar.GENDER) == 1 and not variants(girl).is_empty() else n
	var pitch := tone_of(avatar)
	if not mine: personal(n, vol, 0.03, pitch, said); return
	if _mouth.playing and _said == "yell" and n == "ouch": return     # too busy screaming
	if not _ready_to_play(n, {"yell": 900, "ouch": 1600, "atk_punch": 1100, "atk_kick": 1100}.get(n, 120)): return
	_said = n
	_mouth.stream = _stream(said)
	_mouth.volume_db = vol
	_mouth.pitch_scale = pitch * randf_range(0.97, 1.03)
	_mouth.play()

static func tone_of(avatar: int) -> float:
	return 0.93 + 0.14 * fposmod(avatar * 0.61803, 1.0)

## Something in the world. Heard by everyone near it.
func world(n: String, pos: Vector3, vol := 0.0) -> void:
	if not _ready_to_play(n, 90): return
	for p in _world:
		if not p.playing:
			p.stream = _stream(n)
			p.volume_db = vol
			p.global_position = pos
			p.pitch_scale = randf_range(0.9, 1.1)
			p.play()
			return

func music(n: String) -> void:
	if muted or n == _tune: return
	_tune = n
	_music.stop()
	if n != "":
		_music.stream = _stream(n)
		if _music.stream: _music.play()
