extends Node3D
# Вертолёт Ми-35М целиком, прямо из Mi-35M.obj (материалы и текстуры подтягивает импорт Godot из .mtl).
# Здесь только: поставить нос в -Z, опустить колёса на землю и сделать остекление прозрачным.

const MODELS := ["res://assets/mi-35m/source/Mi-35M.obj"]
const TURRET_MODEL := "res://assets/mi-35m/source/turret.obj"   # вырезано из Mi-35M.obj (tools/split_turret.py)
const GUN_MODEL := "res://assets/mi-35m/source/gun.obj"
const GEAR := 1.9              # как в main.gd
const WHEEL_BOTTOM := -2.17    # низ основных колёс в исходной модели
const GLASS := "2dabbeb3-a5e0-4f56-bc47-dd1bdedaf622"   # материал остекления

# Пивоты в осях исходной модели (нос +Z). Ось Y у узла турели вертикальная,
# пушка вращается по тангажу вокруг локальной X. Значения подобраны по кольцу турели и щекам пушки.
const TURRET_PIVOT := Vector3(0.0124, 0.0, 5.4548)    # ось рыскания турели (важны только x/z)
const GUN_PIVOT := Vector3(0.0124, -1.470, 5.452)     # ось тангажа пушки (trunnion)
# Положения дула в осях модели (из маркеров gun_muzzle_right/left), пушка локально относительно GUN_PIVOT
const MUZZLE_R := Vector3(-0.0274, -1.4584, 6.6984) - GUN_PIVOT
const MUZZLE_L := Vector3(0.0535, -1.4572, 6.6987) - GUN_PIVOT

var turret_node: Node3D
var gun_node: Node3D
var gun_yaw := 0.0
var gun_pitch := 0.0

func build() -> bool:
	var res = null
	for p in MODELS:
		if ResourceLoader.exists(p):
			res = load(p)
			break
	if res == null:
		push_warning("Не нашёл Mi-35M.obj, проверь пути в MODELS (cockpit.gd)")
		return false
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
	_build_gun(root)
	return true

# Турель (рыскание) и пушка (тангаж) отдельными мешами: иерархия узлов повторяет кинематику.
func _build_gun(root: Node3D) -> void:
	var tmesh = load(TURRET_MODEL) if ResourceLoader.exists(TURRET_MODEL) else null
	var gmesh = load(GUN_MODEL) if ResourceLoader.exists(GUN_MODEL) else null
	if tmesh == null or gmesh == null:
		push_warning("Не нашёл turret.obj/gun.obj, турель не будет вращаться (cockpit.gd)")
		return
	turret_node = Node3D.new()
	turret_node.position = TURRET_PIVOT
	root.add_child(turret_node)
	var tmi := MeshInstance3D.new()
	tmi.mesh = tmesh
	turret_node.add_child(tmi)
	_fix(tmi)
	gun_node = Node3D.new()
	gun_node.position = GUN_PIVOT - TURRET_PIVOT
	turret_node.add_child(gun_node)
	var gmi := MeshInstance3D.new()
	gmi.mesh = gmesh
	gun_node.add_child(gmi)
	_fix(gmi)
	set_gun_pose(gun_yaw, gun_pitch)

# yaw/pitch — те же величины, что в weapons.gd (yaw + влево, pitch + вверх)
func set_gun_pose(yaw: float, pitch: float) -> void:
	gun_yaw = yaw
	gun_pitch = pitch
	if turret_node != null:
		turret_node.rotation.y = yaw
		gun_node.rotation.x = -pitch

# Положение дула в осях корпуса вертолёта (как GUN_MOUNT в weapons.gd)
func gun_muzzle_body(right: bool) -> Vector3:
	var m: Vector3 = MUZZLE_R if right else MUZZLE_L
	m = Basis(Vector3.RIGHT, -gun_pitch) * m
	m += GUN_PIVOT - TURRET_PIVOT
	m = Basis(Vector3.UP, gun_yaw) * m
	return Basis(Vector3.UP, PI) * (TURRET_PIVOT + m) + Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0)

# Точка «камеры из пушки»: нейтральное смещение стрелка (GUN_MOUNT + off, оси корпуса)
# живёт в осях пушки и вращается вместе с ней — при yaw=pitch=0 результат совпадает с исходным.
func gun_cam_body(neutral: Vector3) -> Vector3:
	var c: Vector3 = Basis(Vector3.UP, PI) * (neutral - Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0)) - GUN_PIVOT
	c = Basis(Vector3.RIGHT, -gun_pitch) * c
	c += GUN_PIVOT - TURRET_PIVOT
	c = Basis(Vector3.UP, gun_yaw) * c
	return Basis(Vector3.UP, PI) * (TURRET_PIVOT + c) + Vector3(0.0, -GEAR - WHEEL_BOTTOM, 0.0)

func _fix(n: Node) -> void:
	if n is MeshInstance3D and n.mesh != null:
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
