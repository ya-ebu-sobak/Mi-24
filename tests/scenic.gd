extends SceneTree

const Atlas = preload("res://balkans/atlas.gd")
const Journey = preload("res://balkans/journey.gd")
const Relief = preload("res://balkans/relief.gd")
var scene: Atlas

func _initialize() -> void:
	call_deferred("_run")

func _key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	root.push_input(event, true)

func _mouse(point: Vector2, code := MOUSE_BUTTON_LEFT, down := true) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = code
	event.position = point
	event.pressed = down
	root.push_input(event, true)

func _click(point: Vector2) -> void:
	_mouse(point)
	_mouse(point, MOUSE_BUTTON_LEFT, false)

func _ready_view() -> bool:
	var deadline := Time.get_ticks_msec() + 18000
	while scene.mode != Atlas.Mode.VIEW:
		if Time.get_ticks_msec() > deadline or scene.mode == Atlas.Mode.ERROR:
			return false
		await process_frame
	for i in 4:
		await process_frame
	return true

func _check_journey() -> void:
	var travel := Journey.new(scene._grid)
	for i in Journey.STOPS.size():
		travel.visit(i)
		assert(travel.title() == Journey.STOPS[i][0])
		assert(travel.height >= 120.0 and travel.altitude >= travel.ground + 120.0)
		assert(travel.distance == 0.0 and Relief.BOUNDS.has_point(travel.location()))
	travel.pick(Vector2(24.0, 47.0))
	assert(travel.index < 0 and travel.height == 1500.0)
	travel.heading = 90.0
	var start := travel.lon
	for i in 100:
		travel.advance(0.01, Vector2.DOWN, false)
	# В разных широтах один метр движения остаётся одним метром.
	assert(absf((travel.lon - start) * Journey.METRES * cos(deg_to_rad(47.0)) - 270.0) < 0.01)
	assert(absf(travel.lat - 47.0) < 0.0001 and absf(travel.distance - 270.0) < 0.01)
	travel.climb(100.0)
	assert(travel.height == Journey.MAX_HEIGHT)
	travel.climb(0.001)
	assert(travel.height == Journey.MIN_HEIGHT)
	for corner: Vector2 in [Vector2(12, 34), Vector2(12, 49), Vector2(32, 49), Vector2(32, 34)]:
		travel.pick(corner)
		assert(absf(travel.lat - corner.y) * Journey.METRES >= 37499.0)
		assert(absf(travel.lon - corner.x) * Journey.METRES * cos(deg_to_rad(travel.lat)) >= 37499.0)
	# Погрешность тригонометрии у края не должна оставлять камеру в движении.
	travel.pick(Vector2(12, 42.5))
	travel.heading = 270
	for i in 100:
		assert(not travel.advance(1.0 / 60.0, Vector2.DOWN, false))
	travel.visit(0)
	for i in 1200:
		travel.advance(0.1, Vector2.DOWN, true)
		assert(travel.altitude >= travel.ground + Journey.MIN_HEIGHT and Relief.BOUNDS.has_point(travel.location()))
	assert(travel.distance > 110000.0 and travel.index < 0)

# У предела не обновляем море и камеру по неподвижной картинке.
# Если отпустить одну из встречных клавиш, вторая должна снова работать.
func _check_rest() -> void:
	scene.path.climb(1000.0)
	scene.path.turn(Vector2(0, 180))
	scene._draw_view()
	var still := scene.camera.transform
	var stamp := scene._elapsed
	for key in [KEY_SHIFT, KEY_E, KEY_UP]:
		_key(key)
		scene._process(1.0 / 60.0)
		assert(not scene.is_processing() and scene.camera.transform == still and scene._elapsed == stamp)
		_key(key, false)
	_key(KEY_LEFT)
	_key(KEY_RIGHT)
	scene._process(1.0 / 60.0)
	assert(not scene.is_processing() and scene._elapsed == stamp)
	_key(KEY_LEFT, false)
	assert(scene.is_processing())
	scene._process(1.0 / 60.0)
	assert(scene.camera.transform != still and scene._elapsed > stamp)
	_key(KEY_RIGHT, false)
	scene.path.visit(0)
	scene._process(1.0 / 60.0)
	scene._draw_view()
	assert(not scene.is_processing())

