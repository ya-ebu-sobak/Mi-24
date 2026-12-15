extends SceneTree

const Trip = preload("res://courier/trip.gd")
const Vehicle = preload("res://courier/vehicle.gd")
const Terrain = preload("res://terrain.gd")

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	for down in [true, false]:
		event.pressed = down
		root.push_input(event, true)

func _click(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	root.push_input(motion, true)
	var e := InputEventMouseButton.new()
	e.position = point
	e.button_index = MOUSE_BUTTON_LEFT
	for down in [true, false]:
		e.pressed = down
		root.push_input(e, true)

func _run() -> void:
	var profile := OS.get_environment("MI24_TEST_DIR")
	if profile.is_empty() or not OS.get_user_data_dir().begins_with(profile + "/") or DirAccess.dir_exists_absolute("user://campaigns"):
		quit(2)
		return
	var game = load("res://main.tscn").instantiate()
	root.add_child(game)
	var menu = game.menu
	menu._create_campaign()
	menu.training_toggle.button_pressed = true
	var before: Dictionary = game.campaign.state.duplicate(true)
	var home: Vector2i = game.world._stream_cell
	assert(Trip.STOPS.size() == Terrain.ROAD_NODES.size())
	for n in 2:
		var ru := n == 0
		TranslationServer.set_locale("ru" if ru else "en")
		var open: Button = menu.training.road
		menu._ff_step()
		open.grab_focus()
		_key(KEY_ENTER)
		var watch = game.watch
		assert(watch and watch.playing and watch.camera.current and not root.disable_3d)
		assert(not menu.visible and menu.ff_mult == 1 and not game.sim.can_process())
		_key(KEY_SPACE)
		assert(not watch.playing and watch.trip.route.edges == PackedInt32Array([3]))
		assert(watch._vehicle.text.begins_with("Автобус" if ru else "Shuttle"))
		assert(watch.trip.distance_text(2000.0) == ("2,0 км" if ru else "2.0 km"))
		assert(watch.trip.steep(15) and not watch.trip.steep(3))
		watch._scrub(76.0)
		var original: Transform3D = watch.car.transform
		watch._scrub(12.0)
		assert(watch.car.transform != original)
		watch._scrub(76.0)
		assert(watch.car.transform == original)
		var editor = watch.editor
		_key(KEY_M)
		for frame in 4:
			await process_frame
		assert(editor.visible and editor.vehicle.has_focus() and not watch._overlay.visible)
		assert(root.get_visible_rect().encloses(editor._window.get_global_rect()))
		var chart = editor.chart
		# Обе схемы используют одну сетку. Сама карта не перехватывает ввод.
		assert(chart._has_grid and watch.mini._has_grid)
		var heights: Texture2D = chart._relief._sheet.texture
		assert(heights and watch.mini._relief._sheet.texture == heights)
		assert(heights.get_width() == Terrain.GRID_N + 1)
		assert(not chart._relief._sheet.flip_v and not watch.mini._relief._sheet.flip_v)
		assert(chart._relief._sheet.mouse_filter == Control.MOUSE_FILTER_IGNORE)
		var line: PackedVector2Array = chart._lines[3]
		var crossing: Vector2 = chart.global_position + line[line.size() / 2]
		_click(crossing)
		assert(editor.draft.closed == PackedInt32Array([3]) and not editor.accept.disabled)
		assert(not editor.draft.route.edges.has(3) and editor.draft.route.length > 12000)
		assert(watch.trip.closed.is_empty() and watch.seconds == 76.0)
		_click(crossing)
		assert(editor.draft.closed.is_empty() and editor.draft.route.edges == watch.trip.route.edges)
		for stop in [11, 11]:
			_click(chart.global_position + chart._stops[stop])
		assert(editor.draft.start == 11 and editor.draft.end == 11 and editor.accept.disabled)
		editor._apply()
		assert(editor.visible)
		_key(KEY_ESCAPE)
		assert(not editor.visible and watch.change.has_focus() and watch.car.transform == original)
		assert(watch.seconds == 76.0 and not watch.playing)
		_key(KEY_SPACE)
		assert(watch.playing)
		_key(KEY_M)
		assert(not watch.playing)
		editor.detour.pressed.emit()
		editor.reverse.pressed.emit()
		assert(editor.draft.start == 3 and editor.draft.end == 4)
		assert(editor.draft.closed == PackedInt32Array([3]))
		editor.vehicle.select(Vehicle.Kind.PARCEL)
		editor.vehicle.item_selected.emit(Vehicle.Kind.PARCEL)
		assert(editor.draft.route.edges.has(15) and not editor.draft.steep(15))
		editor.accept.grab_focus()
		_key(KEY_ENTER)
		assert(not editor.visible and watch.playing and watch.seconds == 0.0)
		assert(watch.trip.kind == Vehicle.Kind.PARCEL and watch._duration > 500)
		assert(watch._seek.max_value == watch._duration)
		_key(KEY_SPACE)
		watch._scrub(460.0)
		_key(KEY_H)
		_key(KEY_M)
		editor.clear.pressed.emit()
		editor.vehicle.select(Vehicle.Kind.SERVICE)
		editor.vehicle.item_selected.emit(Vehicle.Kind.SERVICE)
		editor.accept.pressed.emit()
		# Старая отметка дальше нового финиша. Ползунок не должен увести машину в конец.
		assert(watch.trip.kind == Vehicle.Kind.SERVICE and watch._duration < 180)
		assert(watch.playing and watch.seconds == 0.0 and watch._seek.value == 0.0)
		assert(watch._overlay.visible and watch.trip.closed.is_empty())
		var camera: Transform3D = watch.camera.global_transform
		watch._cycle_shot()
		assert(watch.camera.global_transform != camera)
		watch._cycle_rate()
		watch._cycle_rate()
		watch._advance_time(0.5)
		assert(watch.seconds == 6.0)
		watch._scrub(watch._duration)
		assert(not watch.playing and watch._stats.text.contains("Прибытие" if ru else "Arrived"))
		_key(KEY_SPACE)
		assert(watch.playing and watch.seconds == 0.0)
		assert(game.campaign.state == before)
		var old: WeakRef = weakref(watch)
		_key(KEY_ESCAPE)
		assert(not game.watch and menu.visible and menu.plan_open and open.has_focus())
		assert(root.disable_3d and game.view.cam.current and game.sim.can_process())
		assert(game.world._stream_cell == home and game.campaign.state == before)
		await process_frame
		await process_frame
		assert(old.get_ref() == null and game.campaign.state == before)
	game.queue_free()
	for i in 3:
		await process_frame
	print("COURIER_VIEW_OK")
	quit()
