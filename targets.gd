extends Node3D
# Наземная техника-мишени. Детерминированный спавн по seed.
# Враги едут по дорогам (terrain.gd); когда вертолёт близко (бой) — стоят.
# Наши юниты (друзья, чёрные) ездят по дорогам детерминированно по clock,
# неуязвимы и в списке целей не участвуют.
# ПВО: вражеские танки стреляют заметными трассерами по вертолёту (детерминировано
# по clock и id, поэтому у клиентов визуал совпадает; урон применяет только authority).
#
# Для коопа:
#   authority = true  — этот экземпляр сам применяет урон (хост / одиночная игра);
#   authority = false — урон не применяется, а уходит в сигнал damage_requested (клиент шлёт его хосту);
#   snapshot() / apply_snapshot() — состояние для рассылки клиентам: тройки
#   [hp, road_t, face_dir] на цель; set_clock() — синхронизация времени.

const Terrain = preload("res://terrain.gd")

signal damaged(id: int, hp: float)
signal destroyed(id: int, killer: int)
signal damage_requested(id: int, dmg: float, killer: int)

const GRAVITY := 9.81
const KINDS := {
	"tank": {"hp": 160.0, "radius": 3.2, "speed": 2.8},
	"truck": {"hp": 60.0, "radius": 2.6, "speed": 6.3},
}
const KINDS_RU := {"tank": "танк", "truck": "грузовик"}
const PLAN := [["tank", 8], ["truck", 8]]
const FRIEND_PLAN := ["tank", "truck", "tank", "truck"]   # наши (чёрные) — по дорогам

const ROAD_MIN := 80.0         # не подъезжать к площадке ближе этого
const COMBAT_RADIUS := 1500.0  # вертолёт ближе — цель замирает (ведёт бой)
const AAA_RANGE := 1800.0
const AAA_PERIOD := 1.1        # очередь раз в столько секунд
const AAA_SPEED := 650.0       # скорость трассера, м/с
const AAA_DMG := 14.0
const AAA_MISS := 0.06         # разброс = доля дальности (низкая точность ПВО)

class Target:
	var id := 0
	var kind := "tank"
	var kind_ru := "танк"
	var hp := 100.0
	var max_hp := 100.0
	var radius := 3.0
	var road_idx := 0
	var road_t := 0.0             # дистанция по дороге
	var road_dir := 1.0           # направление езды по дороге (+1/-1)
	var face_dir := 1.0           # куда повёрнут корпус (по движению)
	var aaa_slot := -1            # последняя отработанная очередь ПВО
	var pos := Vector3.ZERO
	var dir := Vector3(0, 0, -1)
	var alive := true
	var node: Node3D

var authority := true
var clock := 0.0
var targets: Array = []
var friends: Array = []        # наши юниты: словари {kind, road_idx, road_t0, road_dir, speed, pos, dir, node}
var seed_used := 0
var heli                       # heli.gd — для «боя» и ПВО (ставит sim.gd)
var terrain := Terrain.new()
var wreck_mat: StandardMaterial3D
var smoke_mesh: SphereMesh
var shots: Array = []          # трассеры ПВО: {p, v, age, node}
var aaa_mesh: BoxMesh
var aaa_mat: StandardMaterial3D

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
	aaa_mesh = BoxMesh.new()
	aaa_mesh.size = Vector3(0.22, 0.22, 8.0)
	aaa_mat = StandardMaterial3D.new()
	aaa_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	aaa_mat.albedo_color = Color(1.0, 0.35, 0.1)
	aaa_mesh.material = aaa_mat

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
			tg.kind_ru = KINDS_RU[kind]
			tg.max_hp = cfg["hp"]
			tg.hp = tg.max_hp
			tg.radius = cfg["radius"]
			tg.road_idx = rng.randi_range(0, terrain.roads().size() - 1)
			var ln := terrain.road_length(tg.road_idx)
			tg.road_t = rng.randf_range(ROAD_MIN, ln - ROAD_MIN)
			tg.road_dir = 1.0 if rng.randf() < 0.5 else -1.0
			tg.face_dir = tg.road_dir
			tg.node = _make_node(kind, rng, false)
			add_child(tg.node)
			targets.append(tg)
			_place(tg)
	# наши юниты: детерминированный пинг-понг по дорогам
	var frng := RandomNumberGenerator.new()
	frng.seed = world_seed + 555
	for i in FRIEND_PLAN.size():
		var kind: String = FRIEND_PLAN[i]
		var f := {
			"kind": kind,
			"road_idx": frng.randi_range(0, terrain.roads().size() - 1),
			"road_t0": frng.randf_range(0.0, 10000.0),
			"road_dir": 1.0 if frng.randf() < 0.5 else -1.0,
			"speed": float(KINDS[kind]["speed"]),
			"pos": Vector3.ZERO,
			"dir": Vector3(0, 0, -1),
			"node": null,
		}
		f["node"] = _make_node(kind, frng, true)
		add_child(f["node"])
		friends.append(f)
		_place_friend(i)