func _run() -> void:
	root.size = Vector2i(1280, 720)
	root.disable_3d = true
	TranslationServer.set_locale("ru")
	var cancel := Semaphore.new()
	cancel.post()
	assert(Relief.load_grid(cancel).is_empty())
	var first := Atlas.new()
	root.add_child(first)
	var early: WeakRef = weakref(first)
	_key(KEY_ESCAPE)
	assert(first.mode == Atlas.Mode.CLOSED and not first.visible and not first.stage)
	scene = Atlas.new()
	root.add_child(scene)
	assert(await _ready_view())
	assert(not early.get_ref() and not scene.is_processing())
	assert(scene.stage.world_3d != root.world_3d and root.disable_3d)
	assert(not scene.low and scene.terrain.radius_m() == 42000.0)
	assert(scene.ui.title.text == "Которский залив")
	_check_journey()
	_check_rest()
	var here := scene.camera.position
	var angle := scene.camera.rotation
	var midfield := root.get_visible_rect().get_center()
	_mouse(midfield)
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	move.position = midfield
	move.relative = Vector2(-65, 40)
	root.push_input(move, true)
	_mouse(midfield, MOUSE_BUTTON_LEFT, false)
	assert(not scene._drag and scene.camera.rotation != angle)
	_mouse(midfield, MOUSE_BUTTON_WHEEL_DOWN)
	_mouse(midfield, MOUSE_BUTTON_WHEEL_DOWN, false)
	assert(scene.camera.position.y > here.y)
	_key(KEY_W)
	_key(KEY_SHIFT)
	_key(KEY_UP)
	for i in 12:
		scene._process(1.0 / 60.0)
	assert(scene.path.distance > 200.0 and scene.path.pitch > 0)
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	_key(KEY_UP, false)
	_click(scene.ui.cruise.get_global_rect().get_center())
	assert(scene.flying)
	_key(KEY_H)
	assert(not scene.ui.chrome.visible)
	_key(KEY_M)
	assert(not scene.flying and scene.ui.sheet.visible and scene.mode == Atlas.Mode.MAP)
	var deadline := Time.get_ticks_msec() + 8000
	while not scene.ui.chart._background and Time.get_ticks_msec() < deadline:
		await process_frame
	assert(scene.ui.chart._background)
	await process_frame
	var point := Vector2(15.75, 46.3)
	_click(scene.ui.chart.global_position + scene.ui.chart.point_for(point))
	assert(scene.mode == Atlas.Mode.BUILDING)
	assert(await _ready_view())
	assert(scene.path.location().distance_to(point) < 0.0001 and scene.path.index == -1)
	assert(scene.ui.chrome.visible and scene.path.distance == 0.0)
	_click(scene.ui.shortcut.get_global_rect().get_center())
	assert(scene.mode == Atlas.Mode.MAP)
	for i in 3:
		await process_frame
	_click(scene.ui.detail.get_global_rect().get_center())
	assert(await _ready_view())
	assert(scene.low and scene.terrain.radius_m() == 27500.0)
	# У скалистого берега низкая детализация соединяет высокие вершины
	# над впадиной. Сравниваем камеру и подсказку с видимой гранью.
	_key(KEY_M)
	scene.pick(Vector2(26.034408625, 36.890591375))
	assert(await _ready_view())
	scene.path.climb(0.01)
	scene._draw_view()
	var high := scene.terrain.surface_height(scene.path.location())
	assert(high > scene.path.altitude and high - scene.path.ground > 129.0)
	assert(absf(scene.camera.position.y - high - 16.0) < 0.01)
	assert(scene.ui.summary.text.begins_with("16 м"))
	# После большого скачка редкая сетка тоже должна находиться под камерой.
	var jump := Vector2(13.0672, 46.9)
	scene.path.pick(jump)
	scene.path.climb(0.01)
	scene.terrain.move_to(jump)
	assert(not scene.terrain.ready_for_view())
	scene._draw_view()
	assert(scene.camera.position.y >= scene.terrain.surface_height(jump) + 15.99)
	_key(KEY_7)
	assert(await _ready_view() and scene.path.index == 6)
	_key(KEY_M)
	_key(KEY_ESCAPE)
	assert(scene.mode == Atlas.Mode.VIEW and not scene.ui.sheet.visible)
	_key(KEY_SPACE)
	assert(scene.flying)
	scene._blur()
	assert(not scene.flying and scene._keys.is_empty())
	for extent in [Vector2i(1024, 768), Vector2i(2560, 1080), Vector2i(720, 1280)]:
		root.size = extent
		for i in 4:
			await process_frame
		assert(scene.stage.size == extent)
		var rect := root.get_visible_rect()
		for widget in [scene.ui.title, scene.ui.cruise, scene.ui.summary, scene.ui.position_text,
				scene.ui.shortcut, scene.ui.home]:
			assert(rect.encloses(widget.get_global_rect()))
		_key(KEY_M)
		for i in 4:
			await process_frame
		for widget in [scene.ui.chart, scene.ui.detail, scene.ui.page_back, scene.ui.locations[0]]:
			assert(rect.encloses(widget.get_global_rect()))
		_key(KEY_M)
	var old_view: WeakRef = weakref(scene.stage)
	var old_data: WeakRef = weakref(scene._grid)
	var old: WeakRef = weakref(scene)
	_key(KEY_ESCAPE)
	for i in 4:
		await process_frame
	assert(not old_view.get_ref() and not old_data.get_ref() and not old.get_ref())
	print("SCENIC_OK")
	quit()
