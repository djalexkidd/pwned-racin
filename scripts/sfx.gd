class_name Sfx
extends Node
## Sound. Engine, tyres, wind and effects are synthesised at startup; the
## instant replay jingle, the "pwned" shouts and the moo come from assets/sounds.

const RATE := 22050
const REPLAY_JINGLE := preload("res://assets/sounds/instant-replay.ogg")
const CREDIT := preload("res://assets/sounds/credit.ogg")
const MOO := preload("res://assets/sounds/moo.mp3")
## The credit sound, a C, played as the first notes of Super Mario Bros. for the cheat code:
## when each note starts, in eighths, and its height in semitones above C.
const CREDIT_TUNE: Array[Vector2i] = [
	Vector2i(0, 4), Vector2i(1, 4), Vector2i(3, 4), Vector2i(5, 0), Vector2i(6, 4), Vector2i(8, 7),
]
const CREDIT_TUNE_EIGHTH := 0.15
## Octaves above the recording, whose low C hardly carries a melody.
const CREDIT_TUNE_OCTAVE := 1
const CREDIT_TUNE_TAIL := 0.7 # Length of the last note.
const PWNED: Array[AudioStream] = [
	preload("res://assets/sounds/pwned1.ogg"),
	preload("res://assets/sounds/pwned2.ogg"),
	preload("res://assets/sounds/pwned3.ogg"),
	preload("res://assets/sounds/pwned4.ogg"),
	preload("res://assets/sounds/pwned5.ogg"),
	preload("res://assets/sounds/pwned6.ogg"),
	preload("res://assets/sounds/pwned7.ogg"),
]
## When the announcer shouts the word "PWNED" in each file above, in seconds.
const PWNED_WORD: Array[float] = [3.74, 2.15, 2.39, 2.28, 2.24, 3.32, 1.87]

## Share of these two sounds, 0 to 1, from the options.
var engine_volume := 1.0
var wind_volume := 1.0

var _engine := AudioStreamPlayer.new()
var _skid := AudioStreamPlayer.new()
var _wind := AudioStreamPlayer.new()
var _effects := AudioStreamPlayer.new()
var _credit := AudioStreamPlayer.new()
var _credit_tune: AudioStreamWAV # Built when first needed.
var _jingle := AudioStreamPlayer.new()
var _pwned := AudioStreamPlayer.new()
var _blast := AudioStreamPlayer.new()
var _moo := AudioStreamPlayer.new()
var _streams := {}
var _last_pwned := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_streams = {
		crash = _crash_sound(),
		stall = _noise_burst(0.25, 0.08, 0.7),
		grind = _grind_sound(),
		starter = _starter_sound(),
		beep = _tones([[660.0, 0.18]]),
		go = _tones([[1320.0, 0.5]]),
		tick = _tones([[990.0, 0.07]]),
		select = _tones([[520.0, 0.05], [780.0, 0.07]]),
		checkpoint = _tones([[784.0, 0.1], [988.0, 0.1], [1175.0, 0.1], [1568.0, 0.28]]),
		lap = _tones([[523.0, 0.12], [659.0, 0.12], [784.0, 0.12], [1047.0, 0.4]]),
		over = _tones([[392.0, 0.25], [330.0, 0.25], [262.0, 0.6]]),
	}
	_engine.stream = _engine_loop()
	_skid.stream = _noise_loop(0.35)
	_wind.stream = _noise_loop(0.06)
	_effects.max_polyphony = 4
	_jingle.stream = REPLAY_JINGLE
	_credit.stream = CREDIT
	_blast.stream = _explosion_sound()
	_moo.stream = MOO
	_blast.volume_db = -9.0 # The word "PWNED" is shouted over it.
	_credit.volume_db = 10.0 # The recording is very quiet.
	for player: AudioStreamPlayer in [_engine, _skid, _wind, _effects, _credit, _jingle, _pwned, _blast, _moo]:
		add_child(player)
	silence_car()


func set_volume(volume: float) -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))


func play(effect: String, trim_db := 0.0) -> void:
	_effects.stream = _streams[effect]
	_effects.volume_db = (-4.0 if effect == "crash" else -10.0) + trim_db
	_effects.play()


