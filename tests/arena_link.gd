extends SceneTree

# Только два локальных участника. Не используем общий MultiplayerAPI главной сцены.
const Link = preload("res://arena/link.gd")
const LOOPBACK := "127.0.0.1"
var host := Link.new()
var guest := Link.new()

func _initialize() -> void:
	call_deferred("_run")

func _wait(check: Callable, live := Callable()) -> bool:
	for frame in 220:
		# Ненадёжный канал передаёт текущее состояние каждый такт отправки.
		if live.is_valid() and frame % 6 == 0 and live.call() != OK:
			return false
		if host.poll() != OK or guest.poll() != OK:
			return false
		if check.call():
			return true
		await process_frame
	return false

func _pair() -> bool:
	return host.connected and guest.connected and host.revision == guest.revision

func _value(x: float) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(4)
	data.encode_float(0, x)
	return data

func _run() -> void:
	var original := root.multiplayer.multiplayer_peer
	# Отменяем до получения параметров. Новая попытка начинает чистый сеанс.
	assert(host.host(0, {}, LOOPBACK) == OK)
	assert(guest.join(LOOPBACK, host.port) == OK)
	assert(not guest.connected and guest.settings.is_empty())
	guest.close()
	guest.close()
	assert(guest.mode == Link.Mode.OFF and guest.local_slot == -1 and guest.poll() == OK)
	assert(guest.join(LOOPBACK, host.port) == OK)
	assert(await _wait(_pair))
	guest.close()
	host.close()
	var rules := {"size": 3, "invulnerable": true, "label": "Вечер"}
	assert(host.host(0, rules, LOOPBACK) == OK)
	rules.size = 2
	assert(host.port > 0 and host.local_slot == 0 and not host.connected)
	assert(guest.join(LOOPBACK, host.port) == OK)
	assert(guest.send_controls(0, 0, true, false, false) == ERR_UNAVAILABLE)
	assert(await _wait(_pair))
	assert(host.peer_present and guest.peer_present)
	assert(guest.local_slot == 4 and guest.settings == host.settings)
	assert(guest.settings["size"] == 3 and guest.settings.invulnerable and guest.settings.is_read_only())
	assert(guest.configure({}) == ERR_UNAUTHORIZED)
	assert(host.configure({"invulnerable": 1}) == ERR_INVALID_PARAMETER and host.connected)
	assert(guest.send_controls(NAN, 0, true, true, true) == ERR_INVALID_PARAMETER)
	assert(guest.send_controls(0, INF, true, true, true) == ERR_INVALID_PARAMETER)
	assert(host.send_frame(PackedByteArray()) == ERR_INVALID_PARAMETER)
	var too_large := PackedByteArray()
	too_large.resize(Link.LIMIT + 1)
	assert(host.send_frame(too_large) == ERR_INVALID_PARAMETER)
	assert(guest.send_frame(_value(3.0)) == ERR_UNAVAILABLE)
	assert(host.send_controls(1, 0, false, false, false) == ERR_UNAVAILABLE)
	assert(root.multiplayer.multiplayer_peer == original)

	# Запасное место для повтора подключения не даёт второй игровой роли.
	var waiting := Link.new()
	assert(waiting.join(LOOPBACK, host.port) == OK)
	for frame in 80:
		assert(host.poll() == OK and guest.poll() == OK)
		if waiting.poll() == ERR_CONNECTION_ERROR:
			break
		await process_frame
	assert(waiting.mode == Link.Mode.OFF and _pair())

	# Гость передаёт только собственные оси и кнопки.
	assert(await _wait(func(): return host.has_input,
			func(): return guest.send_controls(-0.25, 0.75, true, false, true)))
	assert(host.steer == Vector2(-0.25, 0.75) and host.boost and not host.brake and host.action)
	assert(await _wait(func(): return host.brake,
			func(): return guest.send_controls(0.5, -5.0, false, true, false)))
	assert(host.steer == Vector2(0.5, -1.0) and not host.boost and not host.action)
	host._input_ms -= Link.INPUT_MS + 1
	assert(host.poll() == OK and host.connected and not host.has_input)
	assert(host.steer == Vector2.ZERO and not host.brake)

	# Буфер хранит два последних образца. Старый кадр не переживает смену правил.
	assert(await _wait(func(): return guest.latest_us > 0,
			func(): return host.send_frame(_value(1.25))))
	assert(guest.previous.is_empty() and guest.weight() == 1.0)
	assert(await _wait(func(): return guest.previous_us > 0,
			func(): return host.send_frame(_value(7.5))))
	assert(guest.previous.decode_float(0) == 1.25 and guest.latest.decode_float(0) == 7.5)
	assert(guest.previous_us < guest.latest_us and guest.weight() >= 0.0 and guest.weight() <= 1.0)
	guest._arrived_us -= Link.SAMPLE_GAP_US + 1
	assert(await _wait(func(): return guest.latest.decode_float(0) == 9.0,
			func(): return host.send_frame(_value(9.0))))
	assert(guest.previous.is_empty() and guest.weight() == 1.0)
	var revision := host.revision
	assert(host.send_frame(_value(99.0)) == OK)
	assert(guest.send_controls(1.0, 0.0, true, false, true) == OK)
	assert(host.configure({"size": 2}) == OK and not host.connected and host.peer_present)
	assert(await _wait(_pair))
	assert(host.revision > revision and not guest.settings.invulnerable)
	assert(guest.latest.is_empty() and guest.previous.is_empty() and not host.has_input)
	assert(host.configure({"size": 2}) == OK and host.connected)

	# Заменивший напарник получает действующие настройки.
	assert(host.configure({"invulnerable": true, "size": 4}) == OK)
	assert(await _wait(_pair))
	assert(await _wait(func(): return host.has_input,
			func(): return guest.send_controls(1, 1, true, true, true)))
	guest.close()
	assert(await _wait(func(): return not host.connected))
	assert(host.mode == Link.Mode.HOST and not host.peer_present and not host.has_input)
	assert(host.steer == Vector2.ZERO)
	assert(not host.boost and not host.brake and not host.action and host.settings.invulnerable)
	assert(guest.settings.is_empty() and guest.revision == 0)
	assert(guest.join(LOOPBACK, host.port) == OK)
	assert(await _wait(_pair))
	assert(guest.settings == host.settings and not host.has_input)
	assert(await _wait(func(): return guest.latest_us > 0,
			func(): return host.send_frame(_value(11.0))))
	assert(guest.latest.decode_float(0) == 11.0 and guest.previous.is_empty())

	# Закрытие хоста завершает присоединённый сеанс. Повтор без прежних настроек.
	host.close()
	for frame in 220:
		if guest.poll() == ERR_CONNECTION_ERROR:
			break
		await process_frame
	assert(guest.mode == Link.Mode.OFF and guest.settings.is_empty() and guest.latest.is_empty())
	assert(host.host(0, {}, LOOPBACK) == OK)
	assert(guest.join(LOOPBACK, host.port) == OK)
	assert(await _wait(_pair))
	assert(guest.settings == {"invulnerable": false} and guest.revision == 1)
	guest.close()
	host.close()
	# Без подтверждения возвращаемся к исходному состоянию. Не ждём реальный тайм-аут.
	assert(host.host(0, {}, LOOPBACK) == OK and guest.join(LOOPBACK, host.port) == OK)
	guest._deadline = 1
	assert(guest.poll() == ERR_TIMEOUT)
	assert(guest.mode == Link.Mode.OFF and guest.settings.is_empty())
	host.close()
	assert(root.multiplayer.multiplayer_peer == original)
	print("ARENA_LINK_OK")
	quit()
