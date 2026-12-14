extends RefCounted

# Отдельная пара на арене. Ведущий начинает сразу, место гостя временно занимает бот.
const Flight = preload("res://arena/flight.gd")
const Frame = preload("res://arena/frame.gd")
const Link = preload("res://arena/link.gd")
const FRAME_TIME := 1.0 / 20.0
const END_MS := 2000
enum State { IDLE, WAITING, JOINING, PLAYING, LOST, FAILED, FINISHING, ENDED }

var state := State.IDLE
var seat := -1
var ready := false
var settings := {}
var countdown := 0.0
var paused := false
var delivered := false
var last_error: Error = OK
var active: bool:
	get: return _link.mode != Link.Mode.OFF
var port: int:
	get: return _link.port
var finished: bool:
	get: return state == State.FINISHING or state == State.ENDED

var _game: Flight
var _link := Link.new()
var _frames := Frame.new()
var _send_in := 0.0
var _deadline := 0

func _init(game: Flight) -> void:
	_game = game

func host(requested_port: int, options: Dictionary, bind_ip := "127.0.0.1") -> Error:
	if active:
		return ERR_ALREADY_IN_USE
	close()
	seat = 0
	if not Frame.roster(options) or options.get("spectator", false):
		return _fail(ERR_INVALID_PARAMETER)
	var rules := options.duplicate()
	rules.merge({"blue": 0, "amber": 1})
	var error := _link.host(requested_port, rules, bind_ip)
	if error != OK:
		return _fail(error)
	settings = _link.settings
	_game.reset(settings)
	countdown = 3.0
	state = State.WAITING
	ready = true
	return OK

func join(address: String, remote_port: int) -> Error:
	if active:
		return ERR_ALREADY_IN_USE
	close()
	seat = 4
	var error := _link.join(address, remote_port)
	if error != OK:
		return _fail(error)
	state = State.JOINING
	_deadline = Time.get_ticks_msec() + Link.WAIT_MS
	return OK

# Лодка и винты движутся с той же плавностью, что и участники.
func display_time() -> float:
	return _frames.shown_time if seat == 4 and ready else _game.elapsed

func set_paused(value: bool) -> Error:
	if seat != 0 or not active or finished:
		return ERR_UNAUTHORIZED
	if paused != value:
		paused = value
		_send_in = 0.0
	return OK

# Продолжаем опрос при паузе и показе итогов. Само меню вызывает step(delta) без кнопок.
func step(delta: float, steer := Vector2.ZERO, boost := false, brake := false, action := false) -> Error:
	if not active:
		return OK
	var error := _link.poll()
	if finished:
		if _link.receipt_received:
			delivered = true
		if delivered or not _link.connected or Time.get_ticks_msec() >= _deadline:
			if seat == 0 and not delivered:
				last_error = ERR_TIMEOUT if _link.connected else ERR_CONNECTION_ERROR
			_end()
		return OK
	if error != OK and not (seat == 0 and error == ERR_TIMEOUT):
		return _fail(error)
	if seat == 4:
		return _receive(steer, boost, brake, action)
	var dt := clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
	_game.guest = _link.connected
	if _game.guest:
		state = State.PLAYING
		_game.guest_steer = _link.steer
		_game.guest_boost = _link.boost
		_game.guest_brake = _link.brake
		_game.guest_action = _link.action or _link.tapped
		if not _link.has_input:
			_game.players[4].buffered = 0.0
	elif state == State.PLAYING:
		state = State.LOST
	if not paused:
		if countdown > 0.0:
			var before := ceili(countdown)
			countdown = maxf(0.0, countdown - dt)
			if absf(countdown - roundf(countdown)) < 1e-7:
				countdown = roundf(countdown)
			if before != ceili(countdown):
				_send_in = 0.0
		else:
			_game.advance(dt, steer, boost, brake, action)
	if not _game.guest:
		_send_in = 0.0
		return OK
	if _send_in > 0.0:
		_send_in -= dt
		if _send_in > 1e-10:
			return OK
	_send_in = maxf(0.0, _send_in + FRAME_TIME)
	return _frames.send(_link, _game, countdown, paused)

func _receive(steer: Vector2, boost: bool, brake: bool, action: bool) -> Error:
	if not ready and Time.get_ticks_msec() >= _deadline:
		return _fail(ERR_TIMEOUT)
	if not _link.connected:
		return OK
	if settings != _link.settings:
		if not Frame.roster(_link.settings) or _link.settings.get("spectator", false):
			return _fail(ERR_INVALID_DATA)
		settings = _link.settings
		ready = false
		state = State.JOINING
		_deadline = Time.get_ticks_msec() + Link.WAIT_MS
	if not _link.result_received:
		if not steer.is_finite():
			steer = Vector2.ZERO
		var error := _link.send_controls(steer.x, steer.y, boost, brake, action)
		if error != OK:
			return error
	if not _frames.apply(_link, _game):
		return _fail(ERR_INVALID_DATA) if _link.result_received else OK
	ready = true
	paused = _frames.paused
	countdown = _frames.countdown
	state = State.PLAYING
	if _link.result_received:
		state = State.FINISHING
		_deadline = Time.get_ticks_msec() + END_MS
		last_error = _link.confirm_result()
	return last_error

# Итоги уходят надёжным каналом. Ждём подтверждение без блокировки кадров.
func finish() -> Error:
	if seat != 0 or not active or finished:
		return ERR_UNAUTHORIZED
	_game.stopped = true
	paused = false
	countdown = 0.0
	state = State.FINISHING
	_deadline = Time.get_ticks_msec() + END_MS
	if _link.connected:
		last_error = _frames.send(_link, _game, 0.0, false, true)
		if last_error == OK:
			return OK
	_end()
	return last_error

func _end() -> void:
	_link.close()
	state = State.ENDED

func _fail(error: Error) -> Error:
	state = State.LOST if ready else State.FAILED
	last_error = error
	ready = false
	settings = {}
	paused = false
	countdown = 0.0
	_game.stopped = true
	_game.guest = false
	_link.close()
	return error

func close() -> void:
	_link.close()
	if seat != -1:
		_game.stopped = true
		_game.guest = false
	state = State.IDLE
	seat = -1
	ready = false
	settings = {}
	paused = false
	countdown = 0.0
	delivered = false
	last_error = OK
	_send_in = 0.0
