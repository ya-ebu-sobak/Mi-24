extends Node3D
# Вооружение: неуправляемые ракеты С-8 в двух блоках на пилонах, подвижная пушка
# (фугасные/бронебойные снаряды, переключение на F) и ПТУР у стрелка.
# Знает про вертолёт и рельеф, ничего не знает про HUD и устройства ввода.
# Использование: weapons.heli = heli; weapons.step(dt, trigger_pressed)

const Terrain = preload("res://terrain.gd")
const Ballistics = preload("res://ballistics.gd")
const TargetsDef = preload("res://targets.gd")

const FX_DIST := 1500.0          # дальше от игрока эффекты (вспышки, искры, грунт) не создаются
const FX_DIST2 := FX_DIST * FX_DIST

# AABB построек ([центр: Vector3, половинные размеры: Vector3], ...) — из world.gd.
# У всех клиентов одинаково (seed детерминирован), попадания в здания синхронны.
var building_boxes: Array = []

const PYLONS := [Vector3(-2.3, -0.35, -1.2), Vector3(2.3, -0.35, -1.2)]  # в осях корпуса: левый, правый
const ATGM_RAILS := [Vector3(-3.4, -0.2, -1.6), Vector3(3.4, -0.2, -1.6)]  # пусковые рельсы ПТУР на внешнем крыле
const POD_CAPACITY := 20
const FIRE_INTERVAL := 0.12     # пауза между ракетами, с (серия попеременно из блоков)
const MUZZLE_SPEED := 40.0      # скорость схода с направляющей относительно вертолёта, м/с
const MOTOR_ACCEL := 170.0      # ускорение двигателя, м/с²
const MOTOR_TIME := 1.1         # время работы двигателя, с
const MOTOR_BLEND := 0.35       # за столько секунд наследованная скорость вертолёта выклинивается
const MOTOR_G := 0.15           # доля гравитации во время работы двигателя
const LIFETIME := 9.0
const SPREAD := 0.004           # рассеивание (σ), рад
const LAUNCH_ELEV := 0.0175     # угол возвышения направляющих (~1°), компенсирует падение
const GRAVITY := 9.81
const REARM_RATE := 8.0         # ракет/с при стоянке на площадке
const PAD_RADIUS := 14.0

const ROCKET_DMG := 90.0
const ROCKET_SPLASH := 18.0
const GUN_MOUNT := Vector3(0, -0.75, -4.3)   # подвижная установка под носом, в осях корпуса
const GUN_AMMO := 400           # боезапас фугасных
const GUN_AP_AMMO := 400        # боезапас бронебойных
const GUN_INTERVAL := 0.05      # ~20 выстр/с
const GUN_SPEED := 715.0
const GUN_LIFETIME := 2.5
# Типы снарядов пушки: переключаются на F, абсолютный индекс уходит в actions (кооп)
const SHELL_HE := 0             # фугасный: взрыв с осколочным полем
const SHELL_AP := 1             # бронебойный: только прямое попадание
const SHELL_ATGM := 2           # ПТУР (доступен стрелку)
const SHELL_NAMES := ["ФУГАС", "БРОНЕБОЙНЫЙ", "ПТУР"]
const HE_DMG := 14.0
const HE_SPLASH := 7.0          # радиус осколочного поля, м
const AP_DMG := 26.0
const ATGM_SPEED := 300.0       # целевая скорость ПТУР, м/с
const ATGM_TURN := 6.0          # скорость наведения (подвода к лазерной точке), 1/с
const ATGM_LIFE := 12.0
const ATGM_DMG := 190.0
const ATGM_SPLASH := 10.0
const ATGM_AMMO := 8
const ATGM_INTERVAL := 1.2      # пауза между пусками, с
const ATGM_MUZZLE := 70.0       # скорость схода с пусковой, м/с относительно вертолёта
const ATGM_REARM_RATE := 2.0    # ПТУР/с на площадке
const ATGM_G := 0.1             # доля гравитации у управляемой ракеты
const GUN_YAW_LIM := 1.606      # ±92° по азимуту
const SELF_SPLASH_R := 9.0      # радиус поражения конструкции фугасным полем, м
const SELF_SPLASH_DMG := 70.0   # урон узлам от взрыва рядом с машиной (за power)
const GUN_PITCH_MIN := -1.05    # вниз ~60°
# Скошенный угол: до 64° в сторону подъём до ~22°, дальше линия линейно падает до ~−7° у 92°
const GUN_YAW_FLAT := 1.117     # 64°
const GUN_PITCH_UP := 0.384     # ~22° вверх при |yaw| <= 64°
const GUN_PITCH_AT_YAW_LIM := -0.1222  # ~−7° при |yaw| = 92°
const GUN_REARM_RATE := 40.0
const TRACER_EVERY := 1

