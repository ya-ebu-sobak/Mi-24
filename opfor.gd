extends Node3D
# Огонь противника по вертолёту. Авторитарный модуль: шагается только там, где шагается sim
# (хост/соло, sim.step); на клиенте — только визуал по reliable-событиям net.gd
# ("g" — пуля, "o" — снаряд/граната), а урон вертолёта и так приходит в снапшоте (dg).
#
# Вооружение целей (типы и броня — в targets.gd):
#   танк   — пулемёт + пушка (бронебойный снаряд по предсказанной точке);
#   БРДМ   — пулемёт;
#   ЗСУ    — зенитная автоматическая пушка (очереди, главная угроза);
#   пехота — автоматы (спешившись, по низко летящему) и РПГ (по медленному и низкому).
#
# Использование: opfor.heli = heli; opfor.targets = targets; opfor.weapons = weapons;
# opfor.step(dt) — на авторитете, opfor.step_visuals(dt) — на клиенте.

signal fired_bullet(pos: Vector3, vel: Vector3)
signal fired_rocket(pos: Vector3, vel: Vector3, dir: Vector3)

const Terrain = preload("res://terrain.gd")

const GRAVITY := 9.81
const HELI_RADIUS := 4.0          # сфера вертолёта для вражеских пуль
const BULLET_LIFE := 3.0
const ROCKET_LIFE := 10.0

# пулемёт (танк, БРДМ)
const MG_RANGE := 850.0
const MG_SPEED := 800.0
const MG_BURST := 5
const MG_TEMPO := 0.11            # темп внутри очереди, с
const MG_INTERVAL := 2.4          # пауза между очередями, с
const MG_SPREAD := 0.02
const MG_DMG := 6.0               # урон узлу вертолёта за попадание
# зенитка ЗСУ
const AC_RANGE := 1500.0
const AC_SPEED := 950.0
const AC_BURST := 8
const AC_TEMPO := 0.08
const AC_INTERVAL := 2.8
const AC_SPREAD := 0.028
const AC_DMG := 13.0
# пушка танка
const CANNON_RANGE := 2400.0
const CANNON_SPEED := 700.0
const CANNON_INTERVAL := 6.0
const CANNON_DMG := 130.0
const CANNON_R := 9.0
# пехота
const AK_RANGE := 380.0
const AK_AGL_MAX := 250.0
const AK_BURST := 4
const AK_TEMPO := 0.13
const AK_INTERVAL := 2.8
const AK_SPREAD := 0.035
const AK_DMG := 4.0
const RPG_RANGE := 340.0
const RPG_AGL_MAX := 220.0
const RPG_VEL_MAX := 45.0         # РПГ берёт только медленный вертолёт
const RPG_INTERVAL := 8.0
const RPG_SPEED := 130.0
const RPG_DMG := 90.0
const RPG_R := 7.0

class Bullet:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var dmg := 0.0
	var local := true
	var node: MeshInstance3D

class Rocket:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var dmg := 0.0
	var r := 6.0
	var local := true
	var node: Node3D

var heli
var targets
var weapons                       # weapons.gd: визуал взрывов (_explode без урона себе)
var rng := RandomNumberGenerator.new()
var cd := {}                      # id цели -> {ключ оружия -> {cd, left}}
var bullets: Array = []
var rockets: Array = []
var tracer_mesh: BoxMesh
var rocket_mesh: CylinderMesh
var puff_mesh: SphereMesh

func _ready() -> void:
	rng.randomize()
	tracer_mesh = BoxMesh.new()
	tracer_mesh.size = Vector3(0.07, 0.07, 3.0)
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(1.0, 0.5, 0.3)
	tracer_mesh.material = tm
	rocket_mesh = CylinderMesh.new()
	rocket_mesh.top_radius = 0.08
	rocket_mesh.bottom_radius = 0.08
	rocket_mesh.height = 1.2
	rocket_mesh.radial_segments = 6
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color("5a5f50")
	rocket_mesh.material = rm
	puff_mesh = SphereMesh.new()
	puff_mesh.radius = 0.5
	puff_mesh.height = 1.0
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3
	var pm := StandardMaterial3D.new()
	pm.vertex_color_use_as_albedo = true
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.roughness = 1.0
	puff_mesh.material = pm

# ---------------------------------------------------------------- шаг

func step(dt: float) -> void:
	_ai(dt)
	_update_bullets(dt)
	_update_rockets(dt)

func step_visuals(dt: float) -> void:
	_update_bullets(dt)
	_update_rockets(dt)

# ---------------------------------------------------------------- ИИ

