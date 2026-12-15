extends SceneTree

# Две независимые ветки SceneMultiplayer. Запуск только с пустым профилем.
const Game = preload("res://main.tscn")
const Net = preload("res://net.gd")
var worlds := 0

func _initialize() -> void:
	call_deferred("_run")

func _game(label: String):
	var branch := Node.new()
	branch.name = label
	root.add_child(branch)
	set_multiplayer(SceneMultiplayer.new(), branch.get_path())
	var game = Game.instantiate()
	branch.add_child(game)
	# Шагаем вручную. Сама сеть продолжает принимать пакеты.
	game.set_physics_process(false)
	game.set_process(false)
	return game

func _wait(test: Callable, retry := Callable()) -> bool:
	var limit := Time.get_ticks_msec() + 5000
	var frame := Engine.get_physics_frames()
	while not test.call():
		if Time.get_ticks_msec() > limit:
			return false
		# Как в игре, отправляем снимок раз за такт физики. Сама симуляция стоит.
		if retry.is_valid() and Engine.get_physics_frames() != frame:
			retry.call()
			frame = Engine.get_physics_frames()
		await process_frame
	return true

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var host = _game("Host")
	var guest = _game("Guest")
	var menu = guest.menu
	var hud = guest.view.hud
	var dialog = guest.join_dialog
	guest.net.world_ready.connect(func(_structures, _hard): worlds += 1)
	var highlands := host.menu._pages.newcamp.find_child("highlands", true, false) as Button
	highlands.button_pressed = true
	host.menu._create_campaign()
	host.campaign.fast_forward(10)
	host.campaign.war_tick(0.125, 0.125)
	host.menu.training_toggle.button_pressed = true
	menu.training_toggle.button_pressed = true
	host.menu.plan_launch.emit(false)
	assert(host.net.host_game(0, host.Roles.Seat.GUNNER))
	var port := (host.net.multiplayer.multiplayer_peer as ENetMultiplayerPeer).host.get_local_port()
	var world: String = host.net.world_info
	host.net.world_info = ""
	menu._create_campaign()
	menu.plan_launch.emit(false)
	var local = guest.campaign
	var slot: String = local.save_name()
	hud.toggle_menu()
	# Опечатка не должна превращаться в другой порт или завершать вылет.
	hud.port_edit.text = "777q7"
	hud._on_net_host()
	hud._on_net_join()
	assert(not dialog.visible and guest.net.is_solo() and guest.started)
	assert(hud.port_edit.has_focus() and hud.port_edit.text == "777q7")
	await process_frame
	assert(hud.net_status.text.contains("65535"))
	hud.port_edit.text = str(port)
	hud._on_net_join()
	assert(dialog.visible and guest.net.is_solo() and guest.started)
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	assert(not dialog.visible and guest.campaign == local and local.sortie_pending and hud.menu_open)
	# Ошибка записи оставляет в своём меню. Повтор не дублирует вылет.
	var tmp: String = guest.Campaign.SAVE_DIR + "/" + slot + ".json.tmp"
	assert(DirAccess.make_dir_absolute(tmp) == OK)
	var before: Dictionary = local.state.duplicate(true)
	var log_path: String = guest.Campaign.LOG_DIR + "/" + slot + ".log"
	var before_log := FileAccess.get_sha256(log_path) if FileAccess.file_exists(log_path) else ""
	hud._on_net_join()
	dialog.get_ok_button().pressed.emit()
	assert(dialog.visible and guest.started and guest.net.is_solo() and not menu.retry_save.visible)
	assert(local.state == before and local.sortie_pending)
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	assert(not dialog.visible and hud.menu_open and local.sortie_pending)
	assert((FileAccess.get_sha256(log_path) if FileAccess.file_exists(log_path) else "") == before_log)
	local.log_event("После отмены")
	hud._on_net_join()
	dialog.get_ok_button().pressed.emit()
	assert(dialog.visible and local.sortie_pending and local.state.sorties == 0)
	assert(DirAccess.remove_absolute(tmp) == OK)
	dialog.get_ok_button().pressed.emit()
	assert(not dialog.visible and not guest.started and menu._pages.coop.is_visible_in_tree())
	assert(guest.campaign == local and menu._join_btn.disabled and not local.has_unsaved_changes())
	var disk = guest.Campaign.new()
	assert(disk.load_save(slot) and disk.state.sorties == 1 and disk.state.ledger.size() == 1)
	assert(disk.log_text().count("После отмены") == 1 and not local.sortie_pending)
	assert(await _wait(func(): return host.net.state == Net.State.IN_GAME))
	for i in 3:
		await process_frame
	assert(not guest.started and guest.net.state == Net.State.CONNECTING)
	menu._coop_back.pressed.emit()
	assert(guest.net.is_solo() and not guest.started and guest.campaign == local)
	assert(await _wait(func(): return host.net.state == Net.State.HOSTING))
	# Из главного меню та же защита. Таймаут не уносит локальную кампанию.
	local.war_tick(1.0, 1.0)
	menu._join_btn.pressed.emit()
	assert(dialog.visible)
	dialog.get_ok_button().pressed.emit()
	assert(await _wait(func(): return host.net.state == Net.State.IN_GAME))
	guest.net._join_deadline = Time.get_ticks_msec()
	guest.net._process(0.0)
	assert(guest.campaign == local and menu._pages.coop.is_visible_in_tree() and not menu._join_btn.disabled)
	assert(await _wait(func(): return host.net.state == Net.State.HOSTING))
	guest.join_coop("", port)
	assert(not guest.started and guest.net.is_solo() and guest.campaign == local)
	host.net.world_info = world
	hud.ip_edit.text = "old"
	hud.port_edit.text = ""
	guest.join_coop("127.0.0.1", port)
	assert(await _wait(func(): return guest.started and not guest.net.campaign_view.is_empty()))
	assert(guest.campaign == null and guest.net.role == host.Roles.Seat.PILOT and worlds == 1)
	assert(not guest.sim.targets.authority and guest.sim.targets.seed_used == host.sim.targets.seed_used)
	# Положение гражданского рейса восстанавливается на стороне гостя из уже
	# переданных часов. Отдельная пересылка самолётов не нужна.
	assert(guest.net.campaign_view.war_clock == host.campaign.state.war_clock)
	assert(guest.net.campaign_view.player_faction == "highlands" and disk.state.player_faction == "coast")
	hud.toggle_menu()
	assert(hud.ip_edit.text == "127.0.0.1" and hud.port_edit.text == str(port))
	assert(not hud.ip_edit.editable and not hud.port_edit.editable and hud._host_btn.disabled)
	hud.toggle_map()
	guest._menu_ui_tick(0.3)
	assert(hud.strat_map.sides.visible and hud.strat_map.sides.player == "highlands")
	hud.toggle_log()
	guest._menu_ui_tick(0.3)
	assert(hud._log_sides.visible and hud._log_sides.player == "highlands")
	hud.toggle_log()
	hud.toggle_menu()
	var p := preload("res://training_route.gd").location(0, 0, 1, 0.5)
	for game in [host, guest]:
		game.view.set_seat(game.Roles.Seat.OBSERVER)
		game.view.obs_pos = p + Vector3.BACK * 42
		game.view.head = Vector2.ZERO
		game._process(0.016)
		assert(game.traffic.close_models[0].visible)
		game.view.set_seat(game.net.role)
	assert(guest.traffic.close_models[0].transform == host.traffic.close_models[0].transform)
	# Хост возвращается в планирование, затем стартует без переподключения.
	host._physics_process(1.0 / 60.0)
	assert(await _wait(func(): return not guest.net._buf.is_empty(), host.net._send_snapshot))
	assert(host.net._compact and host.net._waiting_snapshot.is_empty())
	# В очереди может быть ещё один снимок. Воспроизводим эту ситуацию
	# намеренно и ждём конкретного времени, а не фиксированного размера буфера.
	host.net._t += 1.0 / 120.0
	host.net._send_snapshot()
	# Передаём известный снимок без шага симуляции. Сверяем всё содержимое у гостя.
	host.net._t += 1.0 / 60.0
	var late: PackedFloat32Array = host.net._encode_snapshot()
	# Счётчики ENet включают служебный трафик всего соединения. Бюджет
	# проверяем у одного конкретного снимка, получение — на настоящей сети.
	var codec := Net.Snapshot.new()
	codec.reset(host.net._snapshots.world)
	var frame := codec.pack(late)
	assert(frame.size() == 1 and frame[0].size() * 4 < 1120)
	print("Снимок %d байт, после упаковки %d байт" % [late.size() * 4, frame[0].size() * 4])
	var received: int = guest.net._snapshots._latest
	var send_frame := func(): host.net._transmit(late)
	send_frame.call()
	var arrived := func() -> bool:
		return guest.net._buf.size() >= 2 and guest.net._buf.back().t == late[0]
	assert(await _wait(arrived, send_frame))
	assert(guest.net._snapshots._latest != received)
	var expected: Dictionary = host.net._decode_snapshot(late)
	var actual: Dictionary = guest.net._buf.back()
	for field in expected:
		assert(actual.has(field) and actual[field] == expected[field], "Различается поле %s" % field)
	assert(actual == expected)
	var previous := late.duplicate()
	previous[0] += 1.0
	var old_packets: Array = host.net._snapshots.pack(previous)
	assert(old_packets.size() == 1)
	host.campaign_return_to_planning()
	assert(host.menu.plan_open)
	host.menu.plan_launch.emit(false)
	assert(await _wait(func(): return worlds == 2 and not guest.net.campaign_view.is_empty()))
	guest.net._rpc_snapshot(late)
	# У прошлого вылета проверяется и номер, даже если часы в пакете впереди.
	guest.net._rpc_snapshot(old_packets[0])
	assert(guest.net._buf.is_empty() and guest.net._play_t < 0.0 and guest.started)
	# В F1 повторный хост не отключает гостя. Выход сразу обновляет меню и часы.
	var h = host.view.hud
	var speed := InputEventKey.new()
	speed.keycode = KEY_R
	speed.pressed = true
	host._unhandled_input(speed)
	h.toggle_menu()
	assert(h.time_k == 2.0 and h.port_edit.text == str(port) and not h.ip_edit.visible)
	assert(h._host_btn.disabled and h._join_btn.disabled and not h._leave_btn.disabled)
	h._on_net_host()
	assert(host.net.state == Net.State.IN_GAME)
	h._leave_btn.pressed.emit()
	assert(h.obs_btn.visible and not h._host_btn.disabled and h._leave_btn.disabled)
	assert(host.time_k == 1.0 and h.time_k == 1.0 and Engine.time_scale == 1.0)
	assert(not host.net._compact and host.net._snapshots.world == 0)
	assert(await _wait(func(): return guest.net.is_solo()))
	assert(not guest.started and guest.sim.targets.authority and menu._pages.coop.is_visible_in_tree())
	assert(not menu._join_btn.disabled and guest.net.campaign_view.is_empty() and not hud.menu_open)
	assert(guest.traffic.get_child_count() == 0)
	assert(guest.world._structs_root.get_child_count() == 0)
	assert(disk.load_save(slot) and disk.state.sorties == 1 and disk.state.war_clock == 1.0)
	host.to_menu()
	await create_timer(0.4).timeout
	print("LOBBY_OK")
	quit()
