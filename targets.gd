extends Node3D
# Наземная техника-мишени. Детерминированный спавн по seed, движение — функция общего времени `clock`,
# поэтому у всех клиентов техника едет одинаково, пока синхронизируются только clock и hp.
#
# Для коопа:
#   authority = true  — этот экземпляр сам применяет урон (хост / одиночная игра);
#   authority = false — урон не применяется, а уходит в сигнал damage_requested (клиент шлёт его хосту);
#   snapshot() / apply_snapshot() — состояние для рассылки клиентам; set_clock() — синхронизация времени.

const Terrain = preload("res://terrain.gd")

const T55_MODEL := "res://assets/opfor/t-55.glb"

signal damaged(id: int, hp: float)
signal destroyed(id: int, killer: int)
signal damage_requested(id: int, dmg: float, killer: int)

const KINDS := {
	"tank": {"hp": 160.0, "radius": 3.2, "speed": 4.0},
	"truck": {"hp": 60.0, "radius": 2.6, "speed": 9.0},
}
const PLAN := [["tank", 8], ["truck", 8]]

class Target:
	var id := 0
	var kind := "tank"
	var hp := 100.0
	var max_hp := 100.0
	var radius := 3.0
	var center := Vector2.ZERO   # центр маршрута (окружность)
	var r_path := 0.0            # радиус маршрута; 0 — стоит на месте
	var phase := 0.0
	var omega := 0.0             # рад/с по окружности
	var pos := Vector3.ZERO
	var dir := Vector3(0, 0, -1)
	var alive := true
	var node: Node3D

var authority := true
var clock := 0.0
var targets: Array = []
var seed_used := 0
var wreck_mat: StandardMaterial3D
var smoke_mesh: SphereMesh
var t55_scene: PackedScene
var t55_checked := false

func _ready() -> void:
	wreck_mat = StandardMaterial3D.new()
	wreck_mat.albedo_color = Color(0.08, 0.08, 0.07)
	wreck_mat.roughness = 1.0
	smoke_mesh = SphereMesh.new()
	smoke_mesh.radius = 0.5
	smoke_mesh.height = 1.0
	smoke_mesh.radial_segments = 6
	smoke_mesh.rings = 3
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.roughness = 1.0
	smoke_mesh.material = pm

# ---------------------------------------------------------------- спавн

func spawn(world_seed: int) -> void:
	seed_used = world_seed
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed + 777
	for entry in PLAN:
		var kind: String = entry[0]
		var cfg: Dictionary = KINDS[kind]
		for k in int(entry[1]):
			var tg := Target.new()
			tg.id = targets.size()
			tg.kind = kind
			tg.max_hp = cfg["hp"]
			tg.hp = tg.max_hp
			tg.radius = cfg["radius"]
			tg.center = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(350.0, 2200.0)
			tg.phase = rng.randf() * TAU
			if rng.randf() < 0.6:
				tg.r_path = rng.randf_range(25.0, 110.0)
				tg.omega = float(cfg["speed"]) / tg.r_path * (1.0 if rng.randf() < 0.5 else -1.0)
			tg.node = _make_node(kind, rng)
			add_child(tg.node)
			targets.append(tg)
			_place(tg)

func respawn() -> void:
	for tg in targets:
		tg.node.queue_free()
	targets.clear()
	clock = 0.0
	spawn(seed_used)

func _box(parent: Node3D, size: Vector3, p: Vector3, col: Color) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.position = p
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	m.material_override = mat
	parent.add_child(m)

# Модель Т-55 появляется после первого импорта ассета редактором; до тех пор — боксы.
func _t55_scene() -> PackedScene:
	if t55_scene == null and not t55_checked:
		t55_checked = true
		t55_scene = load(T55_MODEL) as PackedScene
	return t55_scene

func _make_node(kind: String, rng: RandomNumberGenerator) -> Node3D:
	var n := Node3D.new()
	var k := rng.randf_range(0.85, 1.1)
	if kind == "tank":
		var scn := _t55_scene()
		if scn != null:
			var inst: Node3D = scn.instantiate()
			inst.scale = Vector3.ONE * k
			n.add_child(inst)
			return n
		var g := Color(0.28 * k, 0.33 * k, 0.2 * k)
		var d := Color(0.18 * k, 0.2 * k, 0.14 * k)
		_box(n, Vector3(0.8, 0.9, 7.4), Vector3(-1.5, 0.45, 0), d)     # гусеницы
		_box(n, Vector3(0.8, 0.9, 7.4), Vector3(1.5, 0.45, 0), d)
		_box(n, Vector3(3.0, 0.9, 6.8), Vector3(0, 1.0, 0), g)         # корпус
		_box(n, Vector3(2.3, 0.8, 3.0), Vector3(0, 1.85, 0.4), g)      # башня
		_box(n, Vector3(0.2, 0.2, 3.6), Vector3(0, 1.9, -2.2), d)      # ствол
	else:
		var g := Color(0.35 * k, 0.37 * k, 0.26 * k)
		var d := Color(0.15 * k, 0.15 * k, 0.12 * k)
		_box(n, Vector3(2.4, 0.4, 6.5), Vector3(0, 0.8, 0), d)         # рама
		_box(n, Vector3(2.4, 1.5, 1.8), Vector3(0, 1.75, -2.2), g)     # кабина
		_box(n, Vector3(2.5, 1.8, 3.8), Vector3(0, 1.9, 1.2), g)       # кузов
		_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, -2.0), d)     # колёса
		_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, 2.2), d)
	return n

