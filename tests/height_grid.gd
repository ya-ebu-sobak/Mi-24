extends SceneTree

# В редакторе допустим запуск без ресурса. В сборке проверяем
# и сам файл до вызова read(), чтобы не принять генерацию за чтение.
const Grid = preload("res://height_grid.gd")

func _initialize() -> void:
	var original := Grid.generate()
	assert(original.size() == Grid.WIDTH * Grid.WIDTH)
	print("Сетка высот SHA-256 ", Grid.digest(original.to_byte_array()))
	var before := Time.get_ticks_usec()
	var actual := Grid.read()
	print("Чтение сетки %d мкс" % (Time.get_ticks_usec() - before))
	assert(original.to_byte_array() == actual.to_byte_array())
	assert(Grid.unpack(null).is_empty())
	assert(Grid.unpack(Image.create_empty(32, 32, false, Image.FORMAT_RF)).is_empty())
	assert(Grid.unpack(Image.create_empty(Grid.WIDTH, Grid.WIDTH, false, Image.FORMAT_RGBA8)).is_empty())
	var exists := ResourceLoader.exists(Grid.PATH, "Image")
	if OS.get_cmdline_user_args().has("--expect-grid"):
		assert(exists)
	if exists:
		var grid := ResourceLoader.load(Grid.PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
		assert(original.to_byte_array() == Grid.unpack(grid).to_byte_array())
		if FileAccess.file_exists("res://terrain.gd"):
			var generated: String = grid.get_meta("generator")
			grid.set_meta("generator", "obsolete")
			assert(Grid.unpack(grid).is_empty())
			grid.set_meta("generator", generated)
		grid.set_meta("extent", Grid.Terrain.SIZE + 1.0)
		assert(Grid.unpack(grid).is_empty())
		grid.set_meta("extent", Grid.Terrain.SIZE)
		grid.set_pixel(0, 0, Color(990, 0, 0))
		assert(Grid.unpack(grid).is_empty())
		assert(original == Grid.read())
	print("GRID_OK")
	quit()
