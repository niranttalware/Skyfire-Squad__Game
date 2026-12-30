extends Node
## What the player likes: volumes, vibration, and how the touch controls feel and where they are.
## Saved on this phone only, never sent to other players. It also plays the music and makes the phone vibrate.

const FILE := "user://settings.cfg"
const Maps := preload("res://scripts/map2d.gd")
const NORMAL := {"music": 6, "sound": 10, "vibration": true, "sense": 5, "stick": 5, "button": 5}
const LOUD := {"menu": 0.0, "battle": -2.0}        # dB

var values := NORMAL.duplicate()
var places := {}                 # name of a control -> how far you moved it from its normal place
var changes := 0                 # goes up with every change, so the controls know when to draw again
var offer_practice := false      # the very first start of the game
var stick_size := 1.0
var button_size := 1.0
var sense := 1.0                 # 1.5 = a thumb has to move only two thirds of the way
var buzzes := 0                  # how often the phone was asked to vibrate

var _players := {}               # tune -> its player
var _try: AudioStreamPlayer
var _playing := ""
var _fade: Tween
var _buzz_end := 0
var _buzz_strength := 0.0


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "Sound"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	var cfg := ConfigFile.new()
	if cfg.load(FILE) == OK:
		for k in NORMAL:
			var v = cfg.get_value("settings", k, NORMAL[k])
			if typeof(v) == typeof(NORMAL[k]):
				values[k] = clampi(v, 0, 10) if v is int else v
		for k in (cfg.get_section_keys("places") if cfg.has_section("places") else PackedStringArray()):
			var at = cfg.get_value("places", k)
			if at is Vector2 and at.is_finite():
				places[k] = at
	else:
		offer_practice = not FileAccess.file_exists("user://profile.cfg")
	_apply()


func save() -> void:
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("settings", k, values[k])
	for k in places:
		cfg.set_value("places", k, places[k])
	cfg.save(FILE)


func change(key: String, value) -> void:
	values[key] = value
	_apply()


func reset() -> void:
	values = NORMAL.duplicate()
	places = {}
	_apply()
	save()


func percent(key: String) -> int:
	if key in ["music", "sound"]:
		return int(values[key]) * 10
	return roundi({"sense": sense, "stick": stick_size, "button": button_size}[key] * 100.0)


func _apply() -> void:
	changes += 1
	sense = 1.0 + (int(values["sense"]) - 5) * (0.1 if int(values["sense"]) > 5 else 0.08)
	stick_size = 1.0 + (int(values["stick"]) - 5) * 0.05
	button_size = 1.0 + (int(values["button"]) - 5) * 0.05
	for bus in [["Music", "music"], ["Sound", "sound"]]:
		var i := AudioServer.get_bus_index(bus[0])
		var v: float = int(values[bus[1]]) / 10.0
		AudioServer.set_bus_mute(i, v <= 0.0)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(0.001, pow(v, 1.5))))
	_rest_when_silent()


# ---------------------------------------------------------------- music

## "menu" or "battle". The old tune fades out while the new one fades in.
func play_music(tune: String) -> void:
	if tune == _playing:
		return
	_playing = tune
	if not _players.has(tune):
		var wav: AudioStreamWAV = load("res://assets2d/music/%s.wav" % tune)
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
		var p := AudioStreamPlayer.new()
		p.stream = wav
		p.bus = "Music"
		p.volume_db = -50.0
		add_child(p)
		_players[tune] = p
	if _fade:
		_fade.kill()
	_fade = create_tween().set_parallel()
	for t in _players:
		var p: AudioStreamPlayer = _players[t]
		if t == tune:
			p.stream_paused = false
			p.play()
			_fade.tween_property(p, "volume_db", LOUD[t], 0.8).from(-30.0)
		elif p.playing:
			_fade.tween_property(p, "volume_db", -50.0, 0.8)
			_fade.tween_callback(p.stop).set_delay(0.85)
	_rest_when_silent()


## Music at zero costs no work at all.
func _rest_when_silent() -> void:
	for t in _players:
		_players[t].stream_paused = int(values["music"]) == 0


## A short sound to hear how loud the effects are.
func try_sound() -> void:
	if _try == null:
		_try = AudioStreamPlayer.new()
		_try.stream = load("res://assets2d/sfx/pickup.wav")
		_try.bus = "Sound"
		add_child(_try)
	_try.play()


# ---------------------------------------------------------------- vibration

## Only a stronger one may interrupt a vibration, and weak ones never follow each other without a break.
func buzz(ms: int, strength: float) -> void:
	if not values["vibration"] or not Maps.phone:
		return
	var now := Time.get_ticks_msec()
	if now < _buzz_end and strength <= _buzz_strength:
		return
	_buzz_end = now + ms + 90
	_buzz_strength = strength
	buzzes += 1
	Input.vibrate_handheld(ms, clampf(strength, 0.05, 1.0))