# ---------------------------------------------------------------- движение

func _physics_process(dt: float) -> void:
	clock += dt
	for tg in targets:
		if tg.alive:
			_place(tg)

func set_clock(v: float) -> void:
	clock = v

func _place(tg: Target) -> void:
	var a := tg.phase + tg.omega * clock
	var xz := tg.center + Vector2(cos(a), sin(a)) * tg.r_path
	tg.pos = Vector3(xz.x, Terrain.height(xz.x, xz.y), xz.y)
	if tg.omega != 0.0:
		var s := signf(tg.omega)
		tg.dir = Vector3(-sin(a) * s, 0.0, cos(a) * s)
	else:
		tg.dir = Vector3(cos(tg.phase), 0.0, sin(tg.phase))
	tg.node.global_transform = Transform3D(Basis.looking_at(tg.dir, Vector3.UP), tg.pos)

# ---------------------------------------------------------------- попадания и урон

# Первое пересечение отрезка a→b с целью. Возвращает {} или {"id", "pos"}.
func hit_segment(a: Vector3, b: Vector3) -> Dictionary:
	var best := {}
	var best_t := 2.0
	var ab := b - a
	var l2 := ab.length_squared()
	for tg in targets:
		if not tg.alive:
			continue
		var c: Vector3 = tg.pos + Vector3(0, tg.radius * 0.55, 0)
		var t := 0.0 if l2 < 0.000001 else clampf((c - a).dot(ab) / l2, 0.0, 1.0)
		var q := a + ab * t
		if q.distance_to(c) <= tg.radius and t < best_t:
			best_t = t
			best = {"id": tg.id, "pos": q}
	return best

# Единая точка нанесения урона. На клиенте урон только запрашивается.
func hit(id: int, dmg: float, killer: int = 0) -> void:
	if not authority:
		damage_requested.emit(id, dmg, killer)
		return
	apply_damage(id, dmg, killer)

func apply_damage(id: int, dmg: float, killer: int = 0) -> void:
	if id < 0 or id >= targets.size():
		return
	var tg: Target = targets[id]
	if not tg.alive:
		return
	tg.hp -= dmg
	damaged.emit(id, tg.hp)
	if tg.hp <= 0.0:
		_destroy(tg)
		destroyed.emit(id, killer)

func splash(p: Vector3, radius: float, dmg: float, killer: int = 0) -> void:
	for tg in targets:
		if not tg.alive:
			continue
		var c: Vector3 = tg.pos + Vector3(0, tg.radius * 0.55, 0)
		var d := c.distance_to(p)
		var f := 1.0 - clampf((d - tg.radius) / radius, 0.0, 1.0)
		if f > 0.0:
			hit(tg.id, dmg * f, killer)

func _paint_wreck(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			c.material_override = wreck_mat
		_paint_wreck(c)

func _destroy(tg: Target) -> void:
	tg.alive = false
	tg.hp = 0.0
	_paint_wreck(tg.node)
	var sm := CPUParticles3D.new()
	sm.amount = 24
	sm.lifetime = 3.0
	sm.direction = Vector3.UP
	sm.spread = 20.0
	sm.initial_velocity_min = 2.0
	sm.initial_velocity_max = 4.0
	sm.gravity = Vector3(0, 1.0, 0)
	sm.scale_amount_min = 1.5
	sm.scale_amount_max = 3.0
	sm.color = Color(0.1, 0.1, 0.1, 0.7)
	sm.mesh = smoke_mesh
	sm.position = Vector3(0, 2.0, 0)
	sm.local_coords = false
	tg.node.add_child(sm)
	sm.emitting = true

# ---------------------------------------------------------------- запросы и сеть

func get_pos(id: int) -> Vector3:
	return targets[id].pos

# Скорость цели (для баллистического упреждения). Стоячие цели — ноль.
func target_vel(id: int) -> Vector3:
	if id < 0 or id >= targets.size():
		return Vector3.ZERO
	var tg: Target = targets[id]
	if not tg.alive:
		return Vector3.ZERO
	return tg.dir * absf(tg.r_path * tg.omega)

func total() -> int:
	return targets.size()

func alive_count() -> int:
	var n := 0
	for tg in targets:
		if tg.alive:
			n += 1
	return n

func snapshot() -> Array:
	var a := []
	for tg in targets:
		a.append(tg.hp)
	return a

func apply_snapshot(a: Array) -> void:
	for i in mini(a.size(), targets.size()):
		var tg: Target = targets[i]
		tg.hp = float(a[i])
		if tg.hp <= 0.0 and tg.alive:
			_destroy(tg)
			destroyed.emit(i, -1)
