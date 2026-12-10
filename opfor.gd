extends Node3D
# Огонь наземных юнитов (полки обеих сторон — в targets.gd). Авторитарный модуль: шагается
# только там, где шагается sim (хост/соло, sim.step); на клиенте — только визуал
# по reliable-событиям net.gd ("g" — пуля, "o" — снаряд/граната), а урон приходит в снапшоте.
#
# Полки воюют друг с другом: техника и спешенная пехота стреляют по ближайшей открытой
# наземной цели противника (пули — по всем, пушка танка и РПГ — только по броне);
# снаряды союзников вертолёт игрока не задевают (friendly). Противник, кроме того,
# стреляет по вертолёту.
#
# Вооружение целей (типы и броня — в targets.gd):
#   танк   — пулемёт + пушка (бронебойный снаряд по предсказанной точке);
#   БРДМ   — пулемёт;
#   ЗСУ    — зенитная автоматическая пушка (очереди, главная угроза);
#   пехота — автоматы и РПГ (по вертолёту — низко летящему; по наземной броне — всегда);
#   артиллерия — навесной огонь по якорю вражеского полка: далеко, неточно и редко.
#
# Использование: opfor.heli = heli; opfor.targets = targets; opfor.weapons = weapons;
# opfor.step(dt) — на авторитете, opfor.step_visuals(dt) — на клиенте.

signal fired_bullet(pos: Vector3, vel: Vector3)
signal fired_rocket(pos: Vector3, vel: Vector3, dir: Vector3, power: float)
signal sonic_crack(pos: Vector3)          # снаряд врага пролетел рядом — баллистический щелчок

const Terrain = preload("res://terrain.gd")

const GRAVITY := 9.81
const VIS_DIST := 2000.0          # дальше от игрока трассеры/снаряды без визуального узла (не видно)
const VIS_DIST2 := VIS_DIST * VIS_DIST
const AI_FAR := 2200.0            # дальше от игрока ИИ юнита тикает редко (AI_FAR_TICK)
const AI_FAR2 := AI_FAR * AI_FAR
const AI_FAR_TICK := 0.2          # период редкого тика ИИ, с (темп огня сохраняется накоплением dt)
const FX_DIST := 2500.0           # дальше от игрока искры не создаются
const FX_DIST2 := FX_DIST * FX_DIST
const HELI_RADIUS := 4.0          # сфера вертолёта для вражеских пуль
const SNAP_RADIUS := 18.0         # ближе этого пролёт снаряда врага слышен щелчком
const BULLET_LIFE := 1.6
const ROCKET_LIFE := 10.0

# пулемёт (танк, БРДМ)
const MG_RANGE := 850.0
const MG_SPEED := 800.0
const MG_BURST := 5
const MG_TEMPO := 0.11            # темп внутри очереди, с
const MG_INTERVAL := 2.4          # пауза между очередями, с
const MG_SPREAD := 0.06            # ПВО заметно, но промахивается вдвое чаще (волна 3)
const MG_DMG := 6.0               # урон узлу вертолёта за попадание
# зенитка ЗСУ
const AC_RANGE := 1200.0
const AC_SPEED := 950.0
const AC_BURST := 8
const AC_TEMPO := 0.08
const AC_INTERVAL := 2.8
const AC_SPREAD := 0.08
const AC_DMG := 10.0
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
const AK_SPREAD := 0.10
const AK_DMG := 4.0
const RPG_RANGE := 340.0
const RPG_AGL_MAX := 220.0
const RPG_VEL_MAX := 45.0         # РПГ берёт только медленный вертолёт
const RPG_INTERVAL := 8.0
const RPG_SPEED := 130.0
const RPG_DMG := 90.0
const RPG_R := 7.0
# наземный бой полков (обе стороны, по открытой наземной цели)
const GROUND_DMG := 8.0           # урон пули по наземной цели
const GROUND_MG_INTERVAL := 4.5   # пауза между очередями пулемётов по земле, с
const GROUND_MG_BURST := 4
const AK_G_INTERVAL := 3.5
const AK_G_BURST := 3
const RPG_G_INTERVAL := 9.0
const RPG_G_RANGE := 340.0
# артиллерия: далеко, неточно и редко
const ARTY_RANGE := 6000.0
const ARTY_MIN := 1200.0
const ARTY_INTERVAL := 32.0
const ARTY_SPEED_H := 260.0       # горизонтальная скорость снаряда, м/с
const ARTY_CEP := 90.0            # круговое вероятное отклонение, м
const ARTY_DMG := 130.0
const ARTY_R := 22.0

