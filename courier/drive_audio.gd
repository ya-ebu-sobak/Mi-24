extends Node

# Низкий тон, негромкий дребезг и шорох шин. Петли общие для трёх
# кузовов. Порядок настроек совпадает с Vehicle.Kind.
const RATE := 8000
const IDLE := [0.92, 1.11, 0.99]
const BODY := [1.0, 0.78, 0.95]
const GRAIN := [0.48, 0.70, 0.95]

var _motor: AudioStreamPlayer
var _grain: AudioStreamPlayer
var _tyres: AudioStreamPlayer
var _previous := -1.0
var _velocity := 0.0
var _load := 0.0

func _ready() -> void:
	set_process(false)
	var pair := _engine()
	_motor = _voice(pair[0])
	_grain = _voice(pair[1])
	_tyres = _voice(_road())

func _voice(loop: AudioStreamWAV) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = loop
	player.volume_linear = 0.0
	add_child(player)
	return player

# Сглаживание идёт по времени кадра. Ускорение просмотра не повышает
# тон мотора, меняется только время, за которое машина набрала скорость.
func drive(kind: int, speed: float, zoom_distance: float, playing: bool, rate: int, dt: float) -> void:
	if not _motor:
		return
	if not playing or dt <= 0.0 or not is_finite(dt + speed + zoom_distance):
		_previous = -1.0
		if _motor.playing:
			set_process(true)
		return
	set_process(false)
	kind = clampi(kind, 0, 2)
	var k := float(clampi(rate, 1, 12))
	var v := clampf(speed, 0.0, 21.0)
	var step := minf(dt, 0.1)
	var a := 0.0
	if _previous < 0.0:
		_velocity = v
		_load = 0.0
	else:
		a = clampf((v - _previous) / (dt * k * 1.8), -1.0, 1.0)
	_previous = v
	_velocity = lerpf(_velocity, v, 1.0 - exp(-9.0 * step))
	_load = lerpf(_load, a, 1.0 - exp(-6.0 * step))
	var roll := _velocity / 21.0
	var revs := 0.77 * _velocity / (_velocity + 6.0)
	var pitch := float(IDLE[kind]) + revs + 0.12 * _load
	var range_gain := 10.0 / clampf(zoom_distance, 10.0, 55.0)
	var level := range_gain / (1.0 + 0.045 * (k - 1.0))
	var blend := 1.0 - exp(-11.0 * step)
	_mix(_motor, pitch, level * BODY[kind] * (0.078 + 0.04 * roll + 0.024 * _load), blend)
	_mix(_grain, pitch, level * GRAIN[kind] * (0.06 + 0.055 * roll + 0.035 * _load), blend)
	_mix(_tyres, 0.71 + 0.39 * roll, level * 0.15 * roll, blend)

func _mix(player: AudioStreamPlayer, pitch: float, gain: float, blend: float) -> void:
	if not player.playing:
		player.pitch_scale = pitch
		player.volume_linear = 0.0
		player.play()
	elif not is_equal_approx(player.pitch_scale, pitch):
		player.pitch_scale = lerpf(player.pitch_scale, pitch, blend)
	var level := player.volume_linear
	if absf(level - gain) > 0.000005:
		player.volume_linear = lerpf(level, gain, blend)

# Пауза и перемотка могут прислать всего один нулевой шаг.
func _process(dt: float) -> void:
	var decay := exp(-48.0 * dt)
	_motor.volume_linear *= decay
	_grain.volume_linear *= decay
	_tyres.volume_linear *= decay
	if maxf(_motor.volume_linear, _tyres.volume_linear) < 0.00005:
		stop()

func stop() -> void:
	set_process(false)
	_previous = -1.0
	for player: AudioStreamPlayer in [_motor, _grain, _tyres]:
		if player:
			player.volume_linear = 0.0
			player.stop()

func _exit_tree() -> void:
	stop()

# Для шума запускаем фильтры с конца той же петли. На шве состояния
# совпадают, а в основном тоне укладывается целое число периодов.
static func _noise(n: int, seed_value: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var result := PackedFloat32Array()
	result.resize(n)
	for i in n:
		result[i] = rng.randf_range(-1.0, 1.0)
	return result

static func _engine() -> Array[AudioStreamWAV]:
	var n := RATE * 5 / 4
	var noise := _noise(n, 7301)
	var body := PackedByteArray()
	var grit := PackedByteArray()
	body.resize(n * 2)
	grit.resize(n * 2)
	var air := 0.0
	var low := 0.0
	var rumble := 0.0
	for i in range(-512, n):
		air += 0.55 * (noise[i] - air)
		low += 0.19 * (air - low)
		rumble += 0.055 * (low - rumble)
		if i < 0:
			continue
		var turn := TAU * i / n
		var phase := turn * 47.0 + 0.225 * sin(2.0 * turn) + 0.08 * sin(6.0 * turn)
		var beat := sin(phase * 2.0 - 0.4)
		var third := sin(phase * 3.0 + 0.6)
		var bass := 0.11 * sin(phase) + 0.175 * beat + 0.08 * third
		var spark := 0.085 * sin(4.0 * phase + 1.4) + 0.054 * sin(7.0 * phase + 0.1)
		var pulse := 0.55 + 0.3 * beat + 0.17 * third
		body.encode_s16(2 * i, roundi(32767 * (bass + 0.59 * (low - rumble) * pulse)))
		grit.encode_s16(2 * i, roundi(32767 * (spark + 0.59 * (air - low) * pulse)))
	return [_stream(body), _stream(grit)]

static func _road() -> AudioStreamWAV:
	var n := RATE * 2
	var noise := _noise(n, 3708)
	var data := PackedByteArray()
	data.resize(2 * n)
	var air := 0.0
	var hum := 0.0
	var low := 0.0
	for i in range(-512, n):
		air += (noise[i] - air) * 0.60
		hum += (air - hum) * 0.21
		low += (hum - low) * 0.056
		if i >= 0:
			var tread := 0.91 * (hum - low) + 0.14 * (air - hum)
			data.encode_s16(2 * i, roundi(32767 * tread))
	return _stream(data)

static func _stream(data: PackedByteArray) -> AudioStreamWAV:
	var loop := AudioStreamWAV.new()
	loop.format = AudioStreamWAV.FORMAT_16_BITS
	loop.mix_rate = RATE
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = data.size() / 2
	# Ресемплер читает за границей петли. Там должны идти первые отсчёты
	# следующего оборота вместо нулей, иначе на шве слышен щелчок.
	data.append_array(data.slice(0, 32))
	loop.data = data
	return loop
