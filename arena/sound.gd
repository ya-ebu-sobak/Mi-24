extends Node

# Короткие созвучия в полутонах. Старт, 1, 2, 3, касания, три исхода.
const RATE := 12000
const AIR_GAIN := 0.105
const NOTES := [[7, 12], [4], [2], [0], [2, -3], [4, 9], [-3, -5, -12], [0, 7, 0], [0, 4, 7, 12]]

# Общую громкость и отключение звука уже учитывает шина Master.
var volume := 1.0:
	set(value):
		volume = clampf(value, 0.0, 1.0)
		for voice in _voices:
			voice.volume_linear = volume
		if _wind:
			_wind.volume_linear = volume * _flow * AIR_GAIN

var _voices: Array[AudioStreamPlayer] = []
var _clips: Array[AudioStreamWAV] = []
var _wind: AudioStreamPlayer
var _flow := 0.0
var _target := 0.0
var _paused := false

func _ready() -> void:
	set_process(false)
	for i in NOTES.size():
		_clips.append(_chime(NOTES[i], i >= 6))
	_clips.append(_wave())
	for i in 4:
		var voice := AudioStreamPlayer.new()
		voice.volume_linear = volume
		add_child(voice)
		_voices.append(voice)
	_wind = AudioStreamPlayer.new()
	_wind.stream = _breeze()
	_wind.volume_linear = 0.0
	add_child(_wind)

# Вызывается один раз при смене числа. Ноль означает старт.
func countdown(n: int) -> void:
	if n >= 0 and n <= 3:
		_play(n)

func pulse() -> void:
	_play(NOTES.size())

func contact(gained: bool) -> void:
	_play(5 if gained else 4)

# 1 — победа, 0 — ничья, −1 — поражение.
func result(outcome: int) -> void:
	drive(0.0, false)
	_play(7 + clampi(outcome, -1, 1))

func _play(index: int) -> void:
	if _paused or volume <= 0.0:
		return
	# При одновременных сигналах оставляем один голос для финала.
	for i in _voices.size():
		if not _voices[i].playing and (i < 3 or (index >= 6 and index < NOTES.size())):
			_voices[i].stream = _clips[index]
			_voices[i].play()
			return

func drive(speed01: float, boost := false) -> void:
	if not _wind or _paused:
		return
	_target = clampf(speed01, 0.0, 1.0) + (0.25 if boost else 0.0)
	if _target > 0.0 and not _wind.playing:
		_wind.pitch_scale = 0.72
		_wind.play()
		set_process(true)

func _process(dt: float) -> void:
	_flow = lerpf(_flow, _target, 1.0 - exp(-7.0 * minf(dt, 0.05)))
	_wind.pitch_scale = 0.72 + _flow * 0.45
	_wind.volume_linear = volume * _flow * AIR_GAIN
	if _target == 0.0 and _flow < 0.0005:
		_flow = 0.0
		_wind.volume_linear = 0.0
		_wind.stop()
		set_process(false)

func set_paused(value: bool) -> void:
	_paused = value
	for voice in _voices:
		voice.stream_paused = value
	if _wind:
		_wind.stream_paused = value
		set_process(not value and _wind.playing)

func stop() -> void:
	_flow = 0.0
	_target = 0.0
	for voice in _voices:
		voice.stop()
	if _wind:
		_wind.volume_linear = 0.0
		_wind.stop()
	set_paused(false)

func _exit_tree() -> void:
	stop()

# Синтез только при открытии. На кадрах меняем лишь высоту и громкость шума.
static func _chime(notes: Array, finale: bool) -> AudioStreamWAV:
	var length := roundi(RATE * (0.32 if finale else 0.20))
	var gap := roundi(RATE * (0.14 if finale else 0.09))
	var samples := PackedFloat32Array()
	samples.resize(length + (notes.size() - 1) * gap)
	for j in notes.size():
		var step := TAU * 392.0 * pow(2.0, float(notes[j]) / 12.0) / RATE
		for i in length:
			var t := float(i) / (length - 1)
			var env := smoothstep(0.0, 0.03, t) * (1.0 - t) * (1.0 - t)
			var phase := step * i
			samples[j * gap + i] += 0.14 * env * (sin(phase) + 0.18 * (1.0 - t) * sin(phase * 2.01))
	return _wav(samples)

# Короткий низкий акцент совпадает с выпуском игрового импульса.
static func _wave() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(roundi(RATE * 0.31))
	var phase := 0.0
	for i in samples.size():
		var t := float(i) / (samples.size() - 1)
		phase += TAU * (83.0 + 158.0 * exp(-7.0 * t)) / RATE
		var fade := smoothstep(0.0, 0.05, t) * (1.0 - t) * (1.0 - t)
		samples[i] = fade * (0.15 * sin(phase) + 0.05 * sin(phase * 1.51 + t))
	return _wav(samples)

static func _breeze() -> AudioStreamWAV:
	var random := RandomNumberGenerator.new()
	random.seed = 372
	var samples := PackedFloat32Array()
	var overlap := roundi(RATE * 0.10)
	var length := RATE * 2
	samples.resize(length + overlap)
	var mid := 0.0
	var low := 0.0
	var air := 0.0
	for i in samples.size():
		mid += (random.randf_range(-1.0, 1.0) - mid) * 0.39
		low += (mid - low) * 0.1
		air += (mid - low - air) * 0.34
		samples[i] = air
	# Сводим начало и хвост с одинаковой суммарной мощностью.
	for i in overlap:
		var angle := 0.5 * PI * i / (overlap - 1)
		samples[i] = cos(angle) * samples[length + i] + sin(angle) * samples[i]
	samples.resize(length)
	# Ровное число периодов на один оборот петли. Гул меняется вместе со скоростью.
	for i in length:
		var turn := TAU * i / length
		var phase := 190.0 * turn + 0.22 * sin(turn * 3.0)
		var motor := 0.136 * sin(phase) + 0.071 * sin(2.0 * phase + 0.12) + 0.025 * sin(563.0 * turn)
		samples[i] = 0.78 * samples[i] + motor
	var loop := _wav(samples)
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = length
	return loop

static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(2 * samples.size())
	for i in samples.size():
		bytes.encode_s16(i * 2, roundi(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = bytes
	return stream