# Событийный интерфейс для коопа: локальный выстрел -> сигнал -> у остальных spawn_*(..., false).
# ПТУР догоняет свой визуал на клиенте тем же кодом наведения (клиент — авторитет aim).
signal rocket_launched(pos: Vector3, vel: Vector3, dir: Vector3, inherit: Vector3)
signal cannon_fired(pos: Vector3, vel: Vector3, shell: int)
signal atgm_launched(pos: Vector3, vel: Vector3, dir: Vector3, inherit: Vector3)

class Bullet:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var local := true
	var shooter := 0              # место стрелка (Roles.Seat) — кто засчитывается при попадании
	var shell := SHELL_HE         # тип снаряда (эффект попадания и урон)
	var node: MeshInstance3D

class Rocket:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var node: Node3D
	var flame: MeshInstance3D
	var trail: CPUParticles3D
	var local := true
	var shooter := 0
	var dir := Vector3.ZERO       # фиксированное направление пуска (ось тяги)
	var inherit := Vector3.ZERO   # скорость вертолёта на пуске (выклинивается за MOTOR_BLEND)
	var guided := false

var heli
var pods := [POD_CAPACITY, POD_CAPACITY]
var rockets: Array = []
var next_pod := 0
var next_rail := 0              # чередование рельс ПТУР: левая/правая
var cooldown := 0.0
var locked := false             # после сброса не стреляем, пока кнопку не отпустят
var rearm_acc := 0.0
var rng := RandomNumberGenerator.new()
var targets                     # targets.gd, выставляет main
var gun_yaw := 0.0              # положение пушки в осях корпуса: + влево
var gun_pitch := 0.0            # + вверх
var gun_ammo := GUN_AMMO
var gun_ammo_ap := GUN_AP_AMMO
var gun_cd := 0.0
var gun_acc := 0.0
var gun_barrel := 0             # чередование стволов (0 — правый, 1 — левый)
var shell_type := SHELL_HE      # текущий тип снаряда пушки (F — цикл; в коопе применяет sim/net)
var atgm_ammo := ATGM_AMMO
var atgm_acc := 0.0
var laser_point := Vector3.ZERO  # точка падения лазера прицела (пересчитывается раз в кадр)
var laser_valid := false
# Поставщик дула (main отдаёт cockpit.gun_muzzle_body): Callable(right: bool) -> Vector3 в осях корпуса.
# Если не задан (мешы турели не найдены), пули летят из GUN_MOUNT, как раньше.
var muzzle_of: Callable = Callable()
# Триггер вспышки (main отдаёт cockpit.flash_muzzle): вспышка висит на пушке в её локальных осях,
# поэтому не отстаёт при движении; без кабины вспышки нет.
var flash_of: Callable = Callable()
var bullets: Array = []
var _fx_live := 0               # число живых взрывов (лимит)
var tracer_n := 0
var tracer_mesh: BoxMesh
var tracer_mat: StandardMaterial3D
var gun_smoke: Array = []      # по узлу на ствол: мировая прозрачная дымка, остающаяся позади вспышки

# Один постоянный свет на все ПТУР: не плодим OmniLight на лету (дорого по шейдерам).
var atgm_light: OmniLight3D
# Кэш линии прицеливания на тик: лазер наводит ПТУР, тяжёлый ray_hit — 20 раз/с.
var _laser_cd := 0.0
var _aim_origin := Vector3.ZERO
var _aim_dir := Vector3(0, 0, -1)

var rocket_mesh: CylinderMesh
var rocket_mat: StandardMaterial3D
var flame_mesh: SphereMesh
var flame_mat: StandardMaterial3D
var puff_mesh: SphereMesh

func _ready() -> void:
	rng.randomize()
	rocket_mesh = CylinderMesh.new()
	rocket_mesh.top_radius = 0.06
	rocket_mesh.bottom_radius = 0.06
	rocket_mesh.height = 1.6
	rocket_mesh.radial_segments = 6
	rocket_mat = StandardMaterial3D.new()
	rocket_mat.albedo_color = Color("5a5f50")
	rocket_mesh.material = rocket_mat

	flame_mesh = SphereMesh.new()
	flame_mesh.radius = 0.14
	flame_mesh.height = 0.28
	flame_mesh.radial_segments = 8
	flame_mesh.rings = 4
	flame_mat = StandardMaterial3D.new()
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame_mat.albedo_color = Color(1.0, 0.75, 0.3)
	flame_mat.emission_enabled = true
	flame_mat.emission = Color(1.0, 0.6, 0.15)
	flame_mat.emission_energy_multiplier = 2.5
	flame_mesh.material = flame_mat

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

	tracer_mesh = BoxMesh.new()
	tracer_mesh.size = Vector3(0.07, 0.07, 3.0)
	tracer_mat = StandardMaterial3D.new()
	tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tracer_mat.albedo_color = Color(1.0, 0.85, 0.35)
	tracer_mesh.material = tracer_mat

	# дымка в дулах: мировые координаты — после выстрела остаётся позади, обзору не мешает
	for i in 2:
		var s := CPUParticles3D.new()
		s.one_shot = true
		s.emitting = false
		s.amount = 6
		s.lifetime = 0.8
		s.local_coords = false
		s.direction = Vector3.ZERO
		s.spread = 180.0
		s.initial_velocity_min = 0.3
		s.initial_velocity_max = 1.2
		s.gravity = Vector3(0, 0.8, 0)
		s.scale_amount_min = 0.12
		s.scale_amount_max = 0.3
		s.color = Color(0.75, 0.75, 0.75, 0.28)
		s.mesh = puff_mesh
		add_child(s)
		gun_smoke.append(s)

	# Один постоянный источник света на все ПТУР: двигатель подсвечивает только текущую ракету.
	atgm_light = OmniLight3D.new()
	atgm_light.light_color = Color(1.0, 0.7, 0.35)
	atgm_light.light_energy = 0.0
	atgm_light.omni_range = 30.0
	add_child(atgm_light)