func respawn() -> void:
	for tg in targets:
		tg.node.queue_free()
	for f in friends:
		f["node"].queue_free()
	targets.clear()
	friends.clear()
	for s in shots:
		s["node"].queue_free()
	shots.clear()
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

# friend = true — наши: чёрные; иначе враги: зелёные
func _make_node(kind: String, rng: RandomNumberGenerator, friend: bool) -> Node3D:
	var n := Node3D.new()
	var k := rng.randf_range(0.85, 1.1)
	var g: Color
	var d: Color
	if friend:
		g = Color(0.05 * k, 0.055 * k, 0.06 * k)
		d = Color(0.03 * k, 0.03 * k, 0.035 * k)
	else:
		g = Color(0.13 * k, 0.62 * k, 0.18 * k)
		d = Color(0.06 * k, 0.3 * k, 0.09 * k)
	if kind == "tank":
		_box(n, Vector3(0.8, 0.9, 7.4), Vector3(-1.5, 0.45, 0), d)     # гусеницы
		_box(n, Vector3(0.8, 0.9, 7.4), Vector3(1.5, 0.45, 0), d)
		_box(n, Vector3(3.0, 0.9, 6.8), Vector3(0, 1.0, 0), g)         # корпус
		_box(n, Vector3(2.3, 0.8, 3.0), Vector3(0, 1.85, 0.4), g)      # башня
		_box(n, Vector3(0.2, 0.2, 3.6), Vector3(0, 1.9, -2.2), d)      # ствол
	else:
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
		if not tg.alive:
			continue
		if authority:
			_move(tg, dt)
		_place(tg)
	for i in friends.size():
		_place_friend(i)
	_aaa()
	_update_shots(dt)

func set_clock(v: float) -> void:
	clock = v

# Езда по дороге; в бою (вертолёт близко) стоит. Только authority — road_t правит снапшот.
func _move(tg: Target, dt: float) -> void:
	if _in_combat(tg.pos):
		return
	var ln := terrain.road_length(tg.road_idx)
	tg.road_t += float(KINDS[tg.kind]["speed"]) * dt * tg.road_dir
	if tg.road_t < ROAD_MIN:
		tg.road_t = ROAD_MIN
		tg.road_dir = 1.0
	elif tg.road_t > ln - ROAD_MIN:
		tg.road_t = ln - ROAD_MIN
		tg.road_dir = -1.0
	tg.face_dir = tg.road_dir

# Наши юниты: пинг-понг по дороге, детерминировано по clock (без сети)
func _place_friend(i: int) -> void:
	var f: Dictionary = friends[i]
	var ln := terrain.road_length(f["road_idx"])
	var lo := ROAD_MIN
	var span := ln - 2.0 * ROAD_MIN
	var param: float = f["road_t0"] + clock * float(f["speed"]) * float(f["road_dir"])
	var m := fposmod(param - lo, span * 2.0)
	var road_t := lo + span - absf(m - span)
	var fd: float = (1.0 if m <= span else -1.0) * float(f["road_dir"])
	var rp: Dictionary = terrain.road_point(f["road_idx"], road_t)
	var p: Vector2 = rp["p"]
	f["pos"] = Vector3(p.x, Terrain.surface(p.x, p.y), p.y)
	var d: Vector2 = rp["d"]
	f["dir"] = Vector3(d.x, 0.0, d.y) * fd
	f["node"].global_transform = Transform3D(Basis.looking_at(f["dir"], Vector3.UP), f["pos"])

func _in_combat(p: Vector3) -> bool:
	if heli == null or heli.is_crashed:
		return false
	var dxz := Vector2(heli.pos.x - p.x, heli.pos.z - p.z).length()
	return dxz <= COMBAT_RADIUS

func _place(tg: Target) -> void:
	var rp: Dictionary = terrain.road_point(tg.road_idx, tg.road_t)
	var p: Vector2 = rp["p"]
	tg.pos = Vector3(p.x, Terrain.surface(p.x, p.y), p.y)
	var d: Vector2 = rp["d"]
	tg.dir = Vector3(d.x, 0.0, d.y) * tg.face_dir
	tg.node.global_transform = Transform3D(Basis.looking_at(tg.dir, Vector3.UP), tg.pos)

