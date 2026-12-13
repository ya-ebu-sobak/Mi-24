extends RefCounted

# У основного пейзажа сетка одна для всех вылетов. В готовой игре
# берём исходные float32 из сборки. Для запуска из исходников они не нужны.
const Terrain = preload("res://terrain.gd")
const PATH := "res://initial_heights.res"
const WIDTH := Terrain.GRID_N + 1

static func generate() -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(WIDTH * WIDTH)
	for i in WIDTH:
		Terrain.fill_grid_column(result, i)
	return result

static func read() -> PackedFloat32Array:
	if ResourceLoader.exists(PATH, "Image"):
		var grid := ResourceLoader.load(PATH, "Image", ResourceLoader.CACHE_MODE_IGNORE) as Image
		var result := unpack(grid)
		if not result.is_empty():
			return result
	return generate()

static func unpack(grid: Image) -> PackedFloat32Array:
	if not grid or grid.get_size() != Vector2i(WIDTH, WIDTH) or grid.has_mipmaps() or grid.get_format() != Image.FORMAT_RF:
		return PackedFloat32Array()
	# В редакторе после правки генератора мог остаться старый файл сборки.
	if FileAccess.file_exists("res://terrain.gd") and grid.get_meta("generator", "") != FileAccess.get_sha256("res://terrain.gd"):
		return PackedFloat32Array()
	var data := grid.get_data()
	if grid.get_meta("extent", 0.0) != Terrain.SIZE or grid.get_meta("checksum", "") != digest(data):
		return PackedFloat32Array()
	return data.to_float32_array()

static func digest(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()
