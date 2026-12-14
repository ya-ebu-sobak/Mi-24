extends SceneTree

# Запуск через tools/check.sh в отдельном профиле.
const Route = preload("res://training_route.gd")
const Traffic = preload("res://training_traffic.gd")
const Terrain = preload("res://terrain.gd")

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	root.push_input(event)

func _check_routes() -> void:
	# Проверяем обе стороны каждого маршрута с шагом в 0,1 с.
	var lowest := INF
	for pilot in 2:
		var path: Array = Route.ROUTES[pilot]
		for leg in 3:
			var start: int = path[leg]
			var end: int = path[(leg + 1) % 3]
			var departure := (pilot + 1) * Route.STOP + leg * Route.PERIOD
			var prev := Route.pose(pilot, start, end, 0)
			assert(not Route.flight_at(pilot, departure - 0.01).flying)
			for k in 6001:
				var now := k / 10.0
				var pose := Route.pose(pilot, start, end, now / Route.FLIGHT)
				var p := pose.origin
				var flight := Route.flight_at(pilot, departure + now)
				assert(flight.flying == (k < 6000))
				assert(flight.position.distance_to(Vector2(p.x, p.z)) < 0.01)
				assert(pose.is_finite() and is_equal_approx(pose.basis.determinant(), 1.0))
				lowest = minf(lowest, p.y - maxf(0.0, Terrain.surface(p.x, p.z)))
				if k > 0:
					var step := p - prev.origin
					assert(step.length() > 2.4 and step.length() < 4.2)
					assert(step.normalized().dot(-pose.basis.x) > 0.999)
					assert(prev.basis.y.dot(pose.basis.y) > 0.998)
				prev = pose
	assert(lowest > 70.0)
	print("Проверено 36 006 положений, минимальная высота над рельефом %.1f м" % lowest)