# ---------------------------------------------------------------- API

func capacity() -> int:
	return POD_CAPACITY * PYLONS.size()

# Боезапас из сети (клиент коопа): разложить по блокам для HUD
func set_ammo(total: int, gun_he: int, gun_ap: int) -> void:
	var t := clampi(total, 0, capacity())
	pods = [mini(POD_CAPACITY, t), maxi(0, t - POD_CAPACITY)]
	gun_ammo = clampi(gun_he, 0, GUN_AMMO)
	gun_ammo_ap = clampi(gun_ap, 0, GUN_AP_AMMO)

# Текущий боезапас пушки — пул выбранного на F типа снаряда (для HUD и сети)
func gun_pool() -> int:
	return gun_ammo if shell_type == SHELL_HE else gun_ammo_ap

func gun_cap() -> int:
	return GUN_AMMO if shell_type == SHELL_HE else GUN_AP_AMMO

func _muzzle_body(right: bool) -> Vector3:
	if muzzle_of.is_valid():
		return muzzle_of.call(right)
	return GUN_MOUNT

# Точка между дулами: начало трассировки CCIP и лазера
func gun_muzzle_world() -> Vector3:
	if muzzle_of.is_valid():
		var c: Vector3 = (muzzle_of.call(true) + muzzle_of.call(false)) * 0.5
		return heli.pos + heli.rot * c
	return heli.pos + heli.rot * GUN_MOUNT

func gun_dir_world() -> Vector3:
	return heli.rot * gun_dir_body()

func ammo_total() -> int:
	var s := 0
	for p in pods:
		s += int(p)
	return s

func reload() -> void:
	pods = [POD_CAPACITY, POD_CAPACITY]
	gun_ammo = GUN_AMMO
	gun_ammo_ap = GUN_AP_AMMO
	atgm_ammo = ATGM_AMMO
	locked = true
	cooldown = 0.0

func step(dt: float, trigger: bool, gun_trigger: bool = false, rocket_shooter: int = 0, gun_shooter: int = 0) -> void:
	cooldown = maxf(0.0, cooldown - dt)
	if not trigger:
		locked = false
	if trigger and not locked and cooldown <= 0.0 and not heli.is_crashed:
		_launch(rocket_shooter)
	gun_cd = maxf(0.0, gun_cd - dt)
	if gun_trigger and gun_cd <= 0.0 and not heli.is_crashed:
		if shell_type == SHELL_ATGM:
			_fire_atgm(gun_shooter)
		else:
			_fire_gun(gun_shooter)
	step_visuals(dt)
	_rearm(dt)
	_rearm_gun(dt)
	_rearm_atgm(dt)

# Только полёт уже выпущенных снарядов (клиент коопа: стреляет хост, урон — через снапшоты)
func step_visuals(dt: float) -> void:
	_update_laser(dt)
	_update_rockets(dt)
	_update_bullets(dt)
	_update_atgm_light()

# Один общий OmniLight на все ПТУР: двигатель светится только у самой молодой
# управляемой ракеты (пока работает её мотор). После MOTOR_TIME — гаснет.
func _update_atgm_light() -> void:
	var best = null
	for r in rockets:
		if r.guided and r.age < MOTOR_TIME:
			best = r
	if best == null:
		atgm_light.light_energy = 0.0
		return
	atgm_light.light_energy = 5.0
	atgm_light.global_position = best.pos

# Лазер прицела: луч из дула вдоль турели до цели/рельефа.
# Линия прицеливания — каждый тик (дёшево); тяжёлый ray_hit на 4.5 км — 20 раз/с.
func _update_laser(dt: float) -> void:
	var need := false
	for rk in rockets:
		if rk.guided:
			need = true
			break
	if not need or heli.is_crashed:
		laser_valid = false
		_laser_cd = 0.0
		return
	_aim_origin = gun_muzzle_world()
	_aim_dir = gun_dir_world()
	_laser_cd -= dt
	if _laser_cd > 0.0:
		return
	_laser_cd = 0.05
	var res: Dictionary = Ballistics.ray_hit(_aim_origin, _aim_dir, 4500.0, targets)
	laser_valid = not res.is_empty()
	if laser_valid:
		laser_point = res["pos"]

