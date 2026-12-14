extends RefCounted

# Импорт конкретного архива из assets. Геометрия и имена берутся из OBJ,
# цвета, прозрачность и карты материалов из его MTL. На диск ничего не распаковываем.
const SHA256 := "6623aa5ee86e87035d7ad48d4f52126a27b26cbc5be0109cf60916d378ecb9e9"
const PARTS := 148

class Piece:
	var title: String
	var vertices: int
	var texels: int
	var groups: int
	var end: int
	var offset: int
	var surfaces: Array[Dictionary] = []

var meshes: Array[ArrayMesh] = []

func read(path: String) -> bool:
	meshes.clear()
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() != 45379961 or FileAccess.get_sha256(path) != SHA256:
		return false
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return false
	var materials := _materials(zip)
	var obj := zip.read_file("Su-25SM3.obj")
	zip.close()
	if materials.size() != 11 or obj.size() != 43848255:
		return false
	# Сначала отмечаем границы в байтах. В этом OBJ после имени идут
	# строки v, затем vt и группы g. Первая буква t отмечает начало vt.
	var pieces: Array[Piece] = []
	var start := _next(obj, 1, "o")
	var offset := 1
	while start < obj.size():
		var piece := Piece.new()
		piece.end = _next(obj, start + 2, "o")
		var line := obj.find(10, start + 2)
		piece.title = obj.slice(start + 2, line).get_string_from_ascii()
		piece.vertices = line + 1
		piece.texels = obj.find("t".unicode_at(0), piece.vertices) - 1
		piece.groups = obj.find("g".unicode_at(0), piece.texels)
		piece.offset = offset
		offset += obj.slice(piece.vertices, piece.texels).count("v".unicode_at(0))
		pieces.append(piece)
		start = piece.end
	if pieces.size() != PARTS or offset != 493669:
		return false
	# Параллельно считаем только массивы вершин, без доступа к рендереру.
	# Ограничиваем число одновременно развёрнутых фрагментов.
	var workers := clampi(OS.get_processor_count() - 1, 1, 3)
	var task := WorkerThreadPool.add_group_task(_piece.bind(pieces, obj), PARTS, workers)
	WorkerThreadPool.wait_for_group_task_completion(task)
	obj.clear()
	# Создаём меши в одном потоке, в исходном порядке OBJ.
	for piece in pieces:
		if piece.surfaces.is_empty():
			return false
		var mesh := ArrayMesh.new()
		mesh.resource_name = piece.title
		for surface in piece.surfaces:
			var index := mesh.get_surface_count()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface.arrays)
			mesh.surface_set_material(index, materials[surface.material])
			mesh.surface_set_name(index, surface.title)
		piece.surfaces.clear()
		meshes.append(mesh)
	return true

# В начале строки o или g с пробелом.
static func _next(obj: PackedByteArray, start: int, letter: String) -> int:
	var tag := letter.unicode_at(0)
	var pos := obj.find(tag, start)
	while pos >= 0:
		if obj[pos - 1] == 10 and obj[pos + 1] == 32:
			return pos
		pos = obj.find(tag, pos + 1)
	return obj.size()

static func _piece(index: int, pieces: Array[Piece], obj: PackedByteArray) -> void:
	var piece := pieces[index]
	# В UTF-32 разворачиваем только нужный отрезок.
	var coordinates := obj.slice(piece.vertices + 2, piece.texels - 1).get_string_from_ascii() \
			.replace("\nv ", " ").split_floats(" ")
	var texels := obj.slice(piece.texels + 3, piece.groups - 1).get_string_from_ascii() \
			.replace("\nvt ", " ").split_floats(" ")
	var xyz := PackedVector3Array()
	var uv := PackedVector2Array()
	for i in range(0, coordinates.size(), 3):
		xyz.append(Vector3(coordinates[i], coordinates[i + 1], coordinates[i + 2]))
	for i in range(0, texels.size(), 2):
		uv.append(Vector2(texels[i], -texels[i + 1]))
	var start := piece.groups
	while start < piece.end:
		var end := mini(_next(obj, start + 2, "g"), piece.end)
		var group := obj.slice(start + 2, end - 1).get_string_from_ascii()
		piece.surfaces.append({
			"title": group.get_slice("\n", 0),
			"material": group.get_slice("\n", 1).trim_prefix("usemtl "),
			"arrays": _surface(group, xyz, uv, piece.offset)
		})
		start = end

static func _surface(group: String, points: PackedVector3Array, uvs: PackedVector2Array, offset: int) -> Array:
	# Здесь каждая грань — треугольник и индекс UV совпадает с индексом
	# вершины. Один объект может содержать несколько групп с общими точками.
	var faces := group.substr(group.find("\nf ") + 3).replace("\nf ", " ").replace("/", " ").split_floats(" ")
	var remap := PackedInt32Array()
	remap.resize(points.size())
	remap.fill(-1)
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in range(0, faces.size(), 2):
		var original := int(faces[i]) - offset
		var idx := remap[original]
		if idx == -1:
			idx = vertices.size()
			remap[original] = idx
			vertices.append(points[original])
			uv.append(uvs[original])
		indices.append(idx)
	# В OBJ нет нормалей. Сглаживаем только по общим индексам, оставляем
	# задвоенные кромки раздельными. Обход грани в Godot по часовой стрелке.
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.ZERO)
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var normal := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a]).normalized()
		normals[a] += normal
		normals[b] += normal
		normals[c] += normal
		indices[i + 1] = c
		indices[i + 2] = b
	for i in normals.size():
		normals[i] = normals[i].normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var tool := SurfaceTool.new()
	tool.create_from_arrays(arrays)
	tool.generate_tangents()
	return tool.commit_to_arrays()

static func _materials(zip: ZIPReader) -> Dictionary:
	var out := {}
	var mat: StandardMaterial3D
	var specular := 0.0
	for line in zip.read_file("Su-25SM3.mtl").get_string_from_ascii().split("\n", false):
		var key := line.get_slice(" ", 0)
		var value := line.get_slice(" ", 1)
		match key:
			"newmtl":
				mat = StandardMaterial3D.new()
				mat.resource_name = value
				mat.roughness = 0.64
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				out[value] = mat
			"Kd":
				mat.albedo_color = Color(value.to_float(), line.get_slice(" ", 2).to_float(), line.get_slice(" ", 3).to_float())
			"Ks":
				specular = value.to_float()
			"d":
				mat.metallic_specular = 0.5 * specular
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color.a = value.to_float()
				mat.roughness = 0.09
			"map_Kd":
				mat.albedo_texture = _texture(zip, value)
			"map_normal":
				mat.normal_enabled = true
				mat.normal_texture = _texture(zip, value)
			"map_ao":
				mat.ao_enabled = true
				mat.ao_texture = _texture(zip, value)
			"map_Ks":
				mat.metallic_texture = _texture(zip, value)
				mat.metallic = 0.3
	return out

static func _texture(zip: ZIPReader, path: String) -> Texture2D:
	var image := Image.new()
	if image.load_jpg_from_buffer(zip.read_file(path)) != OK:
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func instantiate() -> Node3D:
	var model := Node3D.new()
	model.name = "Original"
	for mesh in meshes:
		var node := MeshInstance3D.new()
		node.name = mesh.resource_name
		node.mesh = mesh
		model.add_child(node)
	return model
