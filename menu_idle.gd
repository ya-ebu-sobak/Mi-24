extends RefCounted

# Неподвижное меню рисуем только при изменениях. Мир продолжает грузить
# рельеф. Планирование, лобби и все трёхмерные просмотры работают как раньше.
static var _owner: Node
var _game
var _pages: Array[Control] = []
var _mode := Node.PROCESS_MODE_INHERIT
var _low := false

func bind(game) -> void:
	# Не управляем общим режимом ОС из вложенной сцены (два участника в одном процессе).
	if game.get_parent() != game.get_tree().root:
		return
	_game = game
	for name in ["main", "graphics", "ctr", "camp", "newcamp", "map", "log"]:
		var page: Control = game.menu._pages[name]
		_pages.append(page)
		page.visibility_changed.connect(_update)
	game.join_dialog.visibility_changed.connect(_update)
	game.tree_exiting.connect(restore)
	_update()

func _update() -> void:
	# Две сцены могут ненадолго сосуществовать при смене игры.
	if _owner and _owner != _game:
		return
	if _game.started or _game.join_dialog.visible or not _game.net.is_solo():
		restore()
		return
	for page in _pages:
		if page.is_visible_in_tree():
			if not _owner:
				_owner = _game
				_mode = _game.sim.process_mode
				_low = OS.low_processor_usage_mode
				_game.sim.process_mode = Node.PROCESS_MODE_DISABLED
				OS.low_processor_usage_mode = true
			return
	restore()

func restore() -> void:
	if _owner and _owner == _game:
		_owner = null
		_game.sim.process_mode = _mode
		OS.low_processor_usage_mode = _low