# ---------------------------------------------------------------- пуск

func _launch(shooter: int = 0) -> void:
	var p: int = next_pod
	if pods[p] <= 0:
		p = 1 - p
	if pods[p] <= 0:
		cooldown = 0.3   # блоки пусты
		return
	pods[p] -= 1
	next_pod = 1 - p
	cooldown = FIRE_INTERVAL

	var rot: Quaternion = heli.rot
	var fwd := rot * Vector3(0, 0, -1)
	var up := rot * Vector3.UP
	var rt := rot * Vector3.RIGHT
	var dir := (fwd + up * (LAUNCH_ELEV + rng.randfn(0.0, SPREAD)) + rt * rng.randfn(0.0, SPREAD)).normalized()

	var rp: Vector3 = heli.pos + rot * PYLONS[p]
	var rv: Vector3 = heli.vel + dir * MUZZLE_SPEED
	spawn_rocket(rp, rv, true, shooter, dir, heli.vel)
	rocket_launched.emit(rp, rv, dir, heli.vel)

# Создаёт ракету. local = false для ракет, пришедших по сети (урон они не наносят).
# dir/inherit — параметры полёта (ось тяги и наследованная скорость); без них берётся из vel.
func spawn_rocket(rpos: Vector3, rvel: Vector3, local: bool = true, shooter: int = 0,
		rdir: Vector3 = Vector3.ZERO, rinherit: Vector3 = Vector3.ZERO) -> Rocket:
	var r := _make_rocket(rpos, rvel, local, shooter)
	r.dir = rdir if rdir != Vector3.ZERO else rvel.normalized()
	r.inherit = rinherit
	return r

# ПТУР: та же ракета, но с наведением на линию прицеливания турели.
func spawn_atgm(tpos: Vector3, tvel: Vector3, tdir: Vector3, tinherit: Vector3,
		local: bool = true, shooter: int = 0) -> Rocket:
	var r := _make_rocket(tpos, tvel, local, shooter, true)
	r.dir = tdir
	r.inherit = tinherit
	r.guided = true
	return r

func _make_rocket(rpos: Vector3, rvel: Vector3, local: bool, shooter: int, atgm := false) -> Rocket:
	var r := Rocket.new()
	r.local = local
	r.shooter = shooter
	r.pos = rpos
	r.vel = rvel
	r.node = Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = rocket_mesh
	body.rotation.x = PI / 2.0      # ось цилиндра Y -> Z
	r.node.add_child(body)
	r.flame = MeshInstance3D.new()
	r.flame.mesh = flame_mesh
	r.flame.position = Vector3(0, 0, 0.9)
	if atgm:
		r.flame.scale = Vector3.ONE * 2.4   # выраженный двигатель ПТУР
	r.node.add_child(r.flame)
	add_child(r.node)
	_orient(r)

	r.trail = _make_trail(atgm)
	add_child(r.trail)
	r.trail.global_position = r.pos
	r.trail.emitting = true
	rockets.append(r)
	return r

# У ПТУР дымный след заметно легче (48×1.6 с тяжёлыми С-8 сильно роняли FPS)
func _make_trail(light_trail := false) -> CPUParticles3D:
	var t := CPUParticles3D.new()
	t.local_coords = false
	t.amount = 10 if light_trail else 30
	t.lifetime = 0.7 if light_trail else 1.2
	t.direction = Vector3.ZERO
	t.spread = 180.0
	t.initial_velocity_min = 0.0
	t.initial_velocity_max = 0.6
	t.gravity = Vector3(0, 0.5, 0)
	t.scale_amount_min = 0.5
	t.scale_amount_max = 1.1
	t.color = Color(0.85, 0.85, 0.85, 0.6)
	t.mesh = puff_mesh
	return t

func _orient(r: Rocket) -> void:
	var d := r.vel.normalized()
	var upv := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	r.node.global_transform = Transform3D(Basis.looking_at(d, upv), r.pos)

# ---------------------------------------------------------------- полёт

