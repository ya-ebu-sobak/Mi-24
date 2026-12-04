extends Node3D
# Наземные цели. Детерминированный спавн по seed, движение — функция общего времени `clock`,
# поэтому у всех клиентов техника едет одинаково, пока синхронизируются только clock и hp
# (у пехоты ещё момент спешивания — в снапшоте aux).
#
# Простая модель бронирования (3 уровня): множитель урона оружия по цели — DMG_FACTOR.
# Танк (HEAVY) не берётся пулемётами и фугасами — только бронебойным, ПТУР (или РПГ пехоты);
# лёгкая техника (LIGHT: БРДМ, ЗСУ, грузовик) берётся всем, но хуже осколочным;
# пехота (SOFT) уязвима для всего.
#
# Для коопа:
#   authority = true  — этот экземпляр сам применяет урон (хост / одиночная игра);
#   authority = false — урон не применяется, а уходит в сигнал damage_requested (клиент шлёт его хосту);
#   snapshot() / apply_snapshot() — состояние для рассылки клиентам (пары hp + aux); set_clock() — синхронизация времени.

const Terrain = preload("res://terrain.gd")

const T55_MODEL := "res://assets/opfor/t-55.glb"

enum Armor { SOFT, LIGHT, HEAVY }
enum Weapon { MG, HE, AP, RPG, ATGM, AC }

# Множители урона: [пехота, лёгкая броня, тяжёлая броня]
const DMG_FACTOR := {
	Weapon.MG: [1.0, 0.5, 0.0],
	Weapon.AC: [1.0, 0.5, 0.0],
	Weapon.HE: [1.0, 0.6, 0.0],
	Weapon.AP: [1.0, 1.0, 0.5],
	Weapon.RPG: [1.0, 1.0, 1.0],
	Weapon.ATGM: [1.0, 1.0, 1.0],
}

signal damaged(id: int, hp: float)
signal destroyed(id: int, killer: int)
signal damage_requested(id: int, dmg: float, killer: int, weapon: int)

const KINDS := {
	"tank": {"hp": 160.0, "radius": 3.2, "speed": 4.0, "armor": Armor.HEAVY, "title": "ТАНК"},
	"brdm": {"hp": 80.0, "radius": 2.4, "speed": 12.0, "armor": Armor.LIGHT, "title": "БРДМ"},
	"aa": {"hp": 70.0, "radius": 2.6, "speed": 8.0, "armor": Armor.LIGHT, "title": "ЗСУ"},
	"truck": {"hp": 60.0, "radius": 2.6, "speed": 9.0, "armor": Armor.LIGHT, "title": "ГРУЗОВИК"},
	"squad": {"hp": 40.0, "radius": 2.2, "speed": 5.5, "armor": Armor.SOFT, "title": "ПЕХОТА"},
}
const PLAN := [["tank", 6], ["brdm", 5], ["aa", 4], ["truck", 8], ["squad", 5]]
const RUN_DIST := 22.0            # сколько метров отходит отряд после спешивания
const BAIL_DIST := 280.0          # ближе этого — пехота спешивается
const BAIL_AGL := 140.0           # и если вертолёт ниже этого

class Target:
	var id := 0
	var kind := "tank"
	var title := ""
	var armor := 0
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
	var truck_id := -1           # пехота: грузовик, в кузове которого едет
	var aux := -1.0              # пехота: clock спешивания; -1 — сидит в кузове
	var dpos := Vector3.ZERO     # пехота: точка спешивания
	var cover := Vector3.ZERO    # пехота: точка, к которой отходит после спешивания

var authority := true
var clock := 0.0
var targets: Array = []
var seed_used := 0
var heli                       # heli.gd, выставляет sim: пехота спешивается, когда вертолёт близко
var wreck_mat: StandardMaterial3D
var smoke_mesh: SphereMesh
var soldier_mesh: BoxMesh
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
	soldier_mesh = BoxMesh.new()
	soldier_mesh.size = Vector3(0.45, 1.5, 0.35)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.33, 0.35, 0.24)
	soldier_mesh.material = sm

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
			tg.title = cfg["title"]
			tg.armor = cfg["armor"]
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
	_link_squads()