# обзор: юнит стреляет по вертолёту, только заметив его (дальность, рельеф, время реакции)
const SPOT := {"tank": 1300.0, "brdm": 1500.0, "aa": 1600.0, "squad": 700.0}   # дальность обнаружения, м
const REACT_MIN := 1.5            # время от первого контакта до первого выстрела, с (у каждого своё)
const REACT_MAX := 3.5
const MEMORY := 1.5               # сколько ещё стреляют после потери цели из виду, с
const LEAD_K := 0.8               # недоупреждение: на манёвренной цели промахиваются
const TRACK_TIME := 3.0           # за столько секунд слежения точность выходит на максимум
const AIM_BAD := 2.0              # множитель разброса в момент первого выстрела (к 1.0 к концу слежения)
const CANNON_SPREAD := 0.012
const RPG_SPREAD := 0.015

# Турели техники: ограниченная скорость поворота — вблизи быстрый вертолёт
# уходит из-под стволов, пулемёты не успевают довернуть (пехота целится мгновенно).
const TURRET_TRACK := 0.9         # рад/с — скорость поворота турелей/пулемётов техники
# Пристрелка ПВО: начальная точность втрое хуже, с каждым выстрелом растёт,
# максимум примерно за 30 секунд непрерывной стрельбы, без огня — спадает.
const SPREAD_BAD := 3.0           # множитель разброса до пристрелки
const ZERO_TIME := 30.0           # секунд стрельбы до максимальной точности
const ZERO_COOL := 45.0           # за столько секунд без огня пристрелка спадает до нуля
const ZERO_REST := 1.5            # пауза после выстрела, после которой начинается спад

class Bullet:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var dmg := 0.0
	var local := true
	var g_id := -1               # наземная цель (бой полков); -1 — пуля по вертолёту
	var friendly := false        # пуля союзников — не трогает вертолёт игрока
	var snapped := false         # щелчок пролёта уже сыгран
	var node: MeshInstance3D

class Rocket:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var dmg := 0.0
	var r := 6.0
	var local := true
	var life := ROCKET_LIFE
	var bound := 4500.0
	var power := 0.0             # сила визуального взрыва (передаётся по сети, ×10)
	var g_id := -1               # наземная цель; -1 — снаряд по вертолёту
	var g_dmg := 0.0             # урон осколочного поля в точке падения (0 — нет)
	var g_weapon := 0            # тип боеприпаса осколочного поля (броня — targets.gd)
	var friendly := false        # снаряд союзников — не трогает вертолёт игрока
	var snapped := false         # щелчок пролёта уже сыгран
	var node: Node3D

var heli
var targets
var weapons                       # weapons.gd: визуал взрывов (_explode без урона себе)
var rng := RandomNumberGenerator.new()
var cd := {}                      # id цели -> {ключ оружия -> {cd, left}}
var ai_acc := {}                  # id цели -> накопитель dt для редкого тика ИИ вдали от игрока (LOD)
var ammo_factor := {}             # uid цели -> 0..1 остаток б/к полка (campaign.gd, шаг 2); пусто — полный
var shots := {}                   # uid цели -> {b, r} выстрелов за вылет (только местная стрельба ИИ)
var bullets: Array = []
var _fx_live := 0                 # число живых искр (лимит)
var sight := {}                   # id цели -> {t, cd, vis, react}: обнаружение вертолёта
var zeroing := {}                 # id цели -> {z, ft}: пристрелка ПВО (z — накопленное время огня)
var _aim_k := 1.0                 # множитель разброса текущего юнита (растёт, пока цель не отслежена)
var rockets: Array = []
var tracer_mesh: BoxMesh
var rocket_mesh: CylinderMesh
var puff_mesh: SphereMesh

