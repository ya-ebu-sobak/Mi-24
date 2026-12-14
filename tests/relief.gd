extends SceneTree

const Relief = preload("res://balkans/relief.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var thread := Thread.new()
	var start := Time.get_ticks_msec()
	var completed := Semaphore.new()
	var result := thread.start(Relief.load_grid.bind(null, completed))
	assert(result == OK)
	var grid: PackedByteArray = thread.wait_to_finish()
	var elapsed := Time.get_ticks_msec() - start
	assert(grid.size() == 34576802)
	assert(Relief._digest(grid) == Relief.SHA256)
	for i in Relief.HASHES.size():
		assert(completed.try_wait())
	assert(not completed.try_wait())
	var cancel := Semaphore.new()
	cancel.post()
	assert(Relief.load_grid(cancel, completed).is_empty())
	assert(not completed.try_wait())
	assert(Relief.BOUNDS == Rect2(12, 34, 20, 15))
	assert(Relief.WIDTH == 4801 and Relief.HEIGHT == 3601)
	# Углы области, шов исходных файлов и точки на суше и в море.
	for point: Vector3i in [Vector3i(12, 49, 426), Vector3i(32, 49, 163), Vector3i(12, 34, 0),
			Vector3i(32, 34, 0), Vector3i(15, 45, 832), Vector3i(21, 40, 1046),
			Vector3i(30, 43, 0), Vector3i(19, 38, 0)]:
		var offset := (49 - point.y) * 240 * Relief.WIDTH + (point.x - 12) * 240
		assert(grid.decode_s16(2 * offset) == point.z)
	assert(Relief._read_band("res://tests/missing.etopo", 0).is_empty())
	var band := FileAccess.get_file_as_bytes(Relief.DIRECTORY.path_join("band00.etopo"))
	assert(band.size() > 20)
	assert(Relief._decode(band, 1).is_empty())
	assert(Relief._decode(band.slice(0, -3), 0).is_empty())
	band[10] ^= 1
	assert(Relief._decode(band, 0).is_empty())
	print("Загрузка рельефа, мс ", elapsed)
	print("RELIEF_OK")
	quit()