func _ai(dt: float) -> void:
	if heli == null or targets == null or heli.is_crashed:
		return
	for tg in targets.targets:
		if not tg.alive:
			continue
		match tg.kind:
			"tank":
				_mg_ai(tg, dt, "mg", MG_RANGE, MG_BURST, MG_TEMPO, MG_INTERVAL, MG_SPREAD, MG_SPEED, MG_DMG)
				_cannon_ai(tg, dt)
			"brdm":
				_mg_ai(tg, dt, "mg", MG_RANGE * 0.85, MG_BURST, MG_TEMPO, MG_INTERVAL, MG_SPREAD, MG_SPEED, MG_DMG)
			"aa":
				_mg_ai(tg, dt, "ac", AC_RANGE, AC_BURST, AC_TEMPO, AC_INTERVAL, AC_SPREAD, AC_SPEED, AC_DMG)
			"squad":
				if tg.aux >= 0.0:
					_mg_ai(tg, dt, "ak", AK_RANGE, AK_BURST, AK_TEMPO, AK_INTERVAL, AK_SPREAD, MG_SPEED, AK_DMG, AK_AGL_MAX)
					_rpg_ai(tg, dt)

# Очередь из пулемёта/автомата/зенитки: tracers с упреждением и разбросом.
func _mg_ai(tg, dt: float, key: String, r_max: float, burst: int, tempo: float, interval: float,
		spread: float, speed: float, dmg: float, agl_max := -1.0) -> void:
	var st := _slot(tg, key)
	st["cd"] -= dt
	var to_heli: Vector3 = heli.pos - tg.pos
	if to_heli.length() > r_max or (agl_max > 0.0 and heli.agl() > agl_max):
		st["left"] = 0
		return
	if st["cd"] > 0.0:
		return
	if st["left"] <= 0:
		st["left"] = burst
	var muzzle: Vector3 = tg.pos + Vector3(0, 1.7, 0)
	var dir: Vector3 = (heli.pos + heli.vel * (to_heli.length() / speed) - muzzle).normalized()
	dir = (dir + Vector3(rng.randfn(0.0, spread), rng.randfn(0.0, spread), rng.randfn(0.0, spread))).normalized()
	var vel := dir * speed
	spawn_bullet(muzzle, vel, true, dmg)
	fired_bullet.emit(muzzle, vel)
	st["left"] -= 1
	st["cd"] = tempo if st["left"] > 0 else interval * rng.randf_range(0.8, 1.3)

# Пушка танка: одиночный бронебойный снаряд с упреждением.
func _cannon_ai(tg, dt: float) -> void:
	var st := _slot(tg, "cn")
	st["cd"] -= dt
	var to_heli: Vector3 = heli.pos - tg.pos
	if to_heli.length() > CANNON_RANGE or st["cd"] > 0.0:
		return
	st["cd"] = CANNON_INTERVAL * rng.randf_range(0.85, 1.2)
	var muzzle: Vector3 = tg.pos + Vector3(0, 2.4, 0)
	var dir: Vector3 = (heli.pos + heli.vel * (to_heli.length() / CANNON_SPEED) - muzzle).normalized()
	spawn_rocket(muzzle, dir * CANNON_SPEED, true, CANNON_DMG, CANNON_R)
	fired_rocket.emit(muzzle, dir * CANNON_SPEED, dir)

# РПГ пехоты: только спешившийся отряд, по медленному и низко летящему вертолёту.
func _rpg_ai(tg, dt: float) -> void:
	var st := _slot(tg, "rpg")
	st["cd"] -= dt
	var to_heli: Vector3 = heli.pos - tg.pos
	if to_heli.length() > RPG_RANGE or st["cd"] > 0.0:
		return
	if heli.vel.length() > RPG_VEL_MAX or heli.agl() > RPG_AGL_MAX:
		return
	st["cd"] = RPG_INTERVAL * rng.randf_range(0.8, 1.3)
	var muzzle: Vector3 = tg.pos + Vector3(0, 1.5, 0)
	var dir: Vector3 = (heli.pos + heli.vel * (to_heli.length() / RPG_SPEED) - muzzle).normalized()
	spawn_rocket(muzzle, dir * RPG_SPEED, true, RPG_DMG, RPG_R)
	fired_rocket.emit(muzzle, dir * RPG_SPEED, dir)

func _slot(tg, key: String) -> Dictionary:
	var m: Dictionary = cd.get_or_add(tg.id, {})
	if not m.has(key):
		m[key] = {"cd": rng.randf_range(0.5, 2.5), "left": 0}
	return m[key]

