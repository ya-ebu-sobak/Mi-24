extends RefCounted

# Короткий список контрольных сумм. Меши загружаем только при подходе
# к участку и отпускаем вместе с его MeshInstance3D.
const Grid = preload("res://height_grid.gd")
const TerrainMesh = preload("res://terrain_mesh.gd")
const FOLDER := "res://initial_terrain"
const INDEX := FOLDER + "/index.res"
const SOURCES := ["terrain", "terrain_mesh"]
const ATTRIBUTES := Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_INDEX

static func path(key: Vector2i) -> String:
	return FOLDER + "/%d_%d.res" % [key.x, key.y]

static func read(heights: PackedFloat32Array) -> Dictionary:
	if not ResourceLoader.exists(INDEX):
		return {}
	var index := ResourceLoader.load(INDEX, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
	return unpack(index, heights)

static func unpack(index: Resource, heights: PackedFloat32Array) -> Dictionary:
	if not index:
		return {}
	var files = index.get_meta("files", {})
	if not files is Dictionary or files.is_empty():
		return {}
	if files.get_typed_key_builtin() not in [TYPE_NIL, TYPE_VECTOR2I]:
		return {}
	var grid = index.get_meta("grid", "")
	if not grid is String or grid.length() != 64:
		return {}
	for key in SOURCES:
		var file := "res://%s.gd" % key
		var signature = index.get_meta(key, "")
		if not signature is String or signature.length() != 64:
			return {}
		if FileAccess.file_exists(file) and signature != FileAccess.get_sha256(file):
			return {}
	# Всю сетку сверяем только после проверки списка и подписей генераторов.
	return files if grid == Grid.digest(heights.to_byte_array()) else {}

static func load_mesh(key: Vector2i, checksum: Variant) -> ArrayMesh:
	if not checksum is String or checksum.length() != 64:
		return null
	var file := path(key)
	# Проверяем сохранённые байты до загрузки. Повреждённый файл не мешает
	# остальным участкам, а за вершинами не обращаемся к видеокарте.
	# Для отсутствующего файла get_sha256 возвращает пустую строку.
	if FileAccess.get_sha256(file) != checksum:
		return null
	var mesh := ResourceLoader.load(file, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	return mesh if valid_mesh(mesh, key) else null

static func valid_mesh(mesh: ArrayMesh, key: Vector2i) -> bool:
	if not mesh or mesh.get_surface_count() != 1 or not mesh.has_meta("cell"):
		return false
	var cell = mesh.get_meta("cell")
	if not cell is Vector2i or cell != key:
		return false
	if mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES or (mesh.surface_get_format(0) & ATTRIBUTES) != ATTRIBUTES:
		return false
	var cells := TerrainMesh.CELLS
	if mesh.surface_get_array_len(0) != (cells + 1) * (cells + 1):
		return false
	return mesh.surface_get_array_index_len(0) == cells * cells * 6
