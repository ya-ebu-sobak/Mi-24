extends SceneTree

# В CI проверяем переходы. Для замера кадров запусти с графикой и -- --draws.
var game

func _initialize() -> void:
	call_deferred("_run")

func _expect(idle: bool) -> void:
	assert(OS.low_processor_usage_mode == idle)
	assert(game.sim.can_process() != idle)
	assert(game.can_process() and game.menu.can_process())
	assert(game.world.can_process() and game.net.can_process())

func _redraw() -> void:
	while not game.world._chunk_queue.is_empty():
		await process_frame
	for frame in 12:
		await process_frame
	var begin := Engine.get_frames_drawn()
	for frame in 60:
		await process_frame
	var still := Engine.get_frames_drawn() - begin
	var focus := root.gui_get_focus_owner()
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	root.push_input(key, true)
	key.pressed = false
	root.push_input(key, true)
	for frame in 3:
		await process_frame
	var changed := Engine.get_frames_drawn() - begin - still
	print("Отрисовок за 60 кадров покоя %d, при смене фокуса %d" % [still, changed])
	assert(still < 5 and changed >= 1 and focus != root.gui_get_focus_owner())

func _background(delay: int) -> void:
	# Рельеф догружается без замедления даже после Alt+Tab.
	assert(game.world.is_streaming())
	assert(OS.low_processor_usage_mode_sleep_usec == delay)
	while game.world.is_streaming():
		await process_frame
	assert(OS.low_processor_usage_mode_sleep_usec == maxi(delay, 33333))
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert(OS.low_processor_usage_mode_sleep_usec == delay)
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert(OS.low_processor_usage_mode_sleep_usec == maxi(delay, 33333))
	game.menu._show("coop")
	assert(OS.low_processor_usage_mode_sleep_usec == delay)
	game.menu.show_main()
	assert(OS.low_processor_usage_mode_sleep_usec == maxi(delay, 33333))
	game.menu.showroom.show()
	assert(OS.low_processor_usage_mode_sleep_usec == delay)
	game.menu.showroom.close()
	game.menu.show_main()
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	assert(OS.low_processor_usage_mode_sleep_usec == delay)

func _run() -> void:
	root.size = Vector2i(1280, 720)
	var before := OS.low_processor_usage_mode
	var delay := OS.low_processor_usage_mode_sleep_usec
	OS.low_processor_usage_mode = false
	game = load("res://main.tscn").instantiate()
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	root.add_child(game)
	var menu = game.menu
	_expect(true)
	await _background(delay)
	if OS.get_cmdline_user_args().has("--draws"):
		await _redraw()
	for page in ["ctr", "graphics", "camp", "newcamp", "log", "map"]:
		menu._show(page)
		_expect(true)
	menu._show("plan")
	_expect(false)
	menu._show("coop")
	_expect(true)
	# Локальный порт не отвечает. Проверяем ожидание, отмену и тайм-аут без внешней сети.
	var sink := PacketPeerUDP.new()
	assert(sink.bind(0, "127.0.0.1") == OK)
	menu._join_ip.text = "127.0.0.1"
	menu._join_port.text = str(sink.get_local_port())
	for cancel in [true, false]:
		menu._join_btn.pressed.emit()
		_expect(true)
		assert(game.net.is_client() and game.net.is_processing() and menu._coop_back.has_focus())
		if cancel:
			menu._back()
		else:
			game.net._join_deadline = Time.get_ticks_msec()
			await process_frame
			await process_frame
		_expect(true)
		assert(game.net.is_solo() and menu._join_btn.has_focus())
	sink.close()
	menu._back()
	_expect(true)
	game.join_dialog.popup_centered()
	_expect(false)
	await process_frame
	game.join_dialog.get_cancel_button().pressed.emit()
	await process_frame
	await process_frame
	_expect(true)
	menu.showroom.show()
	_expect(true)
	menu.showroom.close()
	_expect(true)
	menu._balkans_button.pressed.emit()
	assert(not OS.low_processor_usage_mode and not game.sim.can_process())
	menu.balkans.close()
	_expect(true)
	game._begin(false)
	_expect(false)
	game._planning_ui(true)
	menu._show("plan")
	_expect(false)
	game._planning_ui(false)
	_expect(false)
	game.to_menu()
	_expect(true)
	menu.hide()
	_expect(false)
	# Возвращаем прежние значения, даже если они не стандартные.
	OS.low_processor_usage_mode = true
	OS.low_processor_usage_mode_sleep_usec = 47000
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	game.sim.process_mode = Node.PROCESS_MODE_ALWAYS
	menu.show()
	assert(game.sim.process_mode == Node.PROCESS_MODE_DISABLED)
	assert(OS.low_processor_usage_mode_sleep_usec == 47000)
	menu.hide()
	assert(OS.low_processor_usage_mode and game.sim.process_mode == Node.PROCESS_MODE_ALWAYS)
	assert(OS.low_processor_usage_mode_sleep_usec == 47000)
	OS.low_processor_usage_mode_sleep_usec = delay
	OS.low_processor_usage_mode = false
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	game.sim.process_mode = Node.PROCESS_MODE_INHERIT
	menu.show()
	_expect(true)
	# После двух запусков и остановок звуковой поток ещё освобождает буферы.
	await create_timer(0.3).timeout
	game.free()
	assert(not OS.low_processor_usage_mode and OS.low_processor_usage_mode_sleep_usec == delay)
	OS.low_processor_usage_mode = before
	await process_frame
	await process_frame
	print("IDLE_OK")
	quit()
