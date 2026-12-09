extends Node
class_name ProceduralAudio

const SAMPLE_RATE: float = 22050.0
const POOL_SIZE: int = 8
const PITCH_RANDOM_SFX: Array[String] = ["chop", "mine", "turret", "swing", "hit", "forage"]

var _players: Array[AudioStreamPlayer] = []
var _next_idx: int = 0
var _muted: bool = false

# Ambient procedural layers
var _amb_fire_player: AudioStreamPlayer = null
var _amb_rain_player: AudioStreamPlayer = null
var _amb_wind_player: AudioStreamPlayer = null

var _fire_target_vol: float = 0.0
var _rain_target_vol: float = 0.0
var _wind_target_vol: float = 0.0
var _fire_vol: float = 0.0
var _rain_vol: float = 0.0
var _wind_vol: float = 0.0
var _wind_phase: float = 0.0


func _ready() -> void:
	_setup_audio_buses()

	for i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = SAMPLE_RATE
		gen.buffer_length = 0.35
		player.stream = gen
		player.bus = "SFX"
		player.volume_db = -8.0
		add_child(player)
		_players.append(player)

	_amb_fire_player = _create_ambient_player()
	_amb_rain_player = _create_ambient_player()
	_amb_wind_player = _create_ambient_player()


func _setup_audio_buses() -> void:
	if AudioServer.get_bus_index("SFX") == -1:
		var sfx_idx := AudioServer.bus_count
		AudioServer.add_bus(sfx_idx)
		AudioServer.set_bus_name(sfx_idx, "SFX")
		AudioServer.set_bus_send(sfx_idx, "Master")

	if AudioServer.get_bus_index("Ambient") == -1:
		var amb_idx := AudioServer.bus_count
		AudioServer.add_bus(amb_idx)
		AudioServer.set_bus_name(amb_idx, "Ambient")
		AudioServer.set_bus_send(amb_idx, "Master")

	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx != -1 and AudioServer.get_bus_effect_count(master_idx) == 0:
		var limiter := AudioEffectLimiter.new()
		limiter.threshold_db = -3.0
		limiter.ceiling_db = -0.5
		AudioServer.add_bus_effect(master_idx, limiter)


func _create_ambient_player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = SAMPLE_RATE
	gen.buffer_length = 0.25
	p.stream = gen
	p.bus = "Ambient"
	p.volume_db = -80.0
	add_child(p)
	p.play()
	return p


func set_muted(muted: bool) -> void:
	_muted = muted
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx != -1:
		AudioServer.set_bus_mute(master_idx, _muted)


func update_ambient_targets(fire_prox: float, is_rain: bool, is_snow: bool, is_night: bool) -> void:
	_fire_target_vol = clampf(fire_prox, 0.0, 1.0) * 0.24
	_rain_target_vol = 0.18 if is_rain else 0.0
	_wind_target_vol = 0.20 if is_snow else (0.10 if is_night else 0.0)


func _process(delta: float) -> void:
	if _muted:
		return
	_fire_vol = lerpf(_fire_vol, _fire_target_vol, minf(1.0, delta * 2.5))
	_rain_vol = lerpf(_rain_vol, _rain_target_vol, minf(1.0, delta * 1.8))
	_wind_vol = lerpf(_wind_vol, _wind_target_vol, minf(1.0, delta * 1.8))
	_wind_phase += delta * 0.9

	_pump_ambient(_amb_fire_player, _fire_vol, 0)
	_pump_ambient(_amb_rain_player, _rain_vol, 1)
	_pump_ambient(_amb_wind_player, _wind_vol, 2)


func _pump_ambient(player: AudioStreamPlayer, vol: float, kind: int) -> void:
	if player == null:
		return
	if vol <= 0.005:
		player.volume_db = -80.0
		return
	player.volume_db = linear_to_db(vol)
	if not player.playing:
		player.play()
	var pb := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var avail := pb.get_frames_available()
	if avail <= 0:
		return
	var count := mini(avail, 512)
	for i in range(count):
		var s := 0.0
		match kind:
			0:
				# Warm campfire crackle
				var rumble := (randf() * 2.0 - 1.0) * 0.14
				var pop := (randf() * 2.0 - 1.0) * 0.65 if randf() < 0.006 else 0.0
				s = rumble + pop
			1:
				# Soft rainfall patter
				s = (randf() * 2.0 - 1.0) * 0.22
			2:
				# Cold wind howl
				var gust := 0.5 + 0.5 * sin(_wind_phase + float(i) * 0.0004)
				var tone := sin(TAU * (140.0 + gust * 75.0) * (float(i) / SAMPLE_RATE)) * 0.12
				var air := (randf() * 2.0 - 1.0) * 0.18 * (0.5 + gust * 0.5)
				s = tone + air
		pb.push_frame(Vector2(s, s))


func play_sfx(sfx_name: String) -> void:
	if _muted or _players.is_empty():
		return
	var player := _players[_next_idx]
	_next_idx = (_next_idx + 1) % POOL_SIZE
	player.pitch_scale = randf_range(0.92, 1.08) if (sfx_name in PITCH_RANDOM_SFX) else 1.0
	if not player.playing:
		player.play()
	var pb := player.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var avail := pb.get_frames_available()
	if avail <= 0:
		return

	var samples := _synthesize(sfx_name)
	var count := mini(samples.size(), avail)
	for i in range(count):
		var s := clampf(samples[i], -0.95, 0.95)
		pb.push_frame(Vector2(s, s))


