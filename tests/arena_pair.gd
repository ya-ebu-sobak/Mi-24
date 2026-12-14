extends SceneTree

# Два обычных экрана арены, соединённые через петлевой адрес.
const Arena = preload("res://arena/arena.gd")
const Room = preload("res://arena/room.gd")
const HERE := "127.0.0.1"
var host := Arena.new()
var guest := Arena.new()

func _initialize() -> void:
	call_deferred("_run")

func _key(screen: Arena, code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	screen.input.feed(event)

func _advance(after: Callable) -> bool:
	for i in 200:
		if after.call():
			return true
		await process_frame
	return false

func _join() -> void:
	guest.panel.network.pressed.emit()
	var room := guest.panel.room
	room.role.select(1)
	room.role.item_selected.emit(1)
	assert(room.remote.visible and not room.local.visible)
	room.port.text = str(host.net.port)
	room.remote.text = HERE
	room.confirm.pressed.emit()
	assert(room.pending and room.cancel.has_focus())

func _run() -> void:
	var original := root.multiplayer.multiplayer_peer
	var scale := Engine.time_scale
	for address in [HERE, "10.10.2.3", "172.16.42.1", "192.168.5.6", "172.31.0.40", "169.254.8.8"]:
		assert(Room.local_address(address))
	for address in ["", "0.0.0.0", "192.168.a.6", "172.15.5.6", "172.32.8.1", "10.0.0.256", "10.1.2", "192.0.2.1", "10.2.03.4"]:
		assert(not Room.local_address(address))
	root.add_child(host)
	root.add_child(guest)
	await process_frame
	var link := host.panel.room
	host.panel.blue.select(3)
	host.panel.amber.select(0)
	host.panel.rivals.select(2)
	host.panel.invulnerable.button_pressed = true
	host.panel.network.pressed.emit()
	assert(link.visible and link.role.has_focus() and link.local.get_item_text(0) == HERE)
	for value in ["0", "80", "abc", "65536"]:
		link.port.text = value
		link.confirm.pressed.emit()
		assert(not host.net.active and link.port.has_focus())
	host._back()
	assert(host.panel.network.has_focus() and not link.visible)
	host.panel.network.pressed.emit()
	# Свободный порт подбирает ОС. В самой форме игрок указывает номер.
	link.requested.emit(true, HERE, 0)
	assert(host.net.active and host._seat == 0 and host._count == 3.0)
	for i in 40:
		host._process(0.1)
	assert(host.game.elapsed == 1.0 and not host.game.guest)
	host._back()
	var then := host.game.elapsed
	_join()
	guest._back()
	assert(not guest.net.active and not guest.panel.room.pending and guest.panel.room.confirm.has_focus())
	guest._back()
	_join()
	assert(await _advance(func(): return guest.mode == Arena.Mode.FLYING and guest.net.paused))
	assert(guest.game.elapsed == then and guest._seat == 4 and guest.hud.watching == 4)
	assert(guest.hud.host_pause and guest.game.guest and guest.game.invulnerable)
	assert(guest.game.active == host.game.active and guest.settings == host.settings)
	assert(guest.stage._blue == 3 and guest.stage._amber == 0 and not guest.panel.invulnerable.button_pressed)
	assert(guest.net.set_paused(false) == ERR_UNAUTHORIZED)
	host._back()
	assert(await _advance(func(): return not guest.net.paused and guest.game.elapsed > then))
	_key(guest, KEY_A, true)
	_key(guest, KEY_SPACE, true)
	assert(await _advance(func(): return host.game.players[4].bank > 0.0 and host.game.players[4].pulses > 0))
	guest._back()
	then = host.game.elapsed
	assert(await _advance(func(): return not host.game.guest_action and host.game.elapsed > then))
	assert(guest.mode == Arena.Mode.PAUSED and not host.net.paused)
	guest.panel.leave.pressed.emit()
	assert(guest.mode == Arena.Mode.RESULTS and not guest.panel.again.visible and not guest.net.active)
	assert(await _advance(func(): return not host.game.guest))
	assert(host.net.active and not host.game.stopped and host.game.elapsed > then)
	guest._back()
	assert(guest.panel.setup.visible)
	_join()
	assert(await _advance(func(): return guest.mode == Arena.Mode.FLYING and host.game.guest))
	assert(guest.game.invulnerable and guest.settings == host.settings)
	host._back()
	host.panel.leave.pressed.emit()
	assert(host.panel.change.disabled)
	host._back()
	assert(host.mode == Arena.Mode.RESULTS and host.net.active)
	assert(await _advance(func(): return not host.net.active and not guest.net.active))
	assert(host.net.delivered and guest.mode == Arena.Mode.RESULTS and host.mode == Arena.Mode.RESULTS)
	assert(guest.game.summary() == host.game.summary())
	assert(not guest.panel.change.disabled and not host.panel.change.disabled)
	assert(not guest.panel.again.visible and not host.panel.again.visible)
	host._back()
	host.panel.play.pressed.emit()
	assert(not host.net.active and host.hud.status == "" and not host.game.guest)
	guest._back()
	guest.panel.spectator.pressed.emit()
	assert(guest.game.spectator and not guest.game.invulnerable and guest.hud.status == "")
	host.close()
	guest.close()
	await create_timer(0.25).timeout
	assert(root.multiplayer.multiplayer_peer == original and Engine.time_scale == scale)
	print("ARENA_PAIR_OK")
	quit()