func _update_rockets(dt: float) -> void:
	for i in range(rockets.size() - 1, -1, -1):
		var r: Rocket = rockets[i]
		r.age += dt
		if r.guided:
			# ПТУР: подвод к линии прицеливания турели (SACLOS), гравитация почти не действует
			_guide_atgm(r, dt)
			r.vel.y -= GRAVITY * ATGM_G * dt
			if r.age >= MOTOR_TIME and r.flame.visible:
				r.flame.visible = false
				r.trail.emitting = false
		elif r.age < MOTOR_TIME:
			# маршевая скорость вдоль фиксированной оси пуска: тяга не тянет ракету за носом
			# вертолёта, наследованная скорость выклинивается за MOTOR_BLEND
			var blend := 1.0 - clampf(r.age / MOTOR_BLEND, 0.0, 1.0)
			r.vel = r.inherit * blend + r.dir * (MUZZLE_SPEED + MOTOR_ACCEL * r.age)
			r.vel.y -= GRAVITY * MOTOR_G * r.age
		else:
			if r.flame.visible:
				r.flame.visible = false
				r.trail.emitting = false
			r.vel.y -= GRAVITY * dt
		var prev := r.pos
		r.pos += r.vel * dt
		var hit = null
		if targets != null:
			var th: Dictionary = targets.hit_segment(prev, r.pos)
			if not th.is_empty():
				hit = th["pos"]
		if hit == null and not building_boxes.is_empty():
			hit = _box_hit(prev, r.pos)
		if hit == null:
			hit = _ground_hit(prev, r.pos)
		if hit != null:
			_explode(hit, 1.2 if r.guided else 1.0)
			if r.local and targets != null:
				if r.guided:
					targets.splash(hit, ATGM_SPLASH, ATGM_DMG, r.shooter, TargetsDef.Weapon.ATGM)
				else:
					targets.splash(hit, ROCKET_SPLASH, ROCKET_DMG, r.shooter, TargetsDef.Weapon.HE)
			_kill(i)
			continue
		var life := ATGM_LIFE if r.guided else LIFETIME
		if r.age > life or absf(r.pos.x) > 6200.0 or absf(r.pos.z) > 6200.0:
			_kill(i)
			continue
		_orient(r)
		r.trail.global_position = r.pos

# SACLOS: ракета летит в лазерную точку прицела; без захвата — в ближайшую точку луча турели
# (но не ближе 30 м от дула, иначе ракета разворачивается назад и крутится у вертолёта);
# у цели скорость снижается — ракета не проскакивает и не выписывает петлю вокруг точки.
# Линия прицеливания берётся из кэша _aim_origin/_aim_dir (обновляется _update_laser).
func _guide_atgm(r: Rocket, dt: float) -> void:
	var origin: Vector3 = _aim_origin
	var adir: Vector3 = _aim_dir
	var aim: Vector3
	if laser_valid:
		aim = laser_point
	else:
		var along: float = maxf(30.0, (r.pos - origin).dot(adir))
		aim = origin + adir * along
	var to: Vector3 = aim - r.pos
	var dist: float = to.length()
	var vdes: float = clampf(dist * 3.0, 80.0, ATGM_SPEED)
	var desired: Vector3 = to / maxf(dist, 0.001) * vdes
	r.vel = r.vel.lerp(desired, minf(1.0, ATGM_TURN * dt))

# Проверка попадания отрезка в здание (ray-AABB slab-тест по всем боксам).
# Возвращает точку попадания или null.
func _box_hit(a: Vector3, b: Vector3):
	var d := b - a
	var best_t := INF
	var best_p = null
	for box in building_boxes:
		var c: Vector3 = box[0]
		var h: Vector3 = box[1]
		var t0 := 0.0
		var t1 := 1.0
		var ok := true
		for ax in 3:
			var lo: float = c[ax] - h[ax]
			var hi: float = c[ax] + h[ax]
			var o: float = a[ax]
			var dv: float = d[ax]
			if absf(dv) < 0.0001:
				if o < lo or o > hi:
					ok = false
					break
			else:
				var ta := (lo - o) / dv
				var tb := (hi - o) / dv
				if ta > tb:
					var tmp := ta
					ta = tb
					tb = tmp
				t0 = maxf(t0, ta)
				t1 = minf(t1, tb)
				if t0 > t1:
					ok = false
					break
		if ok and t0 >= 0.0 and t0 <= 1.0 and t0 < best_t:
			best_t = t0
			best_p = a + d * t0
	return best_p

# Проверка пересечения отрезка с землёй по реальной поверхности меша
# (юниты и взрывы живут на рендер-рельефе, а не на аналитическом height()).
func _ground_hit(a: Vector3, b: Vector3):
	var n := maxi(1, int(ceil(a.distance_to(b) / 4.0)))
	for k in range(1, n + 1):
		var p := a.lerp(b, float(k) / n)
		var h := Terrain.surface(p.x, p.z)
		if p.y <= h:
			return Vector3(p.x, h, p.z)
	return null

func _kill(i: int) -> void:
	var r: Rocket = rockets[i]
	r.node.queue_free()
	r.trail.emitting = false
	get_tree().create_timer(2.0).timeout.connect(r.trail.queue_free)
	rockets.remove_at(i)

# ---------------------------------------------------------------- взрыв