func _ready() -> void:
	rng.randomize()
	tracer_mesh = BoxMesh.new()
	tracer_mesh.size = Vector3(0.2, 0.2, 7.0)   # трассеры ПВО заметны из кабины (волна 3)
	var tm := StandardMaterial3D.new()
	tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tm.albedo_color = Color(1.0, 0.35, 0.15)
	tm.emission_enabled = true
	tm.emission = Color(1.0, 0.35, 0.15)
	tm.emission_energy_multiplier = 2.0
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
	if targets == null:
		return
	var heli_ok: bool = heli != null and not heli.is_crashed
	if not heli_ok and not sight.is_empty():
		sight.clear()
	for tg in targets.targets:
		if not tg.alive:
			continue
		# LOD: вдали от игрока ИИ тикает 5 раз/с с накопленным dt — темп огня тот же,
		# но проверок дальностей и выбора целей в ~12 раз меньше
		var udt := dt
		if heli_ok:
			var dx: float = tg.pos.x - heli.pos.x
			var dz: float = tg.pos.z - heli.pos.z
			if dx * dx + dz * dz > AI_FAR2:
				var acc: float = ai_acc.get(tg.id, rng.randf() * AI_FAR_TICK) + dt
				if acc < AI_FAR_TICK:
					ai_acc[tg.id] = acc
					continue
				ai_acc[tg.id] = 0.0
				udt = acc
		# боезапас полка (шаг 2): темп огня растёт по мере истощения пула, пустой — молчит
		var f: float = ammo_factor.get(tg.uid, 1.0)
		if f <= 0.01:
			continue
		var tempo_k: float = 1.0 / f
		# по вертолёту стреляет только противник; союзники воюют только на земле
		var vs_heli: bool = heli_ok and targets.is_foe(tg.id)
		_aim_k = 1.0
		if vs_heli:
			_zero_cool(tg, udt)   # без огня пристрелка постепенно спадает
			var k := _awareness(tg, udt)
			if k < 0.0:
				vs_heli = false   # вертолёта не видят (далеко, за рельефом или ещё не среагировали)
			else:
				_aim_k = k
		match tg.kind:
			"tank":
				if vs_heli:
					_mg_ai(tg, udt, "mg", MG_RANGE, MG_BURST, MG_TEMPO * tempo_k, MG_INTERVAL * tempo_k, MG_SPREAD, MG_SPEED, MG_DMG, -1.0, true, (MG_BURST * MG_TEMPO + MG_INTERVAL) / MG_BURST)
					_cannon_ai(tg, udt, tempo_k)
				_ground_mg(tg, udt, "gmg", GROUND_MG_BURST, MG_TEMPO * tempo_k, GROUND_MG_INTERVAL * tempo_k, MG_SPREAD, MG_SPEED)
				_ground_cannon(tg, udt, tempo_k)
			"brdm":
				if vs_heli:
					_mg_ai(tg, udt, "mg", MG_RANGE * 0.85, MG_BURST, MG_TEMPO * tempo_k, MG_INTERVAL * tempo_k, MG_SPREAD, MG_SPEED, MG_DMG, -1.0, true, (MG_BURST * MG_TEMPO + MG_INTERVAL) / MG_BURST)
				_ground_mg(tg, udt, "gmg", GROUND_MG_BURST, MG_TEMPO * tempo_k, GROUND_MG_INTERVAL * tempo_k, MG_SPREAD, MG_SPEED)
			"aa":
				if vs_heli:
					_mg_ai(tg, udt, "ac", AC_RANGE, AC_BURST, AC_TEMPO * tempo_k, AC_INTERVAL * tempo_k, AC_SPREAD, AC_SPEED, AC_DMG, -1.0, true, (AC_BURST * AC_TEMPO + AC_INTERVAL) / AC_BURST)
				_ground_mg(tg, udt, "gmg", AC_BURST, AC_TEMPO * tempo_k, GROUND_MG_INTERVAL * tempo_k, AC_SPREAD, AC_SPEED)
			"squad":
				if not targets.is_exposed(tg):
					continue
				if vs_heli:
					_mg_ai(tg, udt, "ak", AK_RANGE, AK_BURST, AK_TEMPO * tempo_k, AK_INTERVAL * tempo_k, AK_SPREAD, MG_SPEED, AK_DMG, AK_AGL_MAX)
					_rpg_ai(tg, udt, tempo_k)
				_ground_mg(tg, udt, "gak", AK_G_BURST, AK_TEMPO * tempo_k, AK_G_INTERVAL * tempo_k, AK_SPREAD, MG_SPEED)
				_ground_rpg(tg, udt, tempo_k)
			"arty":
				_arty_ai(tg, udt, tempo_k)

