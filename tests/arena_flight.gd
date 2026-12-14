extends SceneTree

const Flight = preload("res://arena/flight.gd")
const STEP := Flight.STEP

func _initialize() -> void:
	_movement()
	_boundary()
	_passes()
	_buttons()
	_players()
	_contacts()
	_points()
	_replay()
	_clock()
	print("ARENA_FLIGHT_OK")
	quit()

# Два участника в одинаковых условиях. Координаты заданы только для этих проверок.
func _pair(protected := false) -> Flight:
	var game := Flight.new()
	game.reset({"invulnerable": protected})
	game.guest = true
	for slot in game.active:
		var r := game.players[slot]
		r.position = Vector3(0, 225, 0)
		r.heading = 0.0
		r.recover = 0.0
	return game

func _movement() -> void:
	var game := _pair(true)
	var a := game.players[0]
	var b := game.players[4]
	game.guest_steer = Vector2.ONE
	game.guest_boost = true
	game.advance(1.0, Vector2(10, 10), true)
	assert(a.position == b.position and a.speed == Flight.MAX_SPEED and a.boost)
	assert(a.bank < 0.0 and a.pitch > 0.0 and a.heading > 0.0 and a.energy < 1.0)
	game.guest_steer = Vector2(INF, NAN)
	game.guest_brake = true
	game.advance(2.0, Vector2(NAN, INF), true, true)
	assert(a.position == b.position and a.speed == Flight.SLOW and not a.boost)
	assert(a.bank == 0.0 and a.pitch == 0.0 and a.energy == 1.0)

func _check_limits(r: Flight.Runner, pos: Vector3, heading: float) -> void:
	assert(r.position.is_finite() and r.energy >= 0.0 and r.energy <= 1.0)
	assert(r.position.y >= Flight.MIN_ALT and r.position.y <= Flight.MAX_ALT)
	assert(r.speed >= Flight.SLOW and r.speed <= Flight.MAX_SPEED)
	assert(r.position.distance_to(pos) <= Flight.MAX_SPEED * STEP + 0.0002)
	assert(absf(angle_difference(heading, r.heading)) < 1.58 * STEP + 0.0002)

func _boundary() -> void:
	var game := _pair(true)
	var r := game.players[0]
	r.position = Vector3(0, 340, Flight.TURN_LINE - 0.5)
	r.heading = PI
	r.speed = Flight.MAX_SPEED
	var turning := false
	for tick in 600:
		var pos := r.position
		var heading := r.heading
		game.advance(STEP, Vector2.UP, true)
		_check_limits(r, pos, heading)
		turning = turning or r.turning_back
		assert(r.returns == 0 and Vector2(r.position.x, r.position.z).length() <= Flight.FIELD)
	assert(turning and not r.turning_back and r.position.z < Flight.TURN_LINE)

# Оба летят прямо с удержанием кнопки, не помогают рулём при автоматическом развороте.
func _passes() -> void:
	var game := Flight.new()
	game.reset({})
	game.guest = true
	game.guest_action = true
	for i in 900:
		game.advance(0.1, Vector2.ZERO, false, false, true)
	assert(game.scores[0] > 0 and game.scores[0] == game.scores[1])
	assert(game.players[0].returns == game.players[0].losses and game.players[4].returns == game.players[4].losses)

func _buttons() -> void:
	var game := _pair(true)
	var a := game.players[0]
	var b := game.players[4]
	# Нажали между тактами и отпустили ещё до первого такта.
	game.guest_action = true
	game.advance(STEP / 2, Vector2.ZERO, false, false, true)
	game.guest_action = false
	game.advance(STEP / 2)
	assert(a.pulses == 1 and b.pulses == 1)
	# Короткое нажатие в конце паузы сохраняется. Слишком раннее истекает.
	game.advance(Flight.REST - 0.1)
	game.advance(STEP, Vector2.ZERO, false, false, true)
	game.advance(0.1 - STEP)
	assert(a.pulses == 2 and b.pulses == 1)
	game.advance(STEP, Vector2.ZERO, false, false, true)
	game.advance(Flight.REST - STEP)
	assert(a.pulses == 2 and a.cooldown == 0.0)
	# При удержании нет дополнительного импульса за кадр или за такт.
	game.guest_action = true
	game.advance(3 * Flight.REST, Vector2.ZERO, false, false, true)
	assert(a.pulses == 5 and b.pulses == 4)
	game.guest_steer = Vector2.ONE
	game.advance(STEP / 2)
	game.guest = false
	assert(b.buffered == 0.0 and not game.guest_action and game.guest_steer == Vector2.ZERO)

