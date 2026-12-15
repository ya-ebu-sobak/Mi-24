extends RefCounted

# Читаем по три участка. Рабочий поток видит только копию ключей
# и контрольных сумм. Узлы сцены создаёт главный поток после проверки.
const Cache = preload("res://terrain_cache.gd")
const COUNT := 3

# Если мир закрыли во время чтения, новый мир пока строит сетку сам.
# Слот занимаем и освобождаем только в главном потоке.
static var busy := false

var keys := {}
var meshes := {}
var _thread := Thread.new()
var _stop := Semaphore.new()
var _cancelled := false

func _init(queue: Array, files: Dictionary) -> void:
	for key in queue.slice(0, COUNT):
		if files.has(key):
			keys[key] = files[key]
	# В режиме без окна заглушка рендера создаёт RID для ArrayMesh
	# без блокировки. Не совмещаем чтение с постройкой соседней сетки.
	if DisplayServer.get_name() == "headless":
		_read()
		return
	if _thread.start(_read) != OK:
		for key in keys:
			meshes[key] = null
		return
	busy = true
	# bind(self) удерживает задание после удаления мира. Пока идут кадры,
	# забираем только готовый результат. При выходе из игры завершаем поток.
	var tree := Engine.get_main_loop() as SceneTree
	tree.process_frame.connect(ready.bind(self))
	tree.root.tree_exiting.connect(_finish)

func _read() -> void:
	for key in keys:
		if _stop.try_wait():
			return
		meshes[key] = Cache.load_mesh(key, keys[key])

func cancel() -> void:
	if _cancelled:
		return
	_cancelled = true
	_stop.post()
	if not _thread.is_started():
		meshes.clear()

func ready(_hold = null) -> bool:
	if _thread.is_alive():
		return false
	if _thread.is_started():
		_finish()
	return true

func _finish() -> void:
	if _thread.is_alive():
		cancel()
	_thread.wait_to_finish()
	busy = false
	var tree := Engine.get_main_loop() as SceneTree
	tree.process_frame.disconnect(ready.bind(self))
	tree.root.tree_exiting.disconnect(_finish)
	if _cancelled:
		meshes.clear()
