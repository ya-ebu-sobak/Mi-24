extends SceneTree

# Сборочный шаг после импорта. Сжатый ресурс Godot сохраняет исходную
# плотность и порядок всех отсчётов, включая отрицательные высоты.
const Grid = preload("res://height_grid.gd")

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
	print("HEIGHTS_OK")
	quit()
