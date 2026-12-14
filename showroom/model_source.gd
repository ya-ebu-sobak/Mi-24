extends RefCounted

# В редакторе GLB читает импортёр Godot. В сборке рядом с игрой можно
# положить те же два файла из проекта. Извлекать архив заранее не нужно.
const Archive25 = preload("res://showroom/archive25.gd")
const GLB_SHA256 := "da34db236ea8d739354efe7f5f87bee28d586312271a9774ee5f567f50d8762c"
const STUDIO := "res://showroom/studio.tscn"

var _worker := Thread.new()
var _archive: Archive25
var _document: GLTFDocument
var _state: GLTFState
var _paint: PaintMipmaps

# Загрузчик GLB во время игры оставляет у PNG только исходный размер.
# Формируем уменьшенные уровни в фоновом потоке до отправки текстуры на видеокарту.
class PaintMipmaps:
	extends GLTFDocumentExtension

	func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
		return OK if state.get_additional_data("showroom_paint") else ERR_SKIP

	func _parse_image_data(state: GLTFState, bytes: PackedByteArray, _mime: String, image: Image) -> Error:
		var status := image.load_png_from_buffer(bytes)
		# В проверенном файле второе изображение содержит окраску.
		if status == OK and state.get_images().size() == 1:
			return image.generate_mipmaps()
		return status

static func is_source(path: String) -> bool:
	return path.ends_with(".zip") or path.ends_with(".glb")

func start(path: String) -> bool:
	if path.ends_with(".glb"):
		_paint = PaintMipmaps.new()
		GLTFDocument.register_gltf_document_extension(_paint, true)
	if _worker.start(_read.bind(path)) == OK:
		return true
	_release_paint()
	return false

func busy() -> bool:
	return _worker.is_alive()

func finish() -> bool:
	var success: bool = _worker.is_started() and _worker.wait_to_finish() == true
	_release_paint()
	return success

func _release_paint() -> void:
	if _paint:
		GLTFDocument.unregister_gltf_document_extension(_paint)
		_paint = null

func _read(path: String) -> bool:
	if path.ends_with(".zip"):
		_archive = Archive25.new()
		return _archive.read(path)
	# Раскладка деталей соответствует именно этой версии модели.
	# Перед импортом проверяем сами байты, сторонние сцены не исполняем.
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() != 56299456:
		return false
	var buffer := file.get_buffer(file.get_length())
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(buffer)
	if hash_context.finish().hex_encode() != GLB_SHA256:
		return false
	_document = GLTFDocument.new()
	_state = GLTFState.new()
	_state.set_additional_data("showroom_paint", true)
	var flags := GLTFDocument.IMPORT_FLAG_GENERATE_TANGENT_ARRAYS | GLTFDocument.IMPORT_FLAG_FORCE_DISABLE_MESH_COMPRESSION
	return _document.append_from_buffer(buffer, "", _state, flags) == OK

# Узлы добавляем в главном потоке, если игрок дождался загрузки.
func attach(viewer: Node3D) -> bool:
	var aircraft: Node3D = viewer.get_node("Aircraft")
	var exterior: Node3D
	if _archive:
		exterior = _archive.instantiate()
		# Поворачиваем весь объект. Три нижние точки стоят на площадках опор.
		exterior.rotation_degrees.y = 180.0
		aircraft.position = Vector3(0, 1.08656, 0.12206)
		aircraft.rotation_degrees.x = 2.842111
		viewer.exterior_only = false
	else:
		exterior = _document.generate_scene(_state) as Node3D
		if not exterior:
			return false
		# Та же система координат, что и в assets/su-30/gallery.tscn.
		aircraft.position.y = -0.006282
		aircraft.rotation_degrees.x = -0.14665
		aircraft.scale = Vector3.ONE * 0.756
		exterior.position = Vector3(0.016453, -0.1549077, 1.300471)
		exterior.scale = Vector3.ONE * 0.44
	viewer.from_assets = true
	exterior.name = "Exterior"
	aircraft.add_child(exterior)
	return true