# Обнаружение вертолёта юнитом: проверка видимости 4 раза/с, затем время реакции.
# Возвращает множитель разброса (2 → 1 по мере слежения) или -1, если стрелять рано/нечем.
func _awareness(tg, dt: float) -> float:
	var s: Dictionary = sight.get_or_add(tg.id, {"t": 0.0, "cd": rng.randf() * 0.25, "vis": false,
			"react": rng.randf_range(REACT_MIN, REACT_MAX)})
	s["cd"] -= dt
	if s["cd"] <= 0.0:
		s["cd"] = 0.25
		s["vis"] = _can_see(tg)
		if not s["vis"]:
			s["t"] = minf(s["t"], s["react"] + MEMORY)
	if s["vis"]:
		s["t"] = minf(s["t"] + dt, s["react"] + TRACK_TIME)
	else:
		s["t"] = maxf(s["t"] - dt, 0.0)
	if s["t"] < s["react"]:
		return -1.0
	return lerpf(AIM_BAD, 1.0, clampf((s["t"] - s["react"]) / TRACK_TIME, 0.0, 1.0))

func _can_see(tg) -> bool:
	var eye: Vector3 = tg.pos + Vector3(0, 2.2, 0)
	var to: Vector3 = heli.pos - eye
	if to.length() > float(SPOT.get(tg.kind, 800.0)):
		return false
	for i in range(1, 8):   # рельеф между юнитом и вертолётом закрывает обзор
		var p: Vector3 = eye + to * (float(i) / 8.0)
		if p.y < Terrain.surface(p.x, p.z) + 1.0:
			return false
	return true

# Очередь из пулемёта/автомата/зенитки: tracers с упреждением и разбросом.
# tracked — турель техники: поворот с ограниченной скоростью + пристрелка (ПВО);
# пехота целится мгновенно.
func _mg_ai(tg, dt: float, key: String, r_max: float, burst: int, tempo: float, interval: float,
		spread: float, speed: float, dmg: float, agl_max := -1.0, tracked := false,
		zero_gain := 0.0) -> void:
	var st := _slot(tg, key)
	st["cd"] -= dt
	var to_heli: Vector3 = heli.pos - tg.pos
	if to_heli.length() > r_max or (agl_max > 0.0 and heli.agl() > agl_max):
		st["left"] = 0
		return
	var muzzle: Vector3 = tg.pos + Vector3(0, 1.7, 0)
	var desired: Vector3 = (heli.pos + heli.vel * (to_heli.length() / speed) * LEAD_K - muzzle).normalized()
	var aim_dir := desired
	var zmul := 1.0
	if tracked:
		# турель доворачивается непрерывно (каждый тик), с ограниченной скоростью
		aim_dir = _track(st, desired, dt)
		zmul = _zero_mul(tg)
	if st["cd"] > 0.0:
		return
	if st["left"] <= 0:
		st["left"] = burst
	var sp := spread * _aim_k * zmul
	dir_shot(aim_dir, sp, speed, muzzle, dmg)
	_count(tg)
	if tracked:
		_zero_shot(tg, zero_gain)
	st["left"] -= 1
	st["cd"] = tempo if st["left"] > 0 else interval * rng.randf_range(0.8, 1.3)

# Выстрел из ствола вдоль aim_dir с гауссовым разбросом sp.
func dir_shot(aim_dir: Vector3, sp: float, speed: float, muzzle: Vector3, dmg: float) -> void:
	var dir: Vector3 = (aim_dir + Vector3(rng.randfn(0.0, sp), rng.randfn(0.0, sp), rng.randfn(0.0, sp))).normalized()
	var vel := dir * speed
	spawn_bullet(muzzle, vel, true, dmg)
	fired_bullet.emit(muzzle, vel)