func update_car(rpm: float, throttle: float, slip: float, speed: float, grass: bool) -> void:
	for player: AudioStreamPlayer in [_engine, _skid, _wind]:
		if not player.playing:
			player.play()
	_engine.pitch_scale = clampf(rpm / 3000.0, 0.25, 3.0)
	_engine.volume_db = lerpf(-19.0, -11.0, throttle) + linear_to_db(maxf(engine_volume, 0.0001)) if rpm > 300.0 else -80.0
	var rub := 0.35 * clampf(absf(speed) / 15.0, 0.0, 1.0) if grass else slip
	_skid.pitch_scale = 0.5 if grass else 1.0
	_skid.volume_db = linear_to_db(maxf(rub * 0.32, 0.0001))
	_wind.volume_db = linear_to_db(maxf(clampf(absf(speed) / 60.0, 0.0, 1.0) * 0.5 * wind_volume, 0.0001))


func silence_car() -> void:
	for player: AudioStreamPlayer in [_engine, _skid, _wind]:
		player.stop()


func play_credit(as_tune := false) -> void:
	if as_tune and _credit_tune == null:
		_credit_tune = _build_credit_tune()
	_credit.stream = _credit_tune if as_tune else CREDIT
	_credit.play()


func start_replay_jingle() -> void:
	_jingle.volume_db = -3.0
	_jingle.play()


## Picks a random shout, never the same twice in a row. Returns how long before
## the crash it has to start for the word "PWNED" to land on the impact.
func choose_pwned() -> float:
	var pick := randi() % PWNED.size()
	if pick == _last_pwned:
		pick = (pick + 1) % PWNED.size()
	_last_pwned = pick
	_pwned.stream = PWNED[pick]
	return PWNED_WORD[pick] + AudioServer.get_output_latency()


## Time left before the word "PWNED" is heard, or INF when nobody is shouting.
func time_to_pwned() -> float:
	if not _pwned.playing:
		return INF
	var heard := _pwned.get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()
	return PWNED_WORD[PWNED.find(_pwned.stream)] - heard


## Plays the chosen shout over a quieter jingle.
func play_pwned() -> void:
	_pwned.play()
	create_tween().tween_property(_jingle, "volume_db", -14.0, 0.15)


## Has its own player: it is long, and must stop with the replay.
func play_explosion() -> void:
	_blast.play()


## Has its own player, as the crash sound starts at the same time. One hit makes several contacts.
func play_moo() -> void:
	if not _moo.playing:
		_moo.play()


func stop_moo() -> void:
	_moo.stop()


func stop_replay() -> void:
	_blast.stop()
	_jingle.stop()
	_pwned.stop()


# ---------------------------------------------------------------- synthesis

## One sound rather than six, so that the rhythm does not depend on the frame rate.
func _build_credit_tune() -> AudioStreamWAV:
	var rate := AudioServer.get_mix_rate()
	var samples := PackedFloat32Array()
	for i in CREDIT_TUNE.size():
		var note := CREDIT_TUNE[i]
		var last := i == CREDIT_TUNE.size() - 1
		var seconds := CREDIT_TUNE_TAIL if last else (CREDIT_TUNE[i + 1].x - note.x) * CREDIT_TUNE_EIGHTH
		var fade := (0.3 if last else 0.008) * rate # Notes cut short would click.
		var playback := CREDIT.instantiate_playback()
		playback.start()
		var frames := playback.mix_audio(pow(2.0, CREDIT_TUNE_OCTAVE + note.y / 12.0), int(seconds * rate))
		playback.stop()
		for k in frames.size():
			samples.append((frames[k].x + frames[k].y) * 0.5 * minf((frames.size() - k) / fade, 1.0))
	var stream := _to_stream(samples, false)
	stream.mix_rate = int(rate)
	return stream


