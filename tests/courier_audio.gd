extends SceneTree

const Drive = preload("res://courier/drive_audio.gd")
const DT := 1.0 / 60.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var volume := AudioServer.get_bus_volume_db(0)
	var muted := AudioServer.is_bus_mute(0)
	var audio := Drive.new()
	root.add_child(audio)
	var channels := [audio._motor, audio._grain, audio._tyres]
	for player: AudioStreamPlayer in channels:
		assert(player.bus == &"Master" and not player.playing)
		_check_loop(player.stream)
	audio.drive(0, 0, 10, true, 1, DT)
	var idle := audio._motor.pitch_scale
	assert(audio._motor.playing and audio._tyres.volume_linear == 0.0)
	var pitch := idle
	for i in 90:
		audio.drive(0, minf(16, i * 0.25), 10, true, 1, DT)
		assert(absf(audio._motor.pitch_scale - pitch) < 0.04)
		pitch = audio._motor.pitch_scale
	assert(pitch > idle and audio._tyres.volume_linear > 0.1)
	var near := audio._motor.volume_linear
	for i in 90:
		audio.drive(0, 16, 55, true, 1, DT)
	assert(audio._motor.volume_linear < near * 0.20)
	for kind in 3:
		for rate in [1, 4, 12]:
			for i in 35:
				audio.drive(kind, 21 if i < 15 else 0, 10, true, rate, DT)
				for player: AudioStreamPlayer in channels:
					assert(player.pitch_scale > 0.65 and player.pitch_scale < 1.9)
					assert(player.volume_linear >= 0.0 and player.volume_linear < 0.17)
			await process_frame
	# Одного вызова для перемотки и паузы достаточно даже без дальнейших кадров окна.
	for playing in [true, false]:
		audio.drive(1, 14, 10, true, 4, DT)
		audio.drive(1, 7, 10, playing, 4, 0.0)
		await create_timer(0.3).timeout
		assert(not audio.is_processing())
		for player: AudioStreamPlayer in channels:
			assert(not player.playing and player.volume_linear == 0.0)
	audio.drive(2, 8, 20, true, 1, DT)
	audio.stop()
	assert(not audio._motor.playing)
	audio.drive(2, 8, 20, true, 1, DT)
	audio.queue_free()
	await create_timer(0.25).timeout
	assert(not is_instance_valid(audio))
	assert(AudioServer.get_bus_volume_db(0) == volume and AudioServer.is_bus_mute(0) == muted)
	print("COURIER_AUDIO_OK")
	quit()

func _check_loop(wave: AudioStreamWAV) -> void:
	assert(wave.format == AudioStreamWAV.FORMAT_16_BITS and not wave.stereo)
	assert(wave.loop_mode == AudioStreamWAV.LOOP_FORWARD and wave.loop_begin == 0)
	var pcm := wave.data
	var end := wave.loop_end * 2
	assert(end > 0 and pcm.slice(end) == pcm.slice(0, 32))
	var power := 0.0
	var step := 0
	var previous := pcm.decode_s16(0)
	for i in range(0, end, 2):
		var v := pcm.decode_s16(i)
		assert(absi(v) < 24576)
		power += v * v
		step = maxi(step, absi(previous - v))
		previous = v
	var rms := sqrt(power / wave.loop_end) / 32768.0
	assert(rms > 0.08 and rms < 0.22)
	assert(absi(previous - pcm.decode_s16(0)) < step)
