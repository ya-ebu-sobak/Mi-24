extends SceneTree

const Overview = preload("res://balkans/overview.gd")
var _picks: Array[Vector2] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1280, 1120)
	var chart := Overview.new()
	chart.set_view(Vector2(-100, 70), 0)
	assert(chart.location_at(Vector2.ZERO) == Vector2(12, 49))
	chart.set_view(Vector2(16.44, 43.51), 90)
	root.add_child(chart)
	chart.position = Vector2(20, 11)
	chart.picked.connect(func(point: Vector2): _picks.append(point))
	chart.size = Vector2(530, 600)
	if not chart._background:
		chart.grab_focus()
		for key in [KEY_RIGHT, KEY_UP, KEY_LEFT, KEY_DOWN, KEY_ENTER]:
			for down in [true, false]:
				var event := InputEventKey.new()
				event.keycode = key
				event.pressed = down
				root.push_input(event, true)
			assert(chart.has_focus() and not chart.cursor.visible)
		_mouse(chart.position + chart.map_rect().get_center(), MOUSE_BUTTON_LEFT)
		assert(_picks.is_empty())
	var limit := Time.get_ticks_msec() + 8000
	while not chart._background and Time.get_ticks_msec() < limit:
		await process_frame
	assert(chart._background and chart._marker.visible)
	for extent: Vector2 in [Vector2(530, 600), Vector2(1110, 1000), Vector2(840, 850)]:
		chart.size = extent
		await process_frame
		var box := chart.map_rect()
		assert(box.get_center().distance_to(extent / 2) < 0.001)
		assert(absf(box.size.x / box.size.y - 0.99086) < 0.0001)
		assert(chart.location_at(box.position) == Vector2(12, 49))
		assert(chart.location_at(box.end) == Vector2(32, 34))
		assert(chart.location_at(box.end + Vector2.ONE) == Vector2(32, 34))
		assert(chart.location_at(box.get_center()) == Vector2(22, 41.5))
		assert(chart._marker.position.distance_to(chart.point_for(Vector2(16.44, 43.51))) < 0.01)
		assert(chart._marker.transform.y.is_equal_approx(Vector2.LEFT * chart._marker.scale.y))
		var target := Vector2(21.4, 39.7)
		var point := chart.point_for(target)
		assert(chart.location_at(point).distance_to(target) < 0.00001)
		_picks.clear()
		# Щелчок за краем карты и правая кнопка ничего не меняют.
		_mouse(chart.position + box.position - Vector2.ONE, MOUSE_BUTTON_LEFT)
		_mouse(chart.position + point, MOUSE_BUTTON_RIGHT)
		_mouse(chart.position + point, MOUSE_BUTTON_LEFT, InputEvent.DEVICE_ID_EMULATION)
		assert(_picks.is_empty())
		_mouse(chart.position + point, MOUSE_BUTTON_LEFT)
		assert(_picks.size() == 1 and _picks[0].distance_to(target) < 0.00001)
		_touch(chart.position + box.get_center())
		assert(_picks.size() == 2 and _picks[1].distance_to(Vector2(22, 41.5)) < 0.00001)
		chart.set_view(Vector2(35, 29), 0)
		assert(chart._marker.position.is_equal_approx(box.end))
		chart.set_view(Vector2(16.44, 43.51), 90)
		assert(_picks.size() == 2)
	chart.free()
	# Закрытие сразу после первого запроса не держит карту и текстуру в памяти.
	assert(not ResourceLoader.has_cached(Overview.IMAGE_PATH))
	for i in 4:
		var brief := Overview.new()
		brief.size = Vector2(618, 624)
		root.add_child(brief)
		brief._request()
		assert(brief._requested)
		brief.free()
	var last := Overview.new()
	last.size = Vector2(618, 624)
	root.add_child(last)
	limit = Time.get_ticks_msec() + 8000
	while not last._background and Time.get_ticks_msec() < limit:
		await process_frame
	assert(last._background)
	last.free()
	for i in 4:
		await process_frame
	assert(not ResourceLoader.has_cached(Overview.IMAGE_PATH))
	print("OVERVIEW_OK")
	quit()

func _mouse(p: Vector2, button: MouseButton, device := 0) -> void:
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = p
		event.device = device
		event.button_index = button
		event.pressed = down
		root.push_input(event, true)

func _touch(p: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = p
		event.pressed = down
		root.push_input(event, true)
