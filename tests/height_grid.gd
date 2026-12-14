extends SceneTree

# В редакторе допустим запуск без ресурса. В сборке проверяем
# и сам файл до вызова read(), чтобы не принять генерацию за чтение.
const Grid = preload("res://height_grid.gd")
const Map = preload("res://map.gd")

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
	_check_background()
	print("GRID_OK")
	quit()

func _check_background() -> void:
	var expected := Map.generate_background().get_data()
	var before := Time.get_ticks_usec()
	var texture := Map.terrain_texture()
	print("Подложка карты %d мкс, SHA-256 %s" % [Time.get_ticks_usec() - before, Grid.digest(expected)])
	assert(texture.get_image().get_data() == expected)
	assert(texture == Map.terrain_texture())
	assert(not Map.valid_background(null))
	assert(not Map.valid_background(Image.create_empty(32, 32, false, Image.FORMAT_RGB8)))
	if not ResourceLoader.exists(Map.BACKGROUND_PATH, "Image"):
		assert(not OS.get_cmdline_user_args().has("--expect-grid"))
		return
	var saved := ResourceLoader.load(Map.BACKGROUND_PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
	assert(Map.valid_background(saved) and saved.get_data() == expected)
	for source in ["terrain", "map"]:
		if FileAccess.file_exists("res://%s.gd" % source):
			var original: String = saved.get_meta(source)
			saved.set_meta(source, "obsolete")
			assert(not Map.valid_background(saved))
			saved.set_meta(source, original)
	saved.set_pixel(0, 0, Color.MAGENTA)
	assert(not Map.valid_background(saved))
