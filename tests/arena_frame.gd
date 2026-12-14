extends SceneTree

const Flight = preload("res://arena/flight.gd")
const Frame = preload("res://arena/frame.gd")
const Link = preload("res://arena/link.gd")

# Заданная доля интервала между кадрами, независимо от скорости машины на проверке.
class SampleLink extends Link:
	var fraction := 0.5

	func weight() -> float:
		return fraction

var host := Link.new()
var guest := SampleLink.new()
var game := Flight.new()
var view := Flight.new()
var writer := Frame.new()
var reader := Frame.new()

func _initialize() -> void:
	call_deferred("_run")

func _ready_pair() -> bool:
	for frame in 220:
		if host.poll() != OK or guest.poll() != OK:
			return false
		if host.connected and guest.connected and host.revision == guest.revision:
			game.reset(host.settings)
			game.guest = true
			return true
		await process_frame
	return false

func _publish(seconds := 0.0, frozen := false) -> bool:
	var original := guest.latest_us
	for frame in 220:
		if frame % 6 == 0 and writer.send(host, game, seconds, frozen) != OK:
			return false
		if host.poll() != OK or guest.poll() != OK:
			return false
		if guest.latest_us > original:
			return true
		await process_frame
	return false

func _run() -> void:
	var options := {"size": 4, "rivals": 4, "fast": true, "invulnerable": true, "round_seed": 991}
	assert(host.host(0, options, "127.0.0.1") == OK)
	assert(guest.join("127.0.0.1", host.port) == OK and await _ready_pair())
	assert(not reader.apply(guest, view) and not reader.apply(host, game))
	assert(writer.send(guest, game) == ERR_UNAVAILABLE)
	game.elapsed = 60.0 + 1.0 / 120.0
	game.scores = PackedInt32Array([51, 29])
	for slot in game.active:
		var r := game.players[slot]
		r.points = 11 + slot
		r.losses = 4 + slot
		r.pulses = 20 + slot
		r.touches = 12 + slot
		r.returns = 7 + slot
		r.streak = 1 + slot
		r.best = 2 + slot
		r.turning_back = (slot % 2 == 1)
	var runner := game.players[4]
	runner.boost = true
	runner.bank = -0.25
	runner.pitch = 0.125
	runner.speed = Flight.MAX_SPEED
	runner.energy = 0.75
	runner.hearts = 1
	runner.cooldown = Flight.REST
	runner.pulse = Flight.FLASH
	runner.hit = 0.33
	game.players[6].resting = true
	game.players[7].restart = Flight.RESET_TIME
	assert(await _publish(1.25, true))
	assert(guest.latest.size() == 696 and reader.apply(guest, view))
	assert(view.summary() == game.summary() and view.guest and view.invulnerable and view.fast)
	assert(reader.paused and reader.countdown == 1.25 and not view.stopped)
	for slot in game.active:
		var a := game.players[slot]
		var b := view.players[slot]
		assert(a.position == b.position and is_equal_approx(a.heading, b.heading))
		assert(a.pitch == b.pitch and a.bank == b.bank and a.speed == b.speed and a.energy == b.energy)
		assert(a.hearts == b.hearts and a.recover == b.recover and a.restart == b.restart)
		assert(is_equal_approx(a.cooldown, b.cooldown) and is_equal_approx(a.pulse, b.pulse))
		assert(a.streak == b.streak and is_equal_approx(a.hit, b.hit))
		assert(a.boost == b.boost and a.resting == b.resting and a.turning_back == b.turning_back)
	_validate()
	# После смены состава ни один старый кадр не попадает в новую партию.
	assert(host.configure({"size": 1, "rivals": 2}) == OK and await _ready_pair())
	assert(not reader.apply(guest, view) and not reader.paused and reader.countdown == 0.0)
	runner = game.players[4]
	runner.heading = PI - 0.1
	runner.position = Vector3(0, 200, 0)
	runner.pulses = 1
	runner.pulse = 0.60
	runner.cooldown = 1.49
	assert(await _publish() and reader.apply(guest, view))
	assert(view.active == PackedInt32Array([0, 4, 5]) and not view.fast and not view.invulnerable)
	assert(guest.latest.size() == 276 and guest.previous.is_empty())
	var first := guest.latest
	game.elapsed = 0.1
	runner.position = Vector3(10, 202, 4)
	runner.heading = -PI + 0.1
	runner.points = 1
	runner.energy = 0.8
	runner.pulse = 0.50
	runner.cooldown = 1.39
	assert(await _publish())
	guest.previous = first
	assert(reader.apply(guest, view))
	var copy := view.players[4]
	assert(copy.position == Vector3(5, 201, 2) and is_equal_approx(absf(copy.heading), PI))
	assert(copy.points == 1 and view.elapsed == 0.1)
	assert(is_equal_approx(copy.energy, 0.90) and is_equal_approx(copy.pulse, 0.55))
	assert(is_equal_approx(copy.cooldown, 1.44))
	var radius := copy.radius()
	for part in [0.65, 0.8, 0.95]:
		guest.fraction = part
		assert(reader.apply(guest, view) and copy.radius() > radius and copy.radius() < runner.radius())
		radius = copy.radius()
	guest.fraction = 0.5
	assert(reader.apply(guest, view, false) and copy.position == runner.position)
	# Начало новой вспышки не смешивается с предыдущей.
	game.elapsed = 0.15
	runner.pulses += 1
	runner.pulse = Flight.FLASH
	runner.cooldown = Flight.REST
	assert(await _publish() and reader.apply(guest, view))
	assert(is_equal_approx(copy.pulse, Flight.FLASH) and is_equal_approx(copy.cooldown, Flight.REST))
	# Пауза, отсчёт, возврат и конец игры отключают сглаживание.
	game.elapsed = 0.2
	runner.position.x = 15
	assert(await _publish(0, true) and reader.apply(guest, view) and reader.paused)
	assert(copy.position.x == 15)
	runner.position.x = 20
	assert(await _publish(2.5) and reader.apply(guest, view) and not reader.paused)
	assert(copy.position.x == 20 and reader.countdown == 2.5)
	runner.position.x = 25
	assert(await _publish() and reader.apply(guest, view) and copy.position.x == 25)
	runner.returns += 1
	runner.position.x = 30
	game.elapsed = 0.3
	assert(await _publish() and reader.apply(guest, view) and copy.position.x == 30)
	game.stopped = true
	assert(await _publish() and reader.apply(guest, view) and view.stopped)
	assert(view.summary() == game.summary())
	guest.close()
	host.close()
	assert(not reader.apply(guest, view))
	print("ARENA_FRAME_OK")
	quit()

func _validate() -> void:
	# Проверяем конечность чисел, длину, состав и неделимость обновлений.
	var good := guest.latest
	var before := view.summary()
	var broken := good.duplicate()
	broken[0] = 0
	var invalid := [good.slice(0, -1), broken]
	broken = good.duplicate()
	broken[2] = 17
	invalid.append(broken)
	broken = good.duplicate()
	broken.encode_double(8, INF)
	invalid.append(broken)
	broken = good.duplicate()
	broken.encode_float(Frame.HEADER + 4, NAN)
	invalid.append(broken)
	broken = good.duplicate()
	broken.encode_s32(16, 999)
	broken.encode_s32(broken.size() - 4, -1)
	invalid.append(broken)
	for sample in invalid:
		guest.latest = sample
		assert(not reader.apply(guest, view) and view.summary() == before)
	guest.latest = good
	assert(writer.send(host, game, NAN) == ERR_INVALID_PARAMETER)
	assert(writer.send(host, game, -1.0) == ERR_INVALID_PARAMETER)
	game.invulnerable = false
	assert(writer.send(host, game) == ERR_INVALID_PARAMETER)
	game.invulnerable = true