# ---------------------------------------------------------------- ПВО

# Очереди ПВО детерминированы (clock + id): у клиентов тот же визуал без сети
func _aaa() -> void:
	if heli == null or heli.is_crashed:
		return
	for tg in targets:
		if not tg.alive or tg.kind != "tank":
			continue
		if tg.pos.distance_to(heli.pos) > AAA_RANGE:
			continue
		var slot := int(clock / AAA_PERIOD)
		if slot == tg.aaa_slot:
			continue
		tg.aaa_slot = slot
		var rng := RandomNumberGenerator.new()
		rng.seed = tg.id * 100003 + slot
		_aaa_burst(tg, rng)

func _aaa_burst(tg: Target, rng: RandomNumberGenerator) -> void:
	var origin: Vector3 = tg.pos + Vector3(0, 2.0, 0)
	var tof := origin.distance_to(heli.pos) / AAA_SPEED
	var lead: Vector3 = heli.pos + heli.vel * tof
	for i in 2:
		var miss := origin.distance_to(lead) * AAA_MISS
		var aim := lead + Vector3(rng.randfn(0.0, miss), rng.randfn(0.0, miss * 0.6), rng.randfn(0.0, miss))
		var v := (aim - origin).normalized() * AAA_SPEED
		var node := MeshInstance3D.new()
		node.mesh = aaa_mesh
		add_child(node)
		shots.append({"p": origin, "v": v, "age": 0.0, "node": node})

func _update_shots(dt: float) -> void:
	for i in range(shots.size() - 1, -1, -1):
		var s: Dictionary = shots[i]
		s["age"] = float(s["age"]) + dt
		var v: Vector3 = s["v"]
		v.y -= GRAVITY * 0.25 * dt
		s["v"] = v
		var p: Vector3 = s["p"]
		var np: Vector3 = p + v * dt
		s["p"] = np
		var node: MeshInstance3D = s["node"]
		var nv := v.normalized()
		var upv := Vector3.UP if absf(nv.y) < 0.99 else Vector3.RIGHT
		node.global_transform = Transform3D(Basis.looking_at(nv, upv), np)
		# попадание в вертолёт: отрезок кадра против сферы r=6 вокруг центра
		var hit := false
		if heli != null and not heli.is_crashed:
			var ab := np - p
			var l2 := ab.length_squared()
			var t := 0.0 if l2 < 0.000001 else clampf((heli.pos - p).dot(ab) / l2, 0.0, 1.0)
			if p.lerp(np, t).distance_to(heli.pos) <= 6.0:
				hit = true
				if authority:
					heli.hit(AAA_DMG)
		if hit or float(s["age"]) > 5.0 or np.y <= Terrain.height(np.x, np.z) + 0.2:
			node.queue_free()
			shots.remove_at(i)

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

func _destroy(tg: Target) -> void:
	tg.alive = false
	tg.hp = 0.0
	for c in tg.node.get_children():
		if c is MeshInstance3D:
			c.material_override = wreck_mat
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

func kind_of(id: int) -> String:
	if id < 0 or id >= targets.size():
		return ""
	return targets[id].kind_ru

# Скорость цели (для баллистического упреждения). Стоящие в бою цели — ноль.
func target_vel(id: int) -> Vector3:
	if id < 0 or id >= targets.size():
		return Vector3.ZERO
	var tg: Target = targets[id]
	if not tg.alive or _in_combat(tg.pos):
		return Vector3.ZERO
	return tg.dir * float(KINDS[tg.kind]["speed"])

func total() -> int:
	return targets.size()

func alive_count() -> int:
	var n := 0
	for tg in targets:
		if tg.alive:
			n += 1
	return n

# Тройки [hp, road_t, face_dir] на цель
func snapshot() -> Array:
	var a := []
	for tg in targets:
		a.append(tg.hp)
		a.append(tg.road_t)
		a.append(tg.face_dir)
	return a

func apply_snapshot(a: Array) -> void:
	var n := mini(int(a.size() / 3), targets.size())
	for i in n:
		var tg: Target = targets[i]
		tg.hp = float(a[i * 3])
		tg.road_t = float(a[i * 3 + 1])
		tg.face_dir = float(a[i * 3 + 2])
		_place(tg)
		if tg.hp <= 0.0 and tg.alive:
			_destroy(tg)
			destroyed.emit(i, -1)