# Поворот турели к желаемому направлению с ограниченной скоростью (рад/с).
func _track(st: Dictionary, desired: Vector3, dt: float) -> Vector3:
	var cur: Vector3 = st.get("aim", desired)
	var ang := cur.angle_to(desired)
	if ang > 0.0001:
		cur = cur.slerp(desired, minf(1.0, TURRET_TRACK * dt / ang))
	st["aim"] = cur
	return cur

# Множитель разброса по пристрелке: SPREAD_BAD в начале, 1.0 после ZERO_TIME огня.
func _zero_mul(tg) -> float:
	var z: Dictionary = zeroing.get_or_add(tg.id, {"z": 0.0, "ft": 0.0})
	return lerpf(SPREAD_BAD, 1.0, clampf(float(z["z"]) / ZERO_TIME, 0.0, 1.0))

# Выстрел улучшает пристрелку (gain — средний интервал между выстрелами этого ствола).
func _zero_shot(tg, gain: float) -> void:
	var z: Dictionary = zeroing.get_or_add(tg.id, {"z": 0.0, "ft": 0.0})
	z["z"] = minf(ZERO_TIME, float(z["z"]) + gain)
	z["ft"] = 0.0

# Спад пристрелки, если ствол молчит (в _ai, раз в тик юнита).
func _zero_cool(tg, dt: float) -> void:
	if not zeroing.has(tg.id):
		return
	var z: Dictionary = zeroing[tg.id]
	z["ft"] = float(z["ft"]) + dt
	if float(z["ft"]) > ZERO_REST:
		z["z"] = maxf(0.0, float(z["z"]) - dt * ZERO_TIME / ZERO_COOL)

# Пушка танка: одиночный бронебойный снаряд с упреждением.
func _cannon_ai(tg, dt: float, tempo_k: float = 1.0) -> void:
	var st := _slot(tg, "cn")
	st["cd"] -= dt
	var to_heli: Vector3 = heli.pos - tg.pos
	if to_heli.length() > CANNON_RANGE:
		return
	# ствол доворачивается непрерывно, с ограниченной скоростью
	var muzzle: Vector3 = tg.pos + Vector3(0, 2.4, 0)
	var desired: Vector3 = (heli.pos + heli.vel * (to_heli.length() / CANNON_SPEED) * LEAD_K - muzzle).normalized()
	var aim_dir := _track(st, desired, dt)
	if st["cd"] > 0.0:
		return
	st["cd"] = CANNON_INTERVAL * tempo_k * rng.randf_range(0.85, 1.2)
	var csp := CANNON_SPREAD * _aim_k * _zero_mul(tg)
	_zero_shot(tg, CANNON_INTERVAL)
	var dir: Vector3 = (aim_dir + Vector3(rng.randfn(0.0, csp), rng.randfn(0.0, csp), rng.randfn(0.0, csp))).normalized()
	spawn_rocket(muzzle, dir * CANNON_SPEED, true, CANNON_DMG, CANNON_R)
	fired_rocket.emit(muzzle, dir * CANNON_SPEED, dir, 1.2)
	_count(tg, true)

# РПГ пехоты: только спешившийся отряд, по медленному и низко летящему вертолёту.
func _rpg_ai(tg, dt: float, tempo_k: float = 1.0) -> void:
	var st := _slot(tg, "rpg")
	st["cd"] -= dt
	var to_heli: Vector3 = heli.pos - tg.pos
	if to_heli.length() > RPG_RANGE or st["cd"] > 0.0:
		return
	if heli.vel.length() > RPG_VEL_MAX or heli.agl() > RPG_AGL_MAX:
		return
	st["cd"] = RPG_INTERVAL * tempo_k * rng.randf_range(0.8, 1.3)
	var muzzle: Vector3 = tg.pos + Vector3(0, 1.5, 0)
	var dir: Vector3 = (heli.pos + heli.vel * (to_heli.length() / RPG_SPEED) * LEAD_K - muzzle).normalized()
	var rsp := RPG_SPREAD * _aim_k
	dir = (dir + Vector3(rng.randfn(0.0, rsp), rng.randfn(0.0, rsp), rng.randfn(0.0, rsp))).normalized()
	spawn_rocket(muzzle, dir * RPG_SPEED, true, RPG_DMG, RPG_R)
	fired_rocket.emit(muzzle, dir * RPG_SPEED, dir, 0.9)
	_count(tg, true)