func _synthesize(sfx_name: String) -> PackedFloat32Array:
	match sfx_name:
		"chop":
			return _gen_chop()
		"mine":
			return _gen_mine()
		"forage":
			return _gen_forage()
		"build":
			return _gen_build()
		"swing":
			return _gen_swing()
		"dash":
			return _gen_dash()
		"perfect_dash":
			return _gen_chime([659.25, 880.0, 1174.66], 0.05)
		"eat":
			return _gen_eat()
		"upgrade":
			return _gen_chime([440.0, 554.37, 659.25, 880.0], 0.08)
		"turret":
			return _gen_turret()
		"enemy_telegraph":
			return _gen_tone_sweep(520.0, 740.0, 0.09, 0.25)
		"hit":
			return _gen_hit()
		"kill":
			return _gen_kill()
		"dawn":
			return _gen_chime([392.0, 493.88, 587.33, 783.99], 0.11)
		"night":
			return _gen_chime([293.66, 261.63, 220.0], 0.16)
		"weather":
			return _gen_chime([523.25, 659.25], 0.12)
		"startle":
			return _gen_tone_sweep(680.0, 1120.0, 0.08, 0.22)
		"wildlife_harvest":
			return _gen_chime([523.25, 659.25, 783.99], 0.07)
		_:
			return _gen_tone_sweep(440.0, 440.0, 0.06, 0.2)


func _gen_chop() -> PackedFloat32Array:
	var n := int(0.11 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 38.0)
		var freq := lerpf(210.0, 95.0, t / 0.11)
		var body := sin(TAU * freq * t) * 0.65
		var click := (randf() * 2.0 - 1.0) * 0.35 * exp(-t * 80.0)
		out[i] = (body + click) * env * 0.6
	return out


func _gen_mine() -> PackedFloat32Array:
	var n := int(0.16 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 24.0)
		var ring := sin(TAU * 1180.0 * t) * 0.4 + sin(TAU * 1760.0 * t) * 0.3
		var strike := (randf() * 2.0 - 1.0) * 0.3 * exp(-t * 95.0)
		out[i] = (ring + strike) * env * 0.45
	return out


func _gen_forage() -> PackedFloat32Array:
	var n := int(0.12 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 28.0)
		var pluck := sin(TAU * lerpf(500.0, 780.0, t / 0.12) * t) * 0.35
		var leaf := (randf() * 2.0 - 1.0) * 0.25 * exp(-t * 45.0)
		out[i] = (pluck + leaf) * env * 0.45
	return out


func _gen_build() -> PackedFloat32Array:
	var n := int(0.15 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var thud := sin(TAU * 130.0 * t) * exp(-t * 32.0) * 0.6
		var snap := sin(TAU * 420.0 * t) * exp(-t * 48.0) * 0.35
		out[i] = (thud + snap) * 0.55
	return out


func _gen_swing() -> PackedFloat32Array:
	var n := int(0.09 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := sin(PI * (t / 0.09))
		var tone := sin(TAU * lerpf(360.0, 160.0, t / 0.09) * t) * 0.3
		var air := (randf() * 2.0 - 1.0) * 0.25
		out[i] = (tone + air) * env * 0.4
	return out


func _gen_dash() -> PackedFloat32Array:
	var n := int(0.14 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 18.0)
		var sweep := sin(TAU * lerpf(480.0, 140.0, t / 0.14) * t) * 0.3
		var wind := (randf() * 2.0 - 1.0) * 0.35
		out[i] = (sweep + wind) * env * 0.45
	return out


func _gen_eat() -> PackedFloat32Array:
	var n := int(0.18 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var c1 := exp(-pow((t - 0.025) * 45.0, 2.0))
		var c2 := exp(-pow((t - 0.10) * 45.0, 2.0))
		var crunch := (randf() * 2.0 - 1.0) * (c1 + c2 * 0.85)
		out[i] = crunch * 0.45
	return out


func _gen_turret() -> PackedFloat32Array:
	var n := int(0.10 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 42.0)
		var twang := sin(TAU * lerpf(720.0, 280.0, t / 0.10) * t)
		out[i] = twang * env * 0.38
	return out


func _gen_hit() -> PackedFloat32Array:
	var n := int(0.10 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 36.0)
		var punch := sin(TAU * lerpf(180.0, 65.0, t / 0.10) * t) * 0.7
		var grit := (randf() * 2.0 - 1.0) * 0.3
		out[i] = (punch + grit) * env * 0.55
	return out


func _gen_kill() -> PackedFloat32Array:
	var n := int(0.18 * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * 20.0)
		var pop := sin(TAU * lerpf(320.0, 110.0, t / 0.18) * t) * 0.45
		var spark := sin(TAU * 660.0 * t) * 0.25 * exp(-t * 28.0)
		out[i] = (pop + spark) * env * 0.5
	return out


func _gen_tone_sweep(f0: float, f1: float, dur: float, gain: float) -> PackedFloat32Array:
	var n := int(dur * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in range(n):
		var t := float(i) / SAMPLE_RATE
		var env := exp(-t * (4.0 / dur))
		var freq := lerpf(f0, f1, t / dur)
		out[i] = sin(TAU * freq * t) * env * gain
	return out


func _gen_chime(freqs: Array, step_dur: float) -> PackedFloat32Array:
	var total := freqs.size() * step_dur + 0.12
	var n := int(total * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for idx in range(freqs.size()):
		var f := float(freqs[idx])
		var start_t := idx * step_dur
		var start_i := int(start_t * SAMPLE_RATE)
		for i in range(start_i, n):
			var local_t := float(i - start_i) / SAMPLE_RATE
			var env := exp(-local_t * 11.0)
			out[i] += sin(TAU * f * local_t) * env * 0.22
	return out