# Взрыв; power — условная мощность (1 — ракета С-8/ПТУР, 0.55 — фугасный снаряд пушки);
# hurt_self = false — только визуал (взрывы вражеских снарядов, урон вертолёту считает opfor.gd)
func _explode(p: Vector3, power: float = 1.0, hurt_self: bool = true) -> void:
	# LOD: вдали от игрока эффект не виден — пропускаем целиком
	if heli != null:
		var fdx: float = p.x - heli.pos.x
		var fdz: float = p.z - heli.pos.z
		if fdx * fdx + fdz * fdz > FX_DIST2:
			return
	if _fx_live >= 20:
		return
	_fx_live += 1
	# вспышка + свет
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.7, 0.25, 0.9)
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.material = mat
	var flash := MeshInstance3D.new()
	flash.mesh = sm
	var light: OmniLight3D = null
	if hurt_self and power >= 1.0:   # свет — только у своих крупных взрывов
		light = OmniLight3D.new()
		light.light_color = Color(1.0, 0.65, 0.3)
		light.light_energy = 8.0 * power
		light.omni_range = 40.0 * power
		flash.add_child(light)
	add_child(flash)
	flash.global_position = p + Vector3(0, 0.5, 0)
	var tw := flash.create_tween().set_parallel(true)
	tw.tween_property(flash, "scale", Vector3.ONE * 6.0 * power, 0.45)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45)
	if light != null:
		tw.tween_property(light, "light_energy", 0.0, 0.45)
	tw.chain().tween_callback(flash.queue_free)
	# пыль и дым
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.explosiveness = 1.0
	d.amount = 30 if hurt_self else 12
	d.lifetime = 2.5
	d.direction = Vector3.UP
	d.spread = 70.0
	d.initial_velocity_min = 5.0 * power
	d.initial_velocity_max = 14.0 * power
	d.gravity = Vector3(0, -3.0, 0)
	d.scale_amount_min = 2.0 * power
	d.scale_amount_max = 5.0 * power
	d.color = Color(0.35, 0.3, 0.25, 0.8)
	d.mesh = puff_mesh
	add_child(d)
	d.global_position = p
	d.emitting = true
	get_tree().create_timer(3.0).timeout.connect(func():
		d.queue_free()
		_fx_live -= 1)
	# взрыв рядом со своей машиной бьёт по узлам: двигатели, ротор, хвост, турель
	if hurt_self and heli != null and not heli.is_crashed:
		var lp: Vector3 = heli.rot.inverse() * (p - heli.pos)
		heli.dmg.hit_near(lp, SELF_SPLASH_R * power, SELF_SPLASH_DMG * power)

# Попадание бронебойного в грунт: фонтан земли (виден всем, слой 1)
func _dirt(p: Vector3) -> void:
	if _fx_far(p):
		return
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.explosiveness = 1.0
	d.amount = 14
	d.lifetime = 1.2
	d.direction = Vector3.UP
	d.spread = 25.0
	d.initial_velocity_min = 4.0
	d.initial_velocity_max = 9.0
	d.gravity = Vector3(0, -16.0, 0)
	d.scale_amount_min = 0.5
	d.scale_amount_max = 1.4
	d.color = Color(0.42, 0.33, 0.22, 0.9)
	d.mesh = puff_mesh
	d.layers = 1
	add_child(d)
	d.global_position = p
	d.emitting = true
	get_tree().create_timer(1.4).timeout.connect(d.queue_free)

# ---------------------------------------------------------------- перезарядка на площадке

func _rearm(dt: float) -> void:
	if heli.is_crashed or ammo_total() >= capacity():
		rearm_acc = 0.0
		return
	var on_pad: bool = (Vector2(heli.pos.x, heli.pos.z) - Terrain.BASE).length() < PAD_RADIUS \
		and heli.agl() < 0.5 and heli.vel.length() < 1.5
	if not on_pad:
		rearm_acc = 0.0
		return
	rearm_acc += REARM_RATE * dt
	while rearm_acc >= 1.0 and ammo_total() < capacity():
		rearm_acc -= 1.0
		var j: int = 0 if pods[0] <= pods[1] else 1
		pods[j] += 1
# ---------------------------------------------------------------- пушка

func gun_basis() -> Basis:
	return Basis(Vector3.UP, gun_yaw) * Basis(Vector3.RIGHT, gun_pitch)

func gun_dir_body() -> Vector3:
	return gun_basis() * Vector3(0, 0, -1)

# Максимальный подъём при текущем азимуте: скошенный угол (линейное ограничение)
func gun_pitch_max() -> float:
	var a := absf(gun_yaw)
	if a <= GUN_YAW_FLAT:
		return GUN_PITCH_UP
	var slope := (GUN_PITCH_AT_YAW_LIM - GUN_PITCH_UP) / (GUN_YAW_LIM - GUN_YAW_FLAT)
	return clampf(GUN_PITCH_UP + (a - GUN_YAW_FLAT) * slope, GUN_PITCH_AT_YAW_LIM, GUN_PITCH_UP)

