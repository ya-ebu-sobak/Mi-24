extends RefCounted

# Контроль геометрии до установки модели на площадку. Эталоны вычисляет
# source_digest.py из самих исходников без Godot. Включаем совпадающие
# и вырожденные грани, имена, материалы, локальные матрицы, координаты и UV.
const OBJ_SHA256 := "59b05ec83bbfc230ca8ecb5ec615544d566694c0cbe4a91a3685b74877eadf99"
const GLB_SHA256 := "ad7fa46ff218ad8ec0f54527bdcba28fae15400fc3cf5a7d91bea244b3b4501d"

static func geometry(model: Node3D, glb: bool) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node.mesh as ArrayMesh
		if not mesh:
			return ""
		var tr := node.transform
		var parent := node.get_parent()
		while parent != model:
			if parent is Node3D:
				tr = parent.transform * tr
			parent = parent.get_parent()
		var matrix := PackedVector3Array([tr.basis.x, tr.basis.y, tr.basis.z, tr.origin])
		for s in mesh.get_surface_count():
			var mat := node.get_active_material(s)
			if not mat or mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				return ""
			var arrays := mesh.surface_get_arrays(s)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var ix: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var header := "%s\n%s\n%s\n%d\n" % [node.name, mesh.surface_get_name(s), mat.resource_name, ix.size()]
			ctx.update(header.to_utf8_buffer())
			ctx.update(matrix.to_byte_array())
			if glb:
				ctx.update(_canonical(points, uv, ix))
			else:
				var flat := PackedVector3Array()
				var tex := PackedVector2Array()
				flat.resize(ix.size())
				tex.resize(ix.size())
				for k in ix.size():
					flat[k] = points[ix[k]]
					tex[k] = uv[ix[k]]
				ctx.update(flat.to_byte_array())
				ctx.update(tex.to_byte_array())
	return ctx.finish().hex_encode()

# Импорт GLB меняет порядок вершин и граней. Сравниваем отсортированные
# тройки с учётом обхода, разрешая только циклическую перестановку.
static func _canonical(points: PackedVector3Array, uv: PackedVector2Array, ix: PackedInt32Array) -> PackedByteArray:
	var xyz := points.to_byte_array()
	var tex := uv.to_byte_array()
	var keys := PackedStringArray()
	for k in points.size():
		keys.append(xyz.slice(k * 12, k * 12 + 12).hex_encode() + tex.slice(k * 8, k * 8 + 8).hex_encode())
	var rows := PackedStringArray()
	for k in range(0, ix.size(), 3):
		var a := keys[ix[k]]
		var b := keys[ix[k + 1]]
		var c := keys[ix[k + 2]]
		var value := a + b + c
		if b + c + a < value:
			value = b + c + a
		if c + a + b < value:
			value = c + a + b
		rows.append(value)
	rows.sort()
	return "".join(rows).to_ascii_buffer()