# Отряды садятся в первые грузовики (детерминированно — порядок спавна фиксирован).
func _link_squads() -> void:
	var trucks: Array = []
	var squads: Array = []
	for tg in targets:
		if tg.kind == "truck":
			trucks.append(tg.id)
		elif tg.kind == "squad":
			squads.append(tg.id)
	for i in squads.size():
		if i < trucks.size():
			targets[squads[i]].truck_id = trucks[i]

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
	match kind:
		"tank":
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
		"brdm":
			var g2 := Color(0.32 * k, 0.36 * k, 0.22 * k)
			var d2 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(2.4, 1.1, 5.6), Vector3(0, 1.1, 0), g2)        # низкий корпус
			_box(n, Vector3(2.0, 0.7, 2.0), Vector3(0, 1.95, -1.2), g2)    # башенка
			_box(n, Vector3(0.2, 0.2, 1.4), Vector3(0, 2.0, -2.2), d2)     # пулемёт
			for wx in [-1.25, 1.25]:
				for wz in [-1.7, 0.0, 1.7]:
					_box(n, Vector3(0.35, 0.7, 0.7), Vector3(wx, 0.35, wz), d2)  # колёса
		"aa":
			var g3 := Color(0.35 * k, 0.37 * k, 0.26 * k)
			var d3 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(2.4, 0.4, 6.5), Vector3(0, 0.8, 0), d3)        # рама
			_box(n, Vector3(2.4, 1.5, 1.8), Vector3(0, 1.75, -2.2), g3)    # кабина
			_box(n, Vector3(2.5, 1.8, 3.8), Vector3(0, 1.9, 1.2), g3)      # кузов
			_box(n, Vector3(1.6, 0.9, 1.2), Vector3(0, 3.2, 1.0), d3)      # основание ЗУ
			_box(n, Vector3(0.14, 0.14, 3.2), Vector3(-0.3, 3.7, -0.4), d3)  # стволы
			_box(n, Vector3(0.14, 0.14, 3.2), Vector3(0.3, 3.7, -0.4), d3)
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, -2.0), d3)    # колёса
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, 2.2), d3)
		"squad":
			# клин из пяти бойцов; видны только спешившись
			for off in [Vector3.ZERO, Vector3(-1.1, 0, 1.0), Vector3(1.1, 0, 1.0), Vector3(-2.0, 0, 2.0), Vector3(2.0, 0, 2.0)]:
				var s := MeshInstance3D.new()
				s.mesh = soldier_mesh
				s.position = off + Vector3(0, 0.75, 0)
				n.add_child(s)
		_:
			var g4 := Color(0.35 * k, 0.37 * k, 0.26 * k)
			var d4 := Color(0.15 * k, 0.15 * k, 0.12 * k)
			_box(n, Vector3(2.4, 0.4, 6.5), Vector3(0, 0.8, 0), d4)        # рама
			_box(n, Vector3(2.4, 1.5, 1.8), Vector3(0, 1.75, -2.2), g4)    # кабина
			_box(n, Vector3(2.5, 1.8, 3.8), Vector3(0, 1.9, 1.2), g4)      # кузов
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, -2.0), d4)    # колёса
			_box(n, Vector3(2.6, 0.7, 0.7), Vector3(0, 0.35, 2.2), d4)
	return n

# ---------------------------------------------------------------- движение

func _physics_process(dt: float) -> void:
	clock += dt
	for tg in targets:
		if tg.alive:
			_place(tg)

func set_clock(v: float) -> void:
	clock = v

# Позиция на маршруте в произвольный момент t (закрытая форма — нужна пехоте при спешивании).
func _path_pos(tg: Target, t: float) -> Vector3:
	var a := tg.phase + tg.omega * t
	var xz := tg.center + Vector2(cos(a), sin(a)) * tg.r_path
	return Vector3(xz.x, Terrain.height(xz.x, xz.y), xz.y)

func _place(tg: Target) -> void:
	if tg.kind == "squad":
		_place_squad(tg)
		return
	tg.pos = _path_pos(tg, clock)
	if tg.omega != 0.0:
		var a := tg.phase + tg.omega * clock
		var s := signf(tg.omega)
		tg.dir = Vector3(-sin(a) * s, 0.0, cos(a) * s)
	else:
		tg.dir = Vector3(cos(tg.phase), 0.0, sin(tg.phase))
	tg.node.global_transform = Transform3D(Basis.looking_at(tg.dir, Vector3.UP), tg.pos)

