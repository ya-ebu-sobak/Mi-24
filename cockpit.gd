extends Node3D
# Вертолёт Ми-35М целиком, прямо из Mi-35M.obj (материалы и текстуры подтягивает импорт Godot из .mtl).
# Здесь только: поставить нос в -Z, опустить колёса на землю и сделать остекление прозрачным.

const MODELS := ["res://assets/mi-35m/source/Mi-35M.obj"]
const GEAR := 1.9              # как в main.gd
const WHEEL_BOTTOM := -2.17    # низ основных колёс в исходной модели
const GLASS := "2dabbeb3-a5e0-4f56-bc47-dd1bdedaf622"   # материал остекления

var mesh_insts: Array = []          # все MeshInstance3D кабины
var base_meshes := {}               # оригинальные меши для отката обрезки

func build() -> bool:
	var res = null
	for p in MODELS:
		if ResourceLoader.exists(p):
			res = load(p)
			break
	if res == null:
		push_warning("Не нашёл Mi-35M.obj, проверь пути в MODELS (cockpit.gd)")
		return false
	mesh_insts.clear()
	base_meshes.clear()
	var root: Node3D
	if res is Mesh:
		root = MeshInstance3D.new()
		(root as MeshInstance3D).mesh = res
	elif res is PackedScene:
		root = (res as PackedScene).instantiate() as Node3D
	else:
		return false
	# исходная модель смотрит носом в +Z: разворачиваем на 180° и ставим колёса на -GEAR
	root.transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0))
	add_child(root)
	_fix(root)
	return true

func _fix(n: Node) -> void:
	if n is MeshInstance3D and n.mesh != null:
		mesh_insts.append(n)
		for i in n.mesh.get_surface_count():
			var src: Material = n.mesh.surface_get_material(i)
			var m: StandardMaterial3D
			if src is StandardMaterial3D:
				m = src.duplicate()
			else:
				m = StandardMaterial3D.new()
				m.albedo_color = Color(0.35, 0.38, 0.3)
			m.cull_mode = BaseMaterial3D.CULL_DISABLED      # тонкие оболочки: видны с обеих сторон
			if src != null and src.resource_name == GLASS:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.albedo_texture = null
				m.albedo_color = Color(0.72, 0.86, 0.95, 0.13)
				m.roughness = 0.05
			n.set_surface_override_material(i, m)
	for c in n.get_children():
		_fix(c)

# Обрезка кабины: убирает треугольники, лежащие целиком выше h (в осях модели).
# h <= 0 — выключено, возвращает оригинальный меш.
func clip_above(h: float) -> void:
	for mi in mesh_insts:
		_apply_clip(mi, h)

func _apply_clip(mi: MeshInstance3D, h: float) -> void:
	if mi.mesh == null:
		return
	if not base_meshes.has(mi):
		base_meshes[mi] = mi.mesh
	var src: Mesh = base_meshes[mi]
	if h <= 0.0:
		if mi.mesh != src:
			mi.mesh = src
		return
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx == null or idx.is_empty():
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var keep := PackedInt32Array()
		for i in range(0, idx.size(), 3):
			if verts[idx[i]].y <= h or verts[idx[i + 1]].y <= h or verts[idx[i + 2]].y <= h:
				keep.append(idx[i])
				keep.append(idx[i + 1])
				keep.append(idx[i + 2])
		if keep.is_empty():
			keep = PackedInt32Array([0, 0, 0])   # пустая поверхность сохраняет порядок материалов
		arr[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, src.surface_get_material(s))
	mi.mesh = out