# Максимальный азимут при данном тангаже: обратная сторона скошенного угла
func _yaw_max_for_pitch(pitch: float) -> float:
	if pitch <= GUN_PITCH_AT_YAW_LIM:
		return GUN_YAW_LIM
	var slope := (GUN_PITCH_AT_YAW_LIM - GUN_PITCH_UP) / (GUN_YAW_LIM - GUN_YAW_FLAT)
	return clampf(GUN_YAW_FLAT + (pitch - GUN_PITCH_UP) / slope, GUN_YAW_FLAT, GUN_YAW_LIM)

# Абсолютная наводка (рад, по сети от стрелка-клиента). Повреждённая турель не слушается.
func set_gun_aim_abs(yaw: float, pitch: float) -> void:
	if heli != null and heli.dmg.turret_jammed():
		return
	gun_yaw = yaw
	gun_pitch = pitch

# Относительное смещение наводки (рад). Для коопа: вызывать от ввода стрелка, значения рассылать по сети.
func aim_gun(dyaw: float, dpitch: float) -> void:
	# повреждённый привод турели: скорость наведения падает, разрушенный — заклинен
	var slew := 1.0
	if heli != null:
		if heli.dmg.turret_jammed():
			return
		slew = heli.dmg.turret_factor()
	dyaw *= slew
	dpitch *= slew
	# Скошенный угол — физический ползун: ввод, идущий в упор, проецируется на его образующую —
	# пушка съезжает вдоль скоса (медленнее свободного хода), перпендикулярная составляющая гасится
	# (вправо-вверх точно в угол — стоим на месте). Вниз ствол уходит только от собственного ввода вниз.
	# сторона «наружу»: от текущего азимута, в центре — от направления ввода
	var side := signf(gun_yaw) if gun_yaw != 0.0 else (signf(dyaw) if dyaw != 0.0 else 1.0)
	var a := absf(gun_yaw)
	var da := side * dyaw           # наружу, к скосу (зеркально на правый борт)
	var s := (GUN_PITCH_AT_YAW_LIM - GUN_PITCH_UP) / (GUN_YAW_LIM - GUN_YAW_FLAT)
	var a2 := a + da
	var p2 := gun_pitch + dpitch
	if da >= 0.0 and p2 > GUN_PITCH_AT_YAW_LIM and a2 > _yaw_max_for_pitch(p2) and dpitch > s * da:
		var k := 1.0 / (1.0 + s * s)
		var w := (da + dpitch * s) * k
		a2 = clampf(a + w, GUN_YAW_FLAT, GUN_YAW_LIM)
		p2 = clampf(gun_pitch + w * s, GUN_PITCH_AT_YAW_LIM, GUN_PITCH_UP)
	else:
		a2 = clampf(a2, 0.0, GUN_YAW_LIM)
		p2 = clampf(p2, GUN_PITCH_MIN, GUN_PITCH_UP)
	gun_yaw = side * a2
	# упёрлась пушка — упёрлась и камера: вверх не пройти дальше скоса при текущем азимуте
	gun_pitch = clampf(p2, GUN_PITCH_MIN, gun_pitch_max())

func _fire_gun(shooter: int = 0) -> void:
	var pool := gun_pool()
	if pool <= 0 or (heli != null and heli.dmg.turret_jammed()):
		gun_cd = 0.3
		return
	if shell_type == SHELL_HE:
		gun_ammo -= 1
	else:
		gun_ammo_ap -= 1
	gun_cd = GUN_INTERVAL
	var rot: Quaternion = heli.rot
	var gd := gun_dir_body()
	var dir: Vector3 = rot * gd
	# пуля вылетает из реального дула (стволы чередуются), направление — вдоль ствола, без разброса
	var right := gun_barrel == 0
	var muzzle: Vector3 = heli.pos + rot * _muzzle_body(right)
	gun_barrel = 1 - gun_barrel
	if flash_of.is_valid():
		flash_of.call(right)
	_muzzle_smoke(right, muzzle)
	var v: Vector3 = heli.vel + dir * GUN_SPEED
	spawn_bullet(muzzle, v, true, shooter, shell_type)
	cannon_fired.emit(muzzle, v, shell_type)

# ПТУР с внешней крыльевой рельсы (чуть дальше блока С-8 от борта), дальше — наведение SACLOS
func _fire_atgm(shooter: int = 0) -> void:
	if atgm_ammo <= 0:
		gun_cd = 0.3
		return
	atgm_ammo -= 1
	gun_cd = ATGM_INTERVAL
	var rot: Quaternion = heli.rot
	var dir: Vector3 = rot * gun_dir_body()
	var rail: Vector3 = ATGM_RAILS[next_rail]
	next_rail = 1 - next_rail
	var muzzle: Vector3 = heli.pos + rot * rail
	spawn_atgm(muzzle, heli.vel + dir * ATGM_MUZZLE, dir, heli.vel, true, shooter)
	atgm_launched.emit(muzzle, heli.vel + dir * ATGM_MUZZLE, dir, heli.vel)

# Прозрачная дымка на месте дула: партиклы в мировых осях остаются позади летящего вертолёта
func _muzzle_smoke(right: bool, p: Vector3) -> void:
	if gun_smoke.is_empty():
		return
	var s: CPUParticles3D = gun_smoke[0 if right else 1]
	s.global_position = p
	s.restart()
	s.emitting = true