func _check_traffic(game) -> void:
	var traffic: Traffic = game.traffic
	var camera: Camera3D = game.view.cam
	var before := camera.transform
	var center := Route.location(0, 0, 1, 0.5)
	camera.global_position = center + Vector3.BACK * 3500.0
	camera.look_at(center)
	traffic.update_live(600.0, camera)
	assert(traffic.get_child_count() == 0)
	camera.global_position = center + Vector3.BACK * 380.0
	traffic.update_live(600.0, camera)
	assert(traffic.far_models[0].visible and traffic.close_models[0] == null)
	var mesh := traffic.far_models[0].get_child(0) as MeshInstance3D
	assert(mesh.mesh.get_faces().size() <= 120 * 3)
	camera.global_position = center + Vector3.BACK * 22.0
	traffic.update_live(600.0, camera)
	var plane := traffic.close_models[0]
	assert(plane.visible and not traffic.far_models[0].visible)
	assert(plane.global_position.distance_to(center) < 0.01)
	var angle: float = plane.get_node("Propeller").rotation.x
	traffic.update_live(600.016, camera)
	assert(plane.global_position.distance_to(center) > 0.3)
	assert(plane.get_node("Propeller").rotation.x != angle)
	camera.global_position = center + Vector3.BACK * 255.0
	traffic.update_live(600.016, camera)
	assert(plane.visible)
	camera.global_position = center + Vector3.BACK * 320.0
	traffic.update_live(600.016, camera)
	assert(not plane.visible and traffic.far_models[0].visible)
	camera.rotate_y(PI)
	traffic.update_live(600.016, camera)
	assert(not traffic.far_models[0].visible)
	camera.rotate_y(PI)
	traffic.update_live(600.016, camera)
	assert(traffic.far_models[0].visible)
	traffic.update_live(900.0, camera)
	assert(not traffic.far_models[0].visible)
	assert(traffic.sync_time(600.0, 0.016) == 600.0)
	var t := traffic.sync_time(600.2, 0.016)
	assert(t > 600.0 and t < 600.2)
	assert(traffic.sync_time(600.2, 2.0) == 600.2)
	assert(traffic.sync_time(31536000.0, 0.016) == 31536000.0)
	assert(traffic.sync_time(300.0, 0.016) == 300.0)
	traffic.follow({}, camera, false, 0.016)
	assert(traffic.get_child_count() == 0)
	camera.transform = before

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var menu = game.menu
	menu._create_campaign()
	assert(not ResourceLoader.has_cached(Traffic.NEAR) and not ResourceLoader.has_cached(Traffic.FAR))
	_check_routes()
	_check_traffic(game)
	var home: Vector2i = game.world._stream_cell
	for step in 500:
		if game.world.has_view_ground():
			break
		game.world._process(0.0)
	assert(game.world.has_view_ground())
	menu.training_toggle.button_pressed = true
	for i in 4:
		TranslationServer.set_locale("ru" if i % 2 == 0 else "en")
		var seconds := [0.0, 720.0, 899.0, 31536000.0][i] as float
		game.campaign.state.war_clock = seconds
		menu.set_plan_data(game.campaign.state, "")
		var before: Dictionary = game.campaign.state.duplicate(true)
		var button: Button = menu.training._cards[i % 2].watch
		menu._ff_step()
		button.pressed.emit()
		var watch = game.watch
		assert(watch != null and not root.disable_3d and watch.camera.current)
		assert(menu.plan_open and menu.ff_mult == 1 and not menu.visible)
		assert(watch.seconds == Route.flight_at(i % 2, seconds).seconds)
		assert(not game.sim.targets.visible)
		assert(not OS.low_processor_usage_mode and not game.sim.can_process())
		_key(KEY_TAB)
		assert(watch._play.has_focus())
		_key(KEY_TAB)
		assert(watch._rate.has_focus())
		assert(game.world._chunks.has(home))
		var old: WeakRef = weakref(watch)
		_key(KEY_SPACE)
		assert(not watch.playing)
		watch._seek.value = 180.0
		_key(KEY_RIGHT)
		assert(watch.seconds == 190.0 and not watch.playing)
		_key(KEY_LEFT)
		assert(watch.seconds == 180.0)
		watch._cycle_rate()
		assert(watch._rate.text == "×4")
		var camera: Transform3D = watch.camera.global_transform
		watch._cycle_shot()
		assert(watch.camera.global_transform != camera)
		_key(KEY_H)
		assert(not watch._overlay.visible)
		_key(KEY_H)
		assert(watch._overlay.visible and watch._rate.has_focus())
		if i == 0:
			for step in 500:
				if not game.world.is_streaming():
					break
				game.world._process(0.0)
			watch._process(0.0)
			assert(not watch.is_processing() and OS.low_processor_usage_mode)
			var paused: float = watch.seconds
			_key(KEY_SPACE)
			assert(watch.is_processing() and not OS.low_processor_usage_mode)
			watch._process(0.1)
			assert(watch.seconds > paused)
			_key(KEY_SPACE)
			assert(not watch.playing)
		for frame in 3:
			await process_frame
		for panel in watch._overlay.get_children():
			assert(watch._overlay.get_global_rect().encloses(panel.get_global_rect()))
		# Четыре секунды при ×4 и 30 кадрах в секунду. Проверяем часы без подгрузки.
		watch.seconds = 596.0
		for frame in 30:
			watch._advance_time(1.0 / 30.0)
		assert(watch.seconds == 600.0)
		watch._scrub(watch.seconds)
		assert(not watch.playing and watch._stamp.text == "10:00")
		_key(KEY_SPACE)
		assert(watch.seconds == 0.0 and watch.playing)
		assert(game.campaign.state == before)
		_key(KEY_ESCAPE)
		assert(game.watch == null and menu.visible and menu.plan_open)
		assert(not OS.low_processor_usage_mode and game.sim.can_process() and button.has_focus())
		assert(game.world._stream_cell == home and game.world.has_view_ground())
		assert(root.disable_3d and game.view.cam.current and game.sim.targets.visible)
		await process_frame
		await process_frame
		assert(old.get_ref() == null and game.campaign.state == before)
	# Обычный вылет и выход в меню после нескольких просмотров.
	game.campaign.state.war_clock = 600.0
	menu.set_plan_data(game.campaign.state, "")
	# Переносим камеру на другой край карты и сразу выходим, не дожидаясь
	# подгрузки. Между Esc и вылетом нет ни одного кадра.
	menu.training._cards[1].watch.pressed.emit()
	assert(game.watch != null and game.world._stream_cell != home)
	_key(KEY_ESCAPE)
	menu.plan_launch.emit(false)
	assert(game.watch == null and game.view.cam.current and game.world.has_view_ground())
	game.set_physics_process(false)
	game.view.set_seat(game.Roles.Seat.OBSERVER)
	game.view.obs_pos = Route.location(0, 0, 1, 0.5) + Vector3.BACK * 25.0
	game.view.head = Vector2.ZERO
	game._process(0.016)
	assert(game.traffic.close_models[0].visible)
	game.to_menu()
	assert(game.traffic.get_child_count() == 0)
	game._on_mode_selected(menu.Mode.BATTLE, false, "")
	game._process(0.016)
	assert(game.traffic.get_child_count() == 0)
	game.to_menu()
	await create_timer(0.2).timeout
	game.queue_free()
	await process_frame
	await process_frame
	print("TRAFFIC_OK")
	quit()