func _players() -> void:
	var game := _pair(true)
	var a := game.players[0]
	var b := game.players[4]
	# Одно общее правило действует только на места, занятые людьми.
	for human in [false, true, false]:
		game.guest = human
		for r in [a, b]:
			r.pulse = 0.5
			r.painted = 0
			r.recover = 0.0
		var hearts := b.hearts
		game.advance(STEP)
		assert(a.hearts == Flight.HEARTS and b.hearts == hearts - int(not human))
	game.spectator = true
	b.painted = 0
	game.advance(STEP)
	assert(a.hearts == Flight.HEARTS - 1 and not game.is_player(0))

func _contacts() -> void:
	var game := _pair()
	var a := game.players[0]
	var b := game.players[4]
	game.advance(2 * STEP, Vector2.ZERO, false, false, true)
	assert(b.hearts == Flight.HEARTS - 1 and b.recover == Flight.SPARE and a.touches == 1)
	# Проверяем по отдельности паузу после касания и одно касание за импульс.
	var marked := a.painted
	a.painted = 0
	game.advance(STEP)
	assert(a.touches == 1)
	a.painted = marked
	b.recover = 0.0
	game.advance(STEP)
	assert(a.touches == 1 and b.hearts == Flight.HEARTS - 1)

func _points() -> void:
	var game := _pair()
	var a := game.players[0]
	var b := game.players[4]
	a.hearts = 1
	b.hearts = 1
	game.guest_action = true
	game.advance(2 * STEP, Vector2.ZERO, false, false, true)
	game.guest_action = false
	assert(game.scores == PackedInt32Array([1, 1]) and not game.stopped)
	assert(a.points == 1 and a.losses == 1 and b.points == 1 and b.losses == 1)
	assert(a.restart == Flight.RESET_TIME and b.restart == Flight.RESET_TIME)
	game.advance(Flight.RESET_TIME)
	assert(a.restart == 0.0 and b.restart == 0.0 and a.hearts == Flight.HEARTS)
	game.advance(1.5)
	assert(a.recover == 0.0 and b.recover == 0.0)
	var stats := game.summary()
	game.reset({})
	assert(stats.scores == [1, 1] and game.scores == PackedInt32Array([0, 0]))

func _replay() -> void:
	var batch := Flight.new()
	var split := Flight.new()
	var rules := {"spectator": true, "fast": true, "size": 2, "rivals": 3, "round_seed": 146}
	batch.reset(rules)
	rules.invulnerable = true
	split.reset(rules)
	batch.advance(8.0)
	for tick in 960:
		var r := split.players[0]
		var pos := r.position
		var heading := r.heading
		split.advance(STEP, Vector2.ONE, true, false, true)
		_check_limits(r, pos, heading)
	assert(split.summary() == batch.summary())
	for slot in batch.active:
		assert(batch.players[slot].position == split.players[slot].position)

func _clock() -> void:
	var game := Flight.new()
	game.reset({})
	# Здесь проверяем только часы, чтобы не рассчитывать движение за двадцать минут.
	game.active.clear()
	game.scores[0] = 10000
	game.advance(1200.0)
	assert(game.elapsed == 1200.0 and not game.stopped)
	game.advance(STEP * 0.5)
	game.advance(INF)
	game.advance(NAN)
	game.advance(-1.0)
	game.stopped = true
	game.advance(5.0)
	assert(game.elapsed == 1200.0)
	game.stopped = false
	game.advance(STEP * 0.5)
	assert(game.elapsed == 144001 * STEP)