func spawn_bullet(p: Vector3, v: Vector3, local: bool = true, shooter: int = 0, shell: int = SHELL_HE) -> void:
	var b := Bullet.new()
	b.pos = p
	b.vel = v
	b.local = local
	b.shooter = shooter
	b.shell = clampi(shell, SHELL_HE, SHELL_AP)
	tracer_n += 1
	if tracer_n % TRACER_EVERY == 0:
		b.node = MeshInstance3D.new()
		b.node.mesh = tracer_mesh
		add_child(b.node)
		_orient_bullet(b)
	bullets.append(b)

func _orient_bullet(b: Bullet) -> void:
	var d := b.vel.normalized()
	var upv := Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT
	b.node.global_transform = Transform3D(Basis.looking_at(d, upv), b.pos)

func _update_bullets(dt: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b: Bullet = bullets[i]
		b.age += dt
		b.vel.y -= GRAVITY * dt
		var prev := b.pos
		b.pos += b.vel * dt
		var dead := false
		if targets != null:
			var th: Dictionary = targets.hit_segment(prev, b.pos)
			if not th.is_empty():
				if b.local:
					if b.shell == SHELL_HE:
						targets.splash(th["pos"], HE_SPLASH, HE_DMG, b.shooter, TargetsDef.Weapon.HE)
					else:
						targets.hit(th["id"], AP_DMG, b.shooter, TargetsDef.Weapon.AP)
				if b.shell == SHELL_HE:
					_explode(th["pos"], 0.55)
				else:
					_spark(th["pos"])
				dead = true
		if not dead and not building_boxes.is_empty():
			var bp = _box_hit(prev, b.pos)
			if bp != null:
				if b.shell == SHELL_HE:
					_explode(bp, 0.55)
				else:
					_spark(bp)
				dead = true
		if not dead:
			var g = _ground_hit(prev, b.pos)
			if g != null:
				if b.shell == SHELL_HE:
					_explode(g, 0.55)
				elif b.shell == SHELL_AP:
					_dirt(g)
				else:
					_spark(g)
				dead = true
		if dead or b.age > GUN_LIFETIME:
			if b.node:
				b.node.queue_free()
			bullets.remove_at(i)
			continue
		if b.node:
			_orient_bullet(b)

func _fx_far(p: Vector3) -> bool:
	if heli == null:
		return false
	var dx: float = p.x - heli.pos.x
	var dz: float = p.z - heli.pos.z
	return dx * dx + dz * dz > FX_DIST2

func _spark(p: Vector3) -> void:
	if _fx_far(p):
		return
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.explosiveness = 1.0
	d.amount = 5
	d.lifetime = 0.6
	d.direction = Vector3.UP
	d.spread = 60.0
	d.initial_velocity_min = 2.0
	d.initial_velocity_max = 6.0
	d.gravity = Vector3(0, -6.0, 0)
	d.scale_amount_min = 0.3
	d.scale_amount_max = 0.8
	d.color = Color(0.5, 0.42, 0.3, 0.8)
	d.mesh = puff_mesh
	d.layers = 2                    # искры — на слой вспышки: камера пушки их не видит
	add_child(d)
	d.global_position = p
	d.emitting = true
	get_tree().create_timer(0.8).timeout.connect(d.queue_free)

func _rearm_gun(dt: float) -> void:
	if heli.is_crashed or (gun_ammo >= GUN_AMMO and gun_ammo_ap >= GUN_AP_AMMO):
		gun_acc = 0.0
		return
	var on_pad: bool = (Vector2(heli.pos.x, heli.pos.z) - Terrain.BASE).length() < PAD_RADIUS \
		and heli.agl() < 0.5 and heli.vel.length() < 1.5
	if not on_pad:
		gun_acc = 0.0
		return
	gun_acc += GUN_REARM_RATE * dt
	while gun_acc >= 1.0 and (gun_ammo < GUN_AMMO or gun_ammo_ap < GUN_AP_AMMO):
		gun_acc -= 1.0
		if gun_ammo < GUN_AMMO:
			gun_ammo += 1
		else:
			gun_ammo_ap += 1

func _rearm_atgm(dt: float) -> void:
	if heli.is_crashed or atgm_ammo >= ATGM_AMMO:
		atgm_acc = 0.0
		return
	var on_pad: bool = (Vector2(heli.pos.x, heli.pos.z) - Terrain.BASE).length() < PAD_RADIUS \
		and heli.agl() < 0.5 and heli.vel.length() < 1.5
	if not on_pad:
		atgm_acc = 0.0
		return
	atgm_acc += ATGM_REARM_RATE * dt
	while atgm_acc >= 1.0 and atgm_ammo < ATGM_AMMO:
		atgm_acc -= 1.0
		atgm_ammo += 1