func _to_stream(samples: PackedFloat32Array, looping: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	if looping:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_end = samples.size()
	return stream


## A loop of uneven combustion pulses, recorded at 3000 rpm.
func _engine_loop() -> AudioStreamWAV:
	var firing := 150.0 # Six cylinders at 3000 rpm.
	var pulses := 30
	var total := int(RATE * pulses / firing)
	var strength: Array[float] = []
	for i in pulses:
		strength.append([1.0, 0.72, 0.9, 0.66, 0.95, 0.78][i % 6])
	var samples := PackedFloat32Array()
	for i in total:
		var phase := float(i) / RATE * firing
		var index := int(phase) % pulses
		var f := phase - floorf(phase)
		var pulse := exp(-f * 4.5) * sin(f * TAU * 1.5)
		var hum := sin(phase * TAU / 3.0) * 0.35 + sin(phase * TAU) * 0.2
		samples.append((pulse * strength[index] + hum) * 0.7)
	return _to_stream(samples, true)


func _noise_loop(smoothing: float) -> AudioStreamWAV:
	var total := RATE
	var fade := 2000
	var raw := PackedFloat32Array()
	var value := 0.0
	for i in total + fade:
		value = lerpf(value, randf_range(-1.0, 1.0), smoothing)
		raw.append(value / sqrt(smoothing))
	# Cross-fade the end into the start so that the loop is seamless.
	for i in fade:
		raw[i] = lerpf(raw[total + i], raw[i], float(i) / fade)
	return _to_stream(raw.slice(0, total), true)


func _noise_burst(duration: float, smoothing: float, level: float) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var value := 0.0
	var total := int(duration * RATE)
	for i in total:
		value = lerpf(value, randf_range(-1.0, 1.0), smoothing)
		samples.append(value / sqrt(smoothing) * level * pow(1.0 - float(i) / total, 2.0))
	return _to_stream(samples, false)


## Teeth clashing: noise chopped at the rate the gears rattle.
func _grind_sound() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var total := int(0.4 * RATE)
	for i in total:
		var t := float(i) / RATE
		var tooth := 1.0 - fposmod(t * 95.0, 1.0)
		var ring := sin(TAU * 1850.0 * t) * 0.4 + sin(TAU * 2630.0 * t) * 0.3
		samples.append((randf_range(-0.7, 0.7) + ring) * tooth * tooth * minf((total - i) / 1500.0, 1.0))
	return _to_stream(samples, false)


func _starter_sound() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for i in int(Car.STARTER_TIME * RATE):
		var t := float(i) / RATE
		var stroke := 0.6 + 0.4 * sin(TAU * 9.0 * t)
		samples.append((sin(TAU * 170.0 * t) * 0.5 + sin(TAU * 510.0 * t) * 0.25 + randf_range(-0.2, 0.2)) * stroke)
	return _to_stream(samples, false)


## Low boom, metal crunch, then falling glass.
func _crash_sound() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var low := 0.0
	var total := int(1.6 * RATE)
	for i in total:
		var t := float(i) / RATE
		var noise := randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.12)
		var sound := low * 2.6 * exp(-t * 5.0) + noise * 0.45 * exp(-t * 11.0)
		sound += sin(TAU * 58.0 * t) * 0.6 * exp(-t * 7.0)
		for partial: float in [523.0, 811.0, 1307.0]:
			sound += sin(TAU * partial * t) * 0.12 * exp(-t * 6.0)
		if t > 0.15 and randf() < 0.012:
			sound += noise * 0.6 * exp(-t * 1.8)
		samples.append(sound * 0.8)
	return _to_stream(samples, false)


## Deep boom, then the fire roaring and crackling until the end of the replay.
func _explosion_sound() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	var low := 0.0
	var roar := 0.0
	var crackle := 0.0
	var total := int(4.8 * RATE)
	for i in total:
		var t := float(i) / RATE
		var noise := randf_range(-1.0, 1.0)
		low = lerpf(low, noise, 0.05)
		roar = lerpf(roar, noise, 0.02)
		crackle = randf_range(0.3, 1.0) if randf() < 0.0008 else crackle * 0.985
		var sound := low * 5.0 * exp(-t * 2.2) + noise * 0.3 * exp(-t * 14.0)
		sound += sin(TAU * (34.0 * t - 5.0 * exp(-t * 6.0))) * 0.7 * exp(-t * 2.8)
		var fire := minf(t * 2.0, 1.0) * minf((total - i) / (0.5 * RATE), 1.0)
		sound += (roar * 1.6 + noise * crackle * 0.45) * fire
		samples.append(sound * 0.8)
	return _to_stream(samples, false)


func _tones(notes: Array) -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	for note: Array in notes:
		var total := int(note[1] * RATE)
		for i in total:
			var t := float(i) / RATE
			var envelope := minf(float(i) / 60.0, 1.0) * minf(float(total - i) / 400.0, 1.0)
			# Square-ish wave for an arcade flavour.
			var wave := sin(TAU * note[0] * t) + sin(TAU * note[0] * 3.0 * t) / 3.0
			samples.append(wave * 0.5 * envelope)
	return _to_stream(samples, false)