# Ближайшая открытая наземная цель противника (пехота в кузове и орудия на буксире не считаются).
func _pick_ground(tg, r_max: float):
	var best = null
	var best_d := r_max
	for other in targets.targets:
		if other.id == tg.id or not other.alive or other.side == tg.side:
			continue
		var dx: float = other.pos.x - tg.pos.x
		var dz: float = other.pos.z - tg.pos.z
		var d: float = sqrt(dx * dx + dz * dz)
		if d < best_d and targets.is_exposed(other):
			best_d = d
			best = other
	return best

# Очередь пулемёта/автомата/ЗСУ по наземной цели (выбор цели — только когда готово к выстрелу).
func _ground_mg(tg, dt: float, key: String, burst: int, tempo: float, interval: float,
		spread: float, speed: float) -> void:
	var st := _slot(tg, key)
	st["cd"] -= dt
	if st["cd"] > 0.0:
		return
	var victim = _pick_ground(tg, MG_RANGE)
	if victim == null:
		st["left"] = 0
		st["cd"] = 0.3
		return
	if st["left"] <= 0:
		st["left"] = burst
	var muzzle: Vector3 = tg.pos + Vector3(0, 1.7, 0)
	var lead: Vector3 = victim.pos + targets.target_vel(victim.id) * (muzzle.distance_to(victim.pos) / speed)
	var dir: Vector3 = (lead - muzzle).normalized()
	dir = (dir + Vector3(rng.randfn(0.0, spread), rng.randfn(0.0, spread), rng.randfn(0.0, spread))).normalized()
	var vel := dir * speed
	var b := spawn_bullet(muzzle, vel, true, GROUND_DMG, victim.id)
	b.friendly = not targets.is_foe(tg.id)
	fired_bullet.emit(muzzle, vel)
	_count(tg)
	st["left"] -= 1
	st["cd"] = tempo if st["left"] > 0 else interval * rng.randf_range(0.8, 1.3)

# Пушка танка по наземной броне: бронебойный снаряд с упреждением; осколки у воронки.
func _ground_cannon(tg, dt: float, tempo_k: float = 1.0) -> void:
	var st := _slot(tg, "gcn")
	st["cd"] -= dt
	if st["cd"] > 0.0:
		return
	var victim = _pick_ground(tg, CANNON_RANGE)
	if victim == null or victim.armor == targets.Armor.SOFT:
		st["cd"] = 0.5
		return
	st["cd"] = CANNON_INTERVAL * tempo_k * rng.randf_range(0.85, 1.2)
	var muzzle: Vector3 = tg.pos + Vector3(0, 2.4, 0)
	var lead: Vector3 = victim.pos + targets.target_vel(victim.id) * (muzzle.distance_to(victim.pos) / CANNON_SPEED)
	var dir: Vector3 = (lead - muzzle).normalized()
	var rk := spawn_rocket(muzzle, dir * CANNON_SPEED, true, CANNON_DMG, CANNON_R, victim.id)
	rk.g_dmg = CANNON_DMG * 0.5
	rk.g_weapon = targets.Weapon.AP
	rk.friendly = not targets.is_foe(tg.id)
	fired_rocket.emit(muzzle, dir * CANNON_SPEED, dir, 1.2)
	_count(tg, true)

# РПГ спешившейся пехоты по наземной броне.
func _ground_rpg(tg, dt: float, tempo_k: float = 1.0) -> void:
	var st := _slot(tg, "grpg")
	st["cd"] -= dt
	if st["cd"] > 0.0:
		return
	var victim = _pick_ground(tg, RPG_G_RANGE)
	if victim == null or victim.armor == targets.Armor.SOFT:
		st["cd"] = 0.5
		return
	st["cd"] = RPG_G_INTERVAL * tempo_k * rng.randf_range(0.8, 1.3)
	var muzzle: Vector3 = tg.pos + Vector3(0, 1.5, 0)
	var lead: Vector3 = victim.pos + targets.target_vel(victim.id) * (muzzle.distance_to(victim.pos) / RPG_SPEED)
	var dir: Vector3 = (lead - muzzle).normalized()
	var rk := spawn_rocket(muzzle, dir * RPG_SPEED, true, RPG_DMG, RPG_R, victim.id)
	rk.g_dmg = RPG_DMG * 0.5
	rk.g_weapon = targets.Weapon.RPG
	rk.friendly = not targets.is_foe(tg.id)
	fired_rocket.emit(muzzle, dir * RPG_SPEED, dir, 0.9)
	_count(tg, true)

