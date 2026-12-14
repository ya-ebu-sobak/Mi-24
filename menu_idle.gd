extends RefCounted

# Неподвижное меню рисуем только при изменениях. Мир продолжает грузить
# рельеф. В лобби сеть и таймер подключения работают отдельно от симуляции.
static var _owner: Node
var _game
var _pages: Array[Control] = []
var _mode := Node.PROCESS_MODE_INHERIT
var _low := false
var _background := false
var _delay := -1

func bind(game) -> void:
	# Не управляем общим режимом ОС из вложенной сцены (два участника в одном процессе).
	if game.get_parent() != game.get_tree().root:
		return
	_game = game
	_background = _background or not game.get_window().has_focus()
	game.world.streaming_changed.connect(_update_delay)
	for name in ["main", "coop", "graphics", "ctr", "camp", "newcamp", "map", "log"]:
		var page: Control = game.menu._pages[name]
		_pages.append(page)
		page.visibility_changed.connect(_update)
	_pages.append(game.menu.showroom)
	game.menu.showroom.visibility_changed.connect(_update)
	game.join_dialog.visibility_changed.connect(_update)
	game.menu.region_activity_changed.connect(_update)
	game.net.state_changed.connect(_update)
	game.tree_exiting.connect(restore)
	_update()

# Только когда игрок переключился в другое приложение. Обычную частоту
# опроса возвращаем сразу при входе в игру или переходе на другую страницу.
func set_background(value: bool) -> void:
	_background = value
	if _game and _owner == _game:
		_update_delay()

func _update_delay() -> void:
	var quiet: bool = _owner == _game and _background and _game.menu._pages.main.is_visible_in_tree() \
			and not _game.world.is_streaming()
	if quiet and _delay < 0:
		_delay = OS.low_processor_usage_mode_sleep_usec
		OS.low_processor_usage_mode_sleep_usec = maxi(_delay, 33333)
	elif not quiet and _delay >= 0:
		OS.low_processor_usage_mode_sleep_usec = _delay
		_delay = -1

func bind_watch(watch) -> void:
	if not _game:
		return
	watch.activity_changed.connect(_update)
	watch.closed.connect(_update)

func _update() -> void:
	# Две сцены могут ненадолго сосуществовать при смене игры.
	if _owner and _owner != _game:
		return
	var waiting: bool = _game.net.state == _game.Net.State.CONNECTING and _game.menu._pages.coop.is_visible_in_tree()
	var watching: bool = _game.watch != null and _game.menu.plan_open and _game.net.is_solo()
	if (_game.started and not watching) or _game.join_dialog.visible or not (_game.net.is_solo() or waiting):
		restore()
		return
	var region = _game.menu.arena if _game.menu.arena else _game.menu.balkans
	var exploring: bool = region != null and region.is_visible_in_tree()
	if not watching and not exploring and not _page_visible():
		restore()
		return
	if not _owner:
		_owner = _game
		_mode = _game.sim.process_mode
		_low = OS.low_processor_usage_mode
		_game.sim.process_mode = Node.PROCESS_MODE_DISABLED
	# В обзорном окне нет активной игры. Частоту кадров снижаем,
	# только когда камера и рельеф уже остановились.
	var moving: bool = (watching and _game.watch.is_processing()) or (exploring and region.is_processing())
	OS.low_processor_usage_mode = _low or not moving
	_update_delay()

func _page_visible() -> bool:
	for page in _pages:
		if page.is_visible_in_tree():
			return true
	return false

func restore() -> void:
	if _owner and _owner == _game:
		_owner = null
		_game.sim.process_mode = _mode
		OS.low_processor_usage_mode = _low
		_update_delay()
