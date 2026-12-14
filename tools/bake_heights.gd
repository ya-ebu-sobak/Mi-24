extends SceneTree

# Сборочный шаг после импорта. Сжатый ресурс Godot сохраняет исходную
# плотность и порядок всех отсчётов, включая отрицательные высоты.
const Grid = preload("res://height_grid.gd")
const Map = preload("res://map.gd")

func _initialize() -> void:
	var heights := Grid.generate()
	var data := heights.to_byte_array()
	var grid := Image.create_from_data(Grid.WIDTH, Grid.WIDTH, false, Image.FORMAT_RF, data)
	grid.set_meta("generator", FileAccess.get_sha256("res://terrain.gd"))
	grid.set_meta("extent", Grid.Terrain.SIZE)
	grid.set_meta("checksum", Grid.digest(data))
	var status := ResourceSaver.save(grid, Grid.PATH, ResourceSaver.FLAG_COMPRESS)
	if status != OK:
		push_error("Сетка высот не сохранена. " + error_string(status))
		quit(1)
		return
	var copy := ResourceLoader.load(Grid.PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
	if Grid.unpack(copy).to_byte_array() != data:
		push_error("Сохранённая сетка отличается от исходной")
		quit(1)
		return
	print("Узлов рельефа %d, размер %d байт" % [heights.size(), FileAccess.get_size(Grid.PATH)])
	var background := Map.generate_background()
	for source in ["terrain", "map"]:
		background.set_meta(source, FileAccess.get_sha256("res://%s.gd" % source))
	background.set_meta("checksum", Grid.digest(background.get_data()))
	status = ResourceSaver.save(background, Map.BACKGROUND_PATH, ResourceSaver.FLAG_COMPRESS)
	if status != OK:
		push_error("Подложка карты не сохранена. " + error_string(status))
		quit(1)
		return
	var saved := ResourceLoader.load(Map.BACKGROUND_PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
	if not Map.valid_background(saved) or saved.get_data() != background.get_data():
		push_error("Сохранённая подложка карты отличается от исходной")
		quit(1)
		return
	print("Подложка карты %d байт" % FileAccess.get_size(Map.BACKGROUND_PATH))
	print("HEIGHTS_OK")
	quit()
