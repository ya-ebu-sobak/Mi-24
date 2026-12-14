extends RefCounted

# Два готовых меша для одного рельефа. Материал зависит от текущей
# настройки графики и назначается при создании сцены.
const SOURCES := ["road_mesh", "terrain"]

static func path(detailed: bool) -> String:
	return "res://initial_roads_detail.res" if detailed else "res://initial_roads.res"

static func read(detailed: bool) -> ArrayMesh:
	var file := path(detailed)
	if not ResourceLoader.exists(file, "ArrayMesh"):
		return null
	var mesh := ResourceLoader.load(file, "ArrayMesh", ResourceLoader.CACHE_MODE_IGNORE) as ArrayMesh
	return mesh if valid(mesh, detailed) else null

static func valid(mesh: ArrayMesh, detailed: bool) -> bool:
	if not mesh or mesh.get_surface_count() != 1 or mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return false
	var count := mesh.surface_get_array_len(0)
	if count == 0 or count % 3 or mesh.get_meta("vertices", 0) != count or mesh.get_meta("detailed", not detailed) != detailed:
		return false
	# В редакторе мог остаться ресурс от прежней версии. При экспорте
	# точность проверяется до сборки, без чтения вершин обратно с видеокарты.
	for key in SOURCES:
		# В сборке исходников может не быть. Подписи всё равно обязательны.
		if not mesh.has_meta(key):
			return false
		var file := "res://%s.gd" % key
		if FileAccess.file_exists(file) and mesh.get_meta(key) != FileAccess.get_sha256(file):
			return false
	return true