# ---------------------------------------------------------------- пули и снаряды

func spawn_bullet(bpos: Vector3, bvel: Vector3, local: bool = true, dmg: float = 0.0) -> Bullet:
	var b := Bullet.new()
	b.pos = bpos
	b.vel = bvel
	b.local = local
	b.dmg = dmg
	b.node = MeshInstance3D.new()
	b.node.mesh = tracer_mesh
	add_child(b.node)
	_orient_bullet(b)
	bullets.append(b)
	return b

func spawn_rocket(rpos: Vector3, rvel: Vector3, local: bool = true, dmg: float = 0.0, r: float = RPG_R) -> Rocket:
	var rk := Rocket.new()
	rk.pos = rpos
	rk.vel = rvel
	rk.local = local
	rk.dmg = dmg
	rk.r = r
	rk.node = Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = rocket_mesh
	body.rotation.x = PI / 2.0
	rk.node.add_child(body)
	add_child(rk.node)
	_orient_rocket(rk)
	rockets.append(rk)
	return rk

func _orient_bullet(b: Bullet) -> void:
	var d := b.vel.normalized()
	var upv := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	b.node.global_transform = Transform3D(Basis.looking_at(d, upv), b.pos)

func _orient_rocket(rk: Rocket) -> void:
	var d := rk.vel.normalized()
	var upv := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	rk.node.global_transform = Transform3D(Basis.looking_at(d, upv), rk.pos)

# Ближайшая к точке p точка отрезка a→b.
func _closest(a: Vector3, b: Vector3, p: Vector3) -> Vector3:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 0.000001:
		return a
	return a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0)

func _update_bullets(dt: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b: Bullet = bullets[i]
		b.age += dt
		var prev := b.pos
		b.pos += b.vel * dt
		var dead := b.age > BULLET_LIFE
		if not dead and b.local and heli != null and not heli.is_crashed:
			var q := _closest(prev, b.pos, heli.pos)
			if q.distance_to(heli.pos) <= HELI_RADIUS:
				var lp: Vector3 = heli.rot.inverse() * (q - heli.pos)
				heli.dmg.hit_near(lp, 2.5, b.dmg)
				_spark(q)
				dead = true
		if dead:
			if b.node:
				b.node.queue_free()
			bullets.remove_at(i)
		else:
			_orient_bullet(b)

func _update_rockets(dt: float) -> void:
	for i in range(rockets.size() - 1, -1, -1):
		var rk: Rocket = rockets[i]
		rk.age += dt
		rk.vel.y -= GRAVITY * 0.2 * dt
		var prev := rk.pos
		rk.pos += rk.vel * dt
		var hit_p := Vector3.ZERO
		var hit_heli := false
		if rk.local and heli != null and not heli.is_crashed:
			var q := _closest(prev, rk.pos, heli.pos)
			if q.distance_to(heli.pos) <= rk.r:
				var lp: Vector3 = heli.rot.inverse() * (q - heli.pos)
				heli.dmg.hit_near(lp, rk.r * 1.4, rk.dmg)
				hit_p = q
				hit_heli = true
		var hit_ground := false
		if not hit_heli and rk.pos.y <= Terrain.height(rk.pos.x, rk.pos.z):
			hit_p = Vector3(rk.pos.x, Terrain.height(rk.pos.x, rk.pos.z), rk.pos.z)
			hit_ground = true
		if hit_heli or hit_ground:
			if weapons != null:
				weapons._explode(hit_p, 0.9 if rk.dmg <= RPG_DMG else 1.2, false)
			rk.node.queue_free()
			rockets.remove_at(i)
			continue
		if rk.age > ROCKET_LIFE or absf(rk.pos.x) > 4500.0 or absf(rk.pos.z) > 4500.0:
			rk.node.queue_free()
			rockets.remove_at(i)
			continue
		_orient_rocket(rk)

func _spark(p: Vector3) -> void:
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.explosiveness = 1.0
	d.amount = 5
	d.lifetime = 0.5
	d.direction = Vector3.UP
	d.spread = 60.0
	d.initial_velocity_min = 2.0
	d.initial_velocity_max = 5.0
	d.gravity = Vector3(0, -6.0, 0)
	d.scale_amount_min = 0.3
	d.scale_amount_max = 0.7
	d.color = Color(0.9, 0.7, 0.4, 0.85)
	d.mesh = puff_mesh
	add_child(d)
	d.global_position = p
	d.emitting = true
	get_tree().create_timer(0.7).timeout.connect(d.queue_free)