# Пехота: едет в кузове грузовика; спешивается, когда машина погибла/подбита или вертолёт
# подошёл близко и низко; после спешивания отходит в заранее выбранную точку (детерминизм
# для коопа — направление фиксировано по id отряда, а не по позиции вертолёта).
func _place_squad(tg: Target) -> void:
	if tg.aux < 0.0 and tg.truck_id >= 0 and tg.truck_id < targets.size():
		var tr: Target = targets[tg.truck_id]
		if not tr.alive or tg.hp < tg.max_hp or _heli_close(tg):
			tg.aux = clock
			tg.dpos = _path_pos(tr, clock) if tr.alive else tr.pos
			var side := Vector2.from_angle(tg.phase)
			tg.cover = tg.dpos + Vector3(side.x, 0, side.y) * RUN_DIST
	if tg.aux < 0.0:
		# в кузове: солдаты спрятаны, отряд считаем у борта грузовика
		tg.node.visible = false
		if tg.truck_id >= 0 and tg.truck_id < targets.size():
			tg.pos = targets[tg.truck_id].pos
		return
	tg.node.visible = true
	var t_run := clock - tg.aux
	var walked := float(KINDS["squad"]["speed"]) * t_run
	var seg := tg.cover - tg.dpos
	var seg_len := seg.length()
	if seg_len < 0.1 or walked >= seg_len:
		tg.pos = tg.cover
	else:
		tg.pos = tg.dpos + seg * (walked / seg_len)
	tg.pos.y = Terrain.height(tg.pos.x, tg.pos.z)
	tg.dir = Vector3(0, 0, -1)
	if heli != null:
		var face: Vector3 = heli.pos - tg.pos
		face.y = 0.0
		if face.length_squared() > 0.001:
			tg.dir = face.normalized()
	tg.node.global_transform = Transform3D(Basis.looking_at(tg.dir, Vector3.UP), tg.pos)

# Пехота спешивается, когда вертолёт близко по горизонтали и низко.
func _heli_close(tg: Target) -> bool:
	if heli == null or heli.is_crashed:
		return false
	var d := Vector2(heli.pos.x - tg.pos.x, heli.pos.z - tg.pos.z).length()
	return d < BAIL_DIST and heli.agl() < BAIL_AGL

# ---------------------------------------------------------------- попадания и урон

# Множитель урона weapon по цели tg (уровни брони).
func armor_factor(tg: Target, weapon: int) -> float:
	var f: Array = DMG_FACTOR.get(weapon, [1.0, 1.0, 1.0])
	return f[tg.armor]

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

# Единая точка нанесения урона (weapon — тип боеприпаса, определяет урон по броне).
# На клиенте урон только запрашивается.
func hit(id: int, dmg: float, killer: int = 0, weapon: int = Weapon.MG) -> void:
	if not authority:
		damage_requested.emit(id, dmg, killer, weapon)
		return
	if id < 0 or id >= targets.size():
		return
	var tg: Target = targets[id]
	if not tg.alive:
		return
	apply_damage(id, dmg * armor_factor(tg, weapon), killer)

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

# Осколочное поле: урон всем целям в радиусе с учётом брони (не пробившие броню — пропускаются).
func splash(p: Vector3, radius: float, dmg: float, killer: int = 0, weapon: int = Weapon.HE) -> void:
	for tg in targets:
		if not tg.alive:
			continue
		var f := armor_factor(tg, weapon)
		if f <= 0.0:
			continue
		var c: Vector3 = tg.pos + Vector3(0, tg.radius * 0.55, 0)
		var d := c.distance_to(p)
		var k := 1.0 - clampf((d - tg.radius) / radius, 0.0, 1.0)
		if k > 0.0:
			apply_damage(tg.id, dmg * f * k, killer)

func _paint_wreck(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			c.material_override = wreck_mat
		_paint_wreck(c)

func _destroy(tg: Target) -> void:
	tg.alive = false
	tg.hp = 0.0
	if tg.kind == "squad":
		tg.node.visible = false
	else:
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

# Скорость цели (для баллистического упреждения). Стоящие цели — ноль.
func target_vel(id: int) -> Vector3:
	if id < 0 or id >= targets.size():
		return Vector3.ZERO
	var tg: Target = targets[id]
	if not tg.alive:
		return Vector3.ZERO
	if tg.kind == "squad":
		if tg.aux < 0.0:
			return Vector3.ZERO
		var seg: Vector3 = tg.cover - tg.dpos
		if float(KINDS["squad"]["speed"]) * (clock - tg.aux) >= seg.length():
			return Vector3.ZERO
		return seg.normalized() * float(KINDS["squad"]["speed"])
	return tg.dir * absf(tg.r_path * tg.omega)

func total() -> int:
	return targets.size()

func alive_count() -> int:
	var n := 0
	for tg in targets:
		if tg.alive:
			n += 1
	return n

# Снапшот: пары [hp, aux] на цель (aux — момент спешивания пехоты, -1 — сидит в кузове).
func snapshot() -> Array:
	var a := []
	for tg in targets:
		a.append(tg.hp)
		a.append(tg.aux)
	return a

func apply_snapshot(a: Array) -> void:
	var n := mini(a.size() / 2, targets.size())
	for i in n:
		var tg: Target = targets[i]
		tg.hp = float(a[i * 2])
		var aux := float(a[i * 2 + 1])
		if aux >= 0.0 and tg.aux < 0.0:
			tg.aux = aux
		if tg.hp <= 0.0 and tg.alive:
			_destroy(tg)
			destroyed.emit(i, -1)