# Артиллерия: стоит на позиции (targets.is_deployed), навесом по якорю вражеского полка
# с большим рассеиванием; редко (ARTY_INTERVAL) и только на средней дистанции.
func _arty_ai(tg, dt: float, tempo_k: float = 1.0) -> void:
	if not targets.is_deployed(tg):
		return
	var st := _slot(tg, "how")
	st["cd"] -= dt
	if st["cd"] > 0.0:
		return
	var ereg = targets.nearest_enemy_regiment(tg)
	if ereg == null:
		return
	var d: float = Vector2(ereg.apos.x - tg.pos.x, ereg.apos.y - tg.pos.z).length()
	if d > ARTY_RANGE or d < ARTY_MIN:
		st["cd"] = 2.0
		return
	st["cd"] = ARTY_INTERVAL * tempo_k * rng.randf_range(0.85, 1.2)
	var aim: Vector2 = ereg.apos + Vector2.from_angle(rng.randf() * TAU) \
			* absf(rng.randfn(0.0, ARTY_CEP * 0.85))
	var muzzle: Vector3 = tg.pos + Vector3(0, 2.2, 0)
	var to_t := Vector3(aim.x, Terrain.surface(aim.x, aim.y), aim.y) - muzzle
	var dist: float = Vector2(to_t.x, to_t.z).length()
	var t_fly := dist / ARTY_SPEED_H
	var horiz := Vector3(to_t.x, 0.0, to_t.z).normalized() * ARTY_SPEED_H
	var g_eff := GRAVITY * 0.2
	var vel := Vector3(horiz.x, (to_t.y + 0.5 * g_eff * t_fly * t_fly) / t_fly, horiz.z)
	var rk := spawn_rocket(muzzle, vel, true, ARTY_DMG, ARTY_R)
	rk.g_dmg = ARTY_DMG
	rk.g_weapon = targets.Weapon.HE
	rk.friendly = not targets.is_foe(tg.id)
	rk.power = 2.5
	rk.life = 60.0
	rk.bound = 9000.0
	fired_rocket.emit(muzzle, vel, vel.normalized(), 2.5)
	_count(tg, true)

# Счётчик выстрелов полка (шаг 2): только местная стрельба ИИ; хост отдаст в record_outcome.
func _count(tg, rocket := false) -> void:
	var s: Dictionary = shots.get_or_add(tg.uid, {"b": 0, "r": 0})
	s["r"] += 1 if rocket else 0
	s["b"] += 0 if rocket else 1

# Отдать и обнулить счётчики выстрелов за вылет (хост перед record_outcome).
func take_shots() -> Dictionary:
	var out := shots
	shots = {}
	return out

func _slot(tg, key: String) -> Dictionary:
	var m: Dictionary = cd.get_or_add(tg.id, {})
	if not m.has(key):
		m[key] = {"cd": rng.randf_range(0.5, 2.5), "left": 0}
	return m[key]

# ---------------------------------------------------------------- пули и снаряды

func spawn_bullet(bpos: Vector3, bvel: Vector3, local: bool = true, dmg: float = 0.0,
		g_id: int = -1) -> Bullet:
	var b := Bullet.new()
	b.pos = bpos
	b.vel = bvel
	b.local = local
	b.dmg = dmg
	b.g_id = g_id
	# LOD: вдали от игрока трассер не виден — создаём пулю без визуального узла
	if heli == null or Vector2(bpos.x - heli.pos.x, bpos.z - heli.pos.z).length_squared() <= VIS_DIST2:
		b.node = MeshInstance3D.new()
		b.node.mesh = tracer_mesh
		add_child(b.node)
		_orient_bullet(b)
	bullets.append(b)
	return b

