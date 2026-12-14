extends RefCounted

# WGS84, долгота/широта. От северо-запада по строкам, включая оба края.
# Высота в метрах, int16 LE. Ноль означает море.
const BOUNDS := Rect2(12, 34, 20, 15)
const WIDTH := 4801
const HEIGHT := 3601
const SHA256 := "9ee028a529f6045ebc799c3bba3b3409d4f035f2699ecff4e6512f2ca6006964"
const HASHES := preload("res://balkans/data/hashes.gd").SHA256
const BAND_BYTES := 106 * WIDTH * 2
const SIZE := HEIGHT * WIDTH * 2
const DIRECTORY := "res://balkans/data"

# Можно вызвать из рабочего потока. При любой ошибке возвращаем пустую сетку.
static func load_grid(cancel: Semaphore = null, completed: Semaphore = null) -> PackedByteArray:
	# Пишем сразу в готовый буфер. Хеш считаем по порядку полос,
	# чтобы после последней полосы не читать заново всю сетку.
	var grid := StreamPeerBuffer.new()
	var digest := HashingContext.new()
	if digest.start(HashingContext.HASH_SHA256) != OK:
		return PackedByteArray()
	for i in HASHES.size():
		if cancel and cancel.try_wait():
			return PackedByteArray()
		var path := DIRECTORY.path_join("band%02d.etopo" % i)
		var part := _read_band(path, i)
		if part.is_empty():
			return PackedByteArray()
		if i == 0:
			grid.resize(SIZE)
		if grid.put_data(part) != OK or digest.update(part) != OK:
			return PackedByteArray()
		if completed:
			completed.post()
	if grid.get_position() != SIZE or digest.finish().hex_encode() != SHA256:
		return PackedByteArray()
	return grid.data_array

static func _read_band(path: String, index: int) -> PackedByteArray:
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() <= 0 or file.get_length() >= 670000:
		return PackedByteArray()
	var packed := file.get_buffer(file.get_length())
	return _decode(packed, index)

static func _decode(packed: PackedByteArray, index: int) -> PackedByteArray:
	# Повреждённый поток не передаём распаковщику.
	if packed.is_empty() or index < 0 or index >= HASHES.size() or _digest(packed) != HASHES[index]:
		return PackedByteArray()
	var expected := mini(BAND_BYTES, SIZE - index * BAND_BYTES)
	var part := packed.decompress(expected, FileAccess.COMPRESSION_DEFLATE)
	if part.size() != expected:
		return PackedByteArray()
	return part

static func _digest(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK or ctx.update(bytes) != OK:
		return ""
	return ctx.finish().hex_encode()