func spawn_rocket(rpos: Vector3, rvel: Vector3, local: bool = true, dmg: float = 0.0,
		r: float = RPG_R, g_id: int = -1) -> Rocket:
	var rk := Rocket.new()
	rk.pos = rpos
	rk.vel = rvel
	rk.local = local
	rk.dmg = dmg
	rk.r = r
	rk.g_id = g_id
	# LOD: вдали от игрока снаряд без визуального узла
	if heli == null or Vector2(rpos.x - heli.pos.x, rpos.z - heli.pos.z).length_squared() <= VIS_DIST2:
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
	if b.node == null:
		return
	var d := b.vel.normalized()
	var upv := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	b.node.global_transform = Transform3D(Basis.looking_at(d, upv), b.pos)

func _orient_rocket(rk: Rocket) -> void:
	if rk.node == null:
		return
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
		if not dead and not b.friendly and heli != null and not heli.is_crashed:
			var q := _closest(prev, b.pos, heli.pos)
			var dq := q.distance_to(heli.pos)
			if b.local and dq <= HELI_RADIUS:
				var lp: Vector3 = heli.rot.inverse() * (q - heli.pos)
				heli.dmg.hit_near(lp, 2.5, b.dmg)
				_spark(q)
				dead = true
			elif dq <= SNAP_RADIUS and not b.snapped:
				b.snapped = true
				sonic_crack.emit(q)
		if not dead and b.local and b.g_id >= 0 and b.g_id < targets.targets.size():
			var victim = targets.targets[b.g_id]
			if victim.alive and targets.is_exposed(victim):
				var c: Vector3 = victim.pos + Vector3(0, victim.radius * 0.55, 0)
				var q2 := _closest(prev, b.pos, c)
				if q2.distance_to(c) <= victim.radius:
					targets.hit(victim.id, b.dmg, -1, targets.Weapon.MG)
					_spark(q2)
					dead = true
		if not dead and b.pos.y <= Terrain.surface(b.pos.x, b.pos.z):
			_spark(b.pos)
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
		var done := false
		if not rk.friendly and heli != null and not heli.is_crashed:
			var q := _closest(prev, rk.pos, heli.pos)
			var dq := q.distance_to(heli.pos)
			if rk.local and dq <= rk.r:
				var lp: Vector3 = heli.rot.inverse() * (q - heli.pos)
				heli.dmg.hit_near(lp, rk.r * 1.4, rk.dmg)
				hit_p = q
				done = true
			elif dq <= SNAP_RADIUS and not rk.snapped:
				rk.snapped = true
				sonic_crack.emit(q)
		if not done and rk.local and rk.g_id >= 0 and rk.g_id < targets.targets.size():
			var victim = targets.targets[rk.g_id]
			if victim.alive and targets.is_exposed(victim):
				var c: Vector3 = victim.pos + Vector3(0, victim.radius * 0.55, 0)
				var q2 := _closest(prev, rk.pos, c)
				if q2.distance_to(c) <= victim.radius:
					targets.hit(victim.id, rk.dmg, -1, rk.g_weapon)
					hit_p = q2
					done = true
		if not done and rk.pos.y <= Terrain.surface(rk.pos.x, rk.pos.z):
			hit_p = Vector3(rk.pos.x, Terrain.surface(rk.pos.x, rk.pos.z), rk.pos.z)
			done = true
		if done:
			if rk.g_dmg > 0.0:
				targets.splash(hit_p, rk.r, rk.g_dmg, -1, rk.g_weapon)
			if weapons != null:
				var pw := rk.power if rk.power > 0.0 else (0.9 if rk.dmg <= RPG_DMG else 1.2)
				weapons._explode(hit_p, pw, false)
			if rk.node:
				rk.node.queue_free()
			rockets.remove_at(i)
			continue
		if rk.age > rk.life or absf(rk.pos.x) > rk.bound or absf(rk.pos.z) > rk.bound:
			if rk.node:
				rk.node.queue_free()
			rockets.remove_at(i)
			continue
		_orient_rocket(rk)

func _spark(p: Vector3) -> void:
	if heli != null:
		var dx: float = p.x - heli.pos.x
		var dz: float = p.z - heli.pos.z
		if dx * dx + dz * dz > FX_DIST2:
			return
	if _fx_live >= 12:
		return
	_fx_live += 1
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
	get_tree().create_timer(0.7).timeout.connect(func():
		d.queue_free()
		_fx_live -= 1)
