successfully downloaded text file (SHA: c0648fac18950db9fcf5d5a123f864deb37bfd2c)extends Node3D
# Вооружение: неуправляемые ракеты С-8 в двух блоках на пилонах, подвижная пушка
# (фугасные/бронебойные снаряды, переключение на F) и ПТУР у стрелка.

const Terrain = preload("res://terrain.gd")
const Ballistics = preload("res://ballistics.gd")
const TargetsDef = preload("res://targets.gd")

const FX_DIST := 4000.0
const FX_DIST2 := FX_DIST * FX_DIST

var building_boxes: Array = []

const PYLONS := [Vector3(-2.3, -0.35, -1.2), Vector3(2.3, -0.35, -1.2)]
const ATGM_RAILS := [Vector3(-3.4, -0.2, -1.6), Vector3(3.4, -0.2, -1.6)]
const POD_CAPACITY := 20
const FIRE_INTERVAL := 0.12
const MUZZLE_SPEED := 40.0
const MOTOR_ACCEL := 170.0
const MOTOR_TIME := 1.1
const MOTOR_BLEND := 0.35
const MOTOR_G := 0.15
const SPREAD := 0.004
const LAUNCH_ELEV := 0.0175
const GRAVITY := 9.81
const REARM_RATE := 8.0
# Радиус площадки перезарядки = радиус ремонта (sim.step, 120 м): раньше 14 м —
# посадка в паре десятков метров от центра площадки «съедала» перезарядку
# (ремонт при этом шёл), что выглядело как «на авиабазе не перезаряжает».
const PAD_RADIUS := 120.0

# Ракеты и ПТУР — редкие, пусть живут долго.
const PROJECTILE_MAX_LIFETIME := 120.0
const LIFETIME := PROJECTILE_MAX_LIFETIME
const ATGM_LIFE := PROJECTILE_MAX_LIFETIME
# Снаряды пушки — 20 выстр/сек. 20 секунд = 14 км полёта при 715 м/с.
# Это заведомо больше любой игровой карты. Раньше было 120 с.
const GUN_LIFETIME := 20.0

const ROCKET_DMG := 90.0
const ROCKET_SPLASH := 18.0
const GUN_MOUNT := Vector3(0, -0.75, -4.3)
const GUN_AMMO := 400
const GUN_AP_AMMO := 400
const GUN_INTERVAL := 0.05
const GUN_SPEED := 715.0
# Разброс пушки (СКО, рад): ~2.2 м СКО на 1000 м дальности (снижен вдвое по
# просьбе игрока — гусеничная техника на дистанции стала стабильно достижима).
# CCIP считает идеальную траекторию, попадание гуляет вокруг метки.
const GUN_SPREAD := 0.00225
const SHELL_HE := 0
const SHELL_AP := 1
const SHELL_ATGM := 2
const SHELL_NAMES := ["ФУГАС", "БРОНЕБОЙНЫЙ", "ПТУР"]
const HE_DMG := 14.0
const HE_SPLASH := 7.0
# Осколочный радиус фугасов и ракет ×3 (постройка задачи): по танкам — прежний
# радиус (танки практически неуязвимы для осколков, см. DMG_FACTOR).
const HE_SPLASH_X := 3.0
const AP_DMG := 26.0
const ATGM_SPEED := 300.0
const ATGM_TURN := 3.0
const ATGM_DMG := 190.0
const ATGM_SPLASH := 10.0
const ATGM_AMMO := 8
const ATGM_INTERVAL := 1.2
const ATGM_MUZZLE := 70.0
const ATGM_REARM_RATE := 2.0
const ATGM_G := 0.1
const GUN_YAW_LIM := 1.606
const SELF_SPLASH_R := 9.0
const SELF_SPLASH_DMG := 70.0
const GUN_PITCH_MIN := -1.05
const GUN_YAW_FLAT := 1.117
const GUN_PITCH_UP := 0.384
const GUN_PITCH_AT_YAW_LIM := -0.1222
const GUN_REARM_RATE := 40.0
const TRACER_EVERY := 5

const FX_NEAR := 600.0

# --- FX пулы ---
const FLASH_POOL_SIZE := 24
const EXP_POOL_SIZE   := 64
const DIRT_POOL_SIZE  := 32
const SPARK_POOL_SIZE := 64
const FLASH_LIFE      := 0.45

# --- Пространственный хэш зданий ---
const BOX_CELL := 32.0

signal rocket_launched(pos: Vector3, vel: Vector3, dir: Vector3, inherit: Vector3)
signal cannon_fired(pos: Vector3, vel: Vector3, shell: int)
signal atgm_launched(pos: Vector3, vel: Vector3, dir: Vector3, inherit: Vector3)

class Bullet:
	var pos: Vector3
	var vel: Vector3
	var age := 0.0
	var local := true
	var shooter := 0
	var shell := SHELL_HE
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
	var dir := Vector3.ZERO
	var inherit := Vector3.ZERO
	var guided := false

var heli
var pods := [POD_CAPACITY, POD_CAPACITY]
var rockets: Array = []
var next_pod := 0
var next_rail := 0
var cooldown := 0.0
var locked := false
var rearm_acc := 0.0
var rng := RandomNumberGenerator.new()
var targets
var gun_yaw := 0.0
var gun_pitch := 0.0
var gun_ammo := GUN_AMMO
var gun_ammo_ap := GUN_AP_AMMO
var gun_cd := 0.0
var gun_acc := 0.0
var gun_barrel := 0
var shell_type := SHELL_HE
var atgm_ammo := ATGM_AMMO
var atgm_acc := 0.0
var laser_point := Vector3.ZERO
var laser_valid := false
var muzzle_of: Callable = Callable()
var flash_of: Callable = Callable()
var bullets: Array = []
var tracer_n := 0
var tracer_mesh: BoxMesh
var tracer_mat: StandardMaterial3D
var gun_smoke: Array = []
var tracer_pool: Array[MeshInstance3D] = []

var atgm_light: OmniLight3D
var _laser_cd := 0.0
var _aim_origin := Vector3.ZERO
var _aim_dir := Vector3(0, 0, -1)

var rocket_mesh: CylinderMesh
var rocket_mat: StandardMaterial3D
var flame_mesh: SphereMesh
var flame_mat: StandardMaterial3D
var puff_mesh: SphereMesh

# --- FX пулы ---
var flash_free:   Array[MeshInstance3D] = []
var flash_active: Array[MeshInstance3D] = []
var flash_ttl:    Dictionary = {}
var flash_power:  Dictionary = {}
var flash_mats:   Dictionary = {}
var flash_lights: Dictionary = {}
var flash_mesh_shared: SphereMesh

var exp_free:   Array[CPUParticles3D] = []
var exp_active: Array[CPUParticles3D] = []
var exp_ttl:    Dictionary = {}
var dirt_free:  Array[CPUParticles3D] = []
var dirt_active: Array[CPUParticles3D] = []
var dirt_ttl:   Dictionary = {}
var spark_free: Array[CPUParticles3D] = []
var spark_active: Array[CPUParticles3D] = []
var spark_ttl:  Dictionary = {}

# --- Пространственный хэш ---
var _box_hash: Dictionary = {}
var _box_hash_len: int = -1
var _box_max_y: float = 0.0
var _box_min_y: float = 0.0

# --- Кэш agl на кадр ---
var _agl_cache_frame := -1
var _agl_cache := 0.0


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

	atgm_light = OmniLight3D.new()
	atgm_light.light_color = Color(1.0, 0.7, 0.35)
	atgm_light.light_energy = 0.0
	atgm_light.omni_range = 30.0
	add_child(atgm_light)

	# ---------- пре-сборка FX пулов ----------
	flash_mesh_shared = SphereMesh.new()
	flash_mesh_shared.radius = 1.0
	flash_mesh_shared.height = 2.0

	for i in FLASH_POOL_SIZE:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.7, 0.25, 0.9)
		var m := MeshInstance3D.new()
		m.mesh = flash_mesh_shared
		m.material_override = mat
		m.visible = false
		add_child(m)
		flash_free.append(m)
		flash_mats[m] = mat

		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.65, 0.3)
		light.light_energy = 0.0
		light.omni_range = 40.0
		light.visible = false
		m.add_child(light)
		flash_lights[m] = light

	for i in EXP_POOL_SIZE:
		exp_free.append(_mk_particles(30, 6.0, 90.0, 5.0, 14.0, -2.0, 6.0, 14.0, Color(0.35, 0.30, 0.25, 0.8), 1))
	for i in DIRT_POOL_SIZE:
		dirt_free.append(_mk_particles(24, 3.5, 55.0, 6.0, 14.0, -14.0, 1.5, 4.0, Color(0.42, 0.33, 0.22, 0.9), 1))
	for i in SPARK_POOL_SIZE:
		spark_free.append(_mk_particles(5, 0.8, 60.0, 2.0, 6.0, -6.0, 0.3, 0.8, Color(0.50, 0.42, 0.30, 0.8), 2))


func _mk_particles(amount: int, life: float, spread: float,
		vmin: float, vmax: float, grav_y: float,
		smin: float, smax: float, col: Color, layers_mask: int) -> CPUParticles3D:
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.emitting = false
	d.explosiveness = 1.0
	d.amount = amount
	d.lifetime = life
	d.direction = Vector3.UP
	d.spread = spread
	d.initial_velocity_min = vmin
	d.initial_velocity_max = vmax
	# дым сначала летит быстро и тормозит (взрывной импульс гаснет)
	d.damping_min = 3.0
	d.damping_max = 6.0
	d.gravity = Vector3(0, grav_y, 0)
	d.scale_amount_min = smin
	d.scale_amount_max = smax
	# клубы дыма растут по мере замедления
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.55))
	curve.add_point(Vector2(1.0, 1.6))
	d.scale_amount_curve = curve
	# не исчезают моментально: держат плотность, затем плавно тают
	d.color = col
	d.color_ramp = _fade_ramp()
	d.mesh = puff_mesh
	d.layers = layers_mask
	d.visible = false
	add_child(d)
	return d


# Прозрачность по времени жизни: полная в начале, спад в последней трети.
func _fade_ramp() -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.65, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
	return g


# ---------------------------------------------------------------- API

func capacity() -> int:
	return POD_CAPACITY * PYLONS.size()

func set_ammo(total: int, gun_he: int, gun_ap: int) -> void:
	var t := clampi(total, 0, capacity())
	pods = [mini(POD_CAPACITY, t), maxi(0, t - POD_CAPACITY)]
	gun_ammo = clampi(gun_he, 0, GUN_AMMO)
	gun_ammo_ap = clampi(gun_ap, 0, GUN_AP_AMMO)

func gun_pool() -> int:
	return gun_ammo if shell_type == SHELL_HE else gun_ammo_ap

func gun_cap() -> int:
	return GUN_AMMO if shell_type == SHELL_HE else GUN_AP_AMMO

func _muzzle_body(right: bool) -> Vector3:
	if muzzle_of.is_valid():
		return muzzle_of.call(right)
	return GUN_MOUNT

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

func step_visuals(dt: float) -> void:
	_update_laser(dt)
	_update_rockets(dt)
	_update_bullets(dt)
	_update_atgm_light()
	_step_fx(dt)

func _step_fx(dt: float) -> void:
	_step_flashes(dt)
	_step_particles(exp_active, exp_free, exp_ttl, dt)
	_step_particles(dirt_active, dirt_free, dirt_ttl, dt)
	_step_particles(spark_active, spark_free, spark_ttl, dt)

func _step_flashes(dt: float) -> void:
	var i := flash_active.size() - 1
	while i >= 0:
		var m: MeshInstance3D = flash_active[i]
		var t: float = (flash_ttl[m] as float) - dt
		if t <= 0.0:
			flash_ttl.erase(m)
			flash_power.erase(m)
			m.visible = false
			(flash_lights[m] as OmniLight3D).visible = false
			flash_active.remove_at(i)
			flash_free.append(m)
		else:
			flash_ttl[m] = t
			var k: float = t / FLASH_LIFE
			var power: float = flash_power[m]
			m.scale = Vector3.ONE * lerpf(1.0, 8.0 * power, 1.0 - k)
			(flash_mats[m] as StandardMaterial3D).albedo_color.a = 0.9 * k
			var light: OmniLight3D = flash_lights[m]
			if light.visible:
				light.light_energy = 8.0 * power * k
		i -= 1

func _step_particles(active: Array, free: Array, ttl: Dictionary, dt: float) -> void:
	var i := active.size() - 1
	while i >= 0:
		var n: CPUParticles3D = active[i]
		var t: float = (ttl[n] as float) - dt
		if t <= 0.0:
			ttl.erase(n)
			n.emitting = false
			n.visible = false
			active.remove_at(i)
			free.append(n)
		else:
			ttl[n] = t
		i -= 1

func _update_atgm_light() -> void:
	var best: Variant = null
	for r in rockets:
		if r.guided and r.age < MOTOR_TIME:
			best = r
	if best == null:
		atgm_light.light_energy = 0.0
		return
	atgm_light.light_energy = 5.0
	atgm_light.global_position = best.pos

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
	# дальность лазера не ограничивает пуск: цель можно вести на любой дистанции
	var res: Dictionary = Ballistics.ray_hit(_aim_origin, _aim_dir, 15000.0, targets)
	laser_valid = not res.is_empty()
	if laser_valid:
		laser_point = res["pos"]

# ---------------------------------------------------------------- пуск

func _launch(shooter: int = 0) -> void:
	var p: int = next_pod
	if pods[p] <= 0:
		p = 1 - p
	if pods[p] <= 0:
		cooldown = 0.3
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

func spawn_rocket(rpos: Vector3, rvel: Vector3, local: bool = true, shooter: int = 0,
		rdir: Vector3 = Vector3.ZERO, rinherit: Vector3 = Vector3.ZERO) -> Rocket:
	var r := _make_rocket(rpos, rvel, local, shooter)
	r.dir = rdir if rdir != Vector3.ZERO else rvel.normalized()
	r.inherit = rinherit
	return r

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
	body.rotation.x = PI / 2.0
	r.node.add_child(body)
	r.flame = MeshInstance3D.new()
	r.flame.mesh = flame_mesh
	r.flame.position = Vector3(0, 0, 0.9)
	if atgm:
		r.flame.scale = Vector3.ONE * 3.2
		r.node.add_to_group("heat")   # двигатель ПТУР виден в тепловизоре
	r.node.add_child(r.flame)
	add_child(r.node)
	_orient(r)

	r.trail = _make_trail(atgm)
	add_child(r.trail)
	r.trail.global_position = r.pos
	r.trail.emitting = true
	rockets.append(r)
	return r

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
			_guide_atgm(r, dt)
			r.vel.y -= GRAVITY * ATGM_G * dt
			r.trail.emitting = true
		elif r.age < MOTOR_TIME:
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
		var hit: Variant = null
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
					# осколки ракеты С-8 — радиус ×3; по танкам прежний радиус (heavy_radius)
					targets.splash(hit, ROCKET_SPLASH * HE_SPLASH_X, ROCKET_DMG, r.shooter, TargetsDef.Weapon.HE, ROCKET_SPLASH)
			_kill(i)
			continue
		var life := ATGM_LIFE if r.guided else LIFETIME
		if r.age > life:
			_kill(i)
			continue
		_orient(r)
		r.trail.global_position = r.pos

func _guide_atgm(r: Rocket, dt: float) -> void:
	# нет лазерной точки (прицел в небо или цель дальше лазера) — ПТУР летит просто прямо
	if not laser_valid:
		return
	var to: Vector3 = laser_point - r.pos
	var dist: float = to.length()
	var vdes: float = clampf(dist * 3.0, 80.0, ATGM_SPEED)
	var desired: Vector3 = to / maxf(dist, 0.001) * vdes
	r.vel = r.vel.lerp(desired, minf(1.0, ATGM_TURN * dt))

# ---------------------------------------------------------------- хэш зданий

func _rebuild_box_hash() -> void:
	_box_hash.clear()
	_box_hash_len = building_boxes.size()
	if building_boxes.is_empty():
		_box_max_y = 0.0
		_box_min_y = 0.0
		return
	var first := true
	for i in building_boxes.size():
		var box: Array = building_boxes[i]
		var c: Vector3 = box[0]
		var h: Vector3 = box[1]
		var top: float = c.y + h.y
		var bot: float = c.y - h.y
		if first:
			_box_max_y = top
			_box_min_y = bot
			first = false
		else:
			_box_max_y = maxf(_box_max_y, top)
			_box_min_y = minf(_box_min_y, bot)

		var x0 := int(floor((c.x - h.x) / BOX_CELL))
		var x1 := int(floor((c.x + h.x) / BOX_CELL))
		var y0 := int(floor((c.y - h.y) / BOX_CELL))
		var y1 := int(floor((c.y + h.y) / BOX_CELL))
		var z0 := int(floor((c.z - h.z) / BOX_CELL))
		var z1 := int(floor((c.z + h.z) / BOX_CELL))
		for x in range(x0, x1 + 1):
			for y in range(y0, y1 + 1):
				for z in range(z0, z1 + 1):
					var k := Vector3i(x, y, z)
					var lst = _box_hash.get(k)
					if lst == null:
						lst = []
						_box_hash[k] = lst
					lst.append(i)

func _box_hit(a: Vector3, b: Vector3):
	if building_boxes.is_empty():
		return null
	if _box_hash_len != building_boxes.size():
		_rebuild_box_hash()

	# Оба конца заведомо выше всех зданий — попасть не можем.
	if a.y > _box_max_y and b.y > _box_max_y:
		return null
	# Оба конца заведомо ниже — тоже.
	if a.y < _box_min_y and b.y < _box_min_y:
		return null

	var d := b - a
	var best_t := INF
	var best_p: Variant = null

	var mid := (a + b) * 0.5
	var rad := a.distance_to(b) * 0.5

	var x0 := int(floor((mid.x - rad) / BOX_CELL))
	var x1 := int(floor((mid.x + rad) / BOX_CELL))
	var y0 := int(floor((mid.y - rad) / BOX_CELL))
	var y1 := int(floor((mid.y + rad) / BOX_CELL))
	var z0 := int(floor((mid.z - rad) / BOX_CELL))
	var z1 := int(floor((mid.z + rad) / BOX_CELL))

	var seen := {}
	for cx in range(x0, x1 + 1):
		for cy in range(y0, y1 + 1):
			for cz in range(z0, z1 + 1):
				var lst = _box_hash.get(Vector3i(cx, cy, cz))
				if lst == null:
					continue
				for idx in lst:
					if seen.has(idx):
						continue
					seen[idx] = true
					var box: Array = building_boxes[idx]
					var c: Vector3 = box[0]
					var h: Vector3 = box[1]

					var dx = maxf(0.0, absf(mid.x - c.x) - h.x - rad)
					var dy = maxf(0.0, absf(mid.y - c.y) - h.y - rad)
					var dz = maxf(0.0, absf(mid.z - c.z) - h.z - rad)
					if dx * dx + dy * dy + dz * dz > 0.0:
						continue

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

func _explode(p: Vector3, power: float = 1.0, hurt_self: bool = true, ground: bool = false) -> void:
	var near := true
	if heli != null:
		var fdx: float = p.x - heli.pos.x
		var fdz: float = p.z - heli.pos.z
		var d2: float = fdx * fdx + fdz * fdz
		if d2 > FX_DIST2:
			return
		near = d2 < (FX_NEAR * FX_NEAR)

	var with_light: bool = hurt_self and power >= 1.0 and near
	_use_flash(p, power, with_light)
	_use_explosion_particles(p, power, ground, 30 if hurt_self else 12)

	if hurt_self and heli != null and not heli.is_crashed:
		var lp: Vector3 = heli.rot.inverse() * (p - heli.pos)
		heli.dmg.hit_near(lp, SELF_SPLASH_R * power, SELF_SPLASH_DMG * power)

func _dirt(p: Vector3) -> void:
	if heli != null:
		var fdx: float = p.x - heli.pos.x
		var fdz: float = p.z - heli.pos.z
		if fdx * fdx + fdz * fdz > FX_DIST2:
			return
	if dirt_free.is_empty():
		return
	var d: CPUParticles3D = dirt_free.pop_back()
	d.global_position = p
	d.visible = true
	d.restart()
	d.emitting = true
	dirt_active.append(d)
	dirt_ttl[d] = d.lifetime + 0.2

func _spark(p: Vector3) -> void:
	if heli != null:
		var fdx: float = p.x - heli.pos.x
		var fdz: float = p.z - heli.pos.z
		if fdx * fdx + fdz * fdz > FX_DIST2:
			return
	if spark_free.is_empty():
		return
	var d: CPUParticles3D = spark_free.pop_back()
	d.global_position = p
	d.visible = true
	d.restart()
	d.emitting = true
	spark_active.append(d)
	spark_ttl[d] = d.lifetime + 0.2

func _use_flash(p: Vector3, power: float, with_light: bool) -> void:
	if flash_free.is_empty():
		return
	var m: MeshInstance3D = flash_free.pop_back()
	var mat: StandardMaterial3D = flash_mats[m]
	var light: OmniLight3D = flash_lights[m]

	m.global_position = p + Vector3(0, 0.5, 0)
	m.scale = Vector3.ONE
	mat.albedo_color.a = 0.9
	m.visible = true

	if with_light:
		light.omni_range = 40.0 * power
		light.light_energy = 8.0 * power
		light.visible = true
	else:
		light.light_energy = 0.0
		light.visible = false

	flash_active.append(m)
	flash_ttl[m] = FLASH_LIFE
	flash_power[m] = power

func _use_explosion_particles(p: Vector3, power: float, ground: bool, amount: int) -> void:
	if exp_free.is_empty():
		return
	var d: CPUParticles3D = exp_free.pop_back()
	d.global_position = p
	d.amount = amount
	if ground:
		# полусфера дыма над воронкой: широкий конус вверх, быстрый старт с торможением
		d.spread = 75.0
		d.initial_velocity_min = 9.0 * power
		d.initial_velocity_max = 17.0 * power
		d.gravity = Vector3(0, -8.0, 0)
		d.scale_amount_min = 2.0 * power
		d.scale_amount_max = 4.5 * power
		d.color = Color(0.42, 0.33, 0.22, 0.9)
	else:
		# сферический разлёт (полусфера вверх) — клубы разлетаются и тормозят
		d.spread = 90.0
		d.initial_velocity_min = 6.0 * power
		d.initial_velocity_max = 14.0 * power
		d.gravity = Vector3(0, -2.0, 0)
		d.scale_amount_min = 3.0 * power
		d.scale_amount_max = 6.0 * power
		d.color = Color(0.35, 0.3, 0.25, 0.8)
	d.visible = true
	d.restart()
	d.emitting = true
	exp_active.append(d)
	exp_ttl[d] = d.lifetime + 0.2

# ---------------------------------------------------------------- перезарядка

func _agl() -> float:
	var f := Engine.get_process_frames()
	if f != _agl_cache_frame:
		_agl_cache = heli.agl()
		_agl_cache_frame = f
	return _agl_cache

func _rearm(dt: float) -> void:
	if heli.is_crashed or ammo_total() >= capacity():
		rearm_acc = 0.0
		return
	var on_pad: bool = Terrain.near_pad(heli.pos.x, heli.pos.z, PAD_RADIUS) \
		and _agl() < 0.5 and heli.vel.length() < 1.5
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

func gun_pitch_max() -> float:
	var a := absf(gun_yaw)
	if a <= GUN_YAW_FLAT:
		return GUN_PITCH_UP
	var slope := (GUN_PITCH_AT_YAW_LIM - GUN_PITCH_UP) / (GUN_YAW_LIM - GUN_YAW_FLAT)
	return clampf(GUN_PITCH_UP + (a - GUN_YAW_FLAT) * slope, GUN_PITCH_AT_YAW_LIM, GUN_PITCH_UP)

func _yaw_max_for_pitch(pitch: float) -> float:
	if pitch <= GUN_PITCH_AT_YAW_LIM:
		return GUN_YAW_LIM
	var slope := (GUN_PITCH_AT_YAW_LIM - GUN_PITCH_UP) / (GUN_YAW_LIM - GUN_YAW_FLAT)
	return clampf(GUN_YAW_FLAT + (pitch - GUN_PITCH_UP) / slope, GUN_YAW_FLAT, GUN_YAW_LIM)

func set_gun_aim_abs(yaw: float, pitch: float) -> void:
	if heli != null and heli.dmg.turret_jammed():
		return
	gun_yaw = yaw
	gun_pitch = pitch

func aim_gun(dyaw: float, dpitch: float) -> void:
	var slew := 1.0
	if heli != null:
		if heli.dmg.turret_jammed():
			return
		slew = heli.dmg.turret_factor()
	dyaw *= slew
	dpitch *= slew
	var side := signf(gun_yaw) if gun_yaw != 0.0 else (signf(dyaw) if dyaw != 0.0 else 1.0)
	var a := absf(gun_yaw)
	var da := side * dyaw
	var s := (GUN_PITCH_AT_YAW_LIM - GUN_PITCH_UP) / (GUN_YAW_LIM - GUN_YAW_FLAT)
	var a2 := a + da
	var p2 := gun_pitch + dpitch
	if da >= 0.0 and p2 > GUN_PITCH_AT_YAW_LIM and a2 > _yaw_max_for_pitch(p2) and dpitch > s * da:
		var k := 1.0 / (1.0 + s * s)
		var w := (da + dpitch * s) * k
		a2 = clampf(a + w, GUN_YAW_FLAT, GUN_YAW_LIM)
		p2 = clampf(gun_pitch + w * s, GUN_PITCH_AT_YAW_LIM, GUN_PITCH_UP)
	else:
		if a2 < 0.0:
			side = -side
			a2 = minf(-a2, GUN_YAW_LIM)
		else:
			a2 = minf(a2, GUN_YAW_LIM)
		p2 = clampf(p2, GUN_PITCH_MIN, GUN_PITCH_UP)
	gun_yaw = side * a2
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
	# разброс: случайный увод снаряда от идеальной линии ствола
	var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var ax := dir.cross(up).normalized()
	var ay := ax.cross(dir)
	dir = (dir + ax * rng.randfn(0.0, GUN_SPREAD) + ay * rng.randfn(0.0, GUN_SPREAD)).normalized()
	var right := gun_barrel == 0
	var muzzle: Vector3 = heli.pos + rot * _muzzle_body(right)
	gun_barrel = 1 - gun_barrel
	if flash_of.is_valid():
		flash_of.call(right)
	_muzzle_smoke(right, muzzle)
	var v: Vector3 = heli.vel + dir * GUN_SPEED
	spawn_bullet(muzzle, v, true, shooter, shell_type)
	cannon_fired.emit(muzzle, v, shell_type)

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
		b.node = _get_tracer()
		_orient_bullet(b)
	bullets.append(b)

func _get_tracer() -> MeshInstance3D:
	var m: MeshInstance3D
	if tracer_pool.is_empty():
		m = MeshInstance3D.new()
		m.mesh = tracer_mesh
		m.add_to_group("heat")   # трассер горячего выстрела виден в тепловизоре
		add_child(m)
	else:
		m = tracer_pool.pop_back()
		m.visible = true
	return m

func _release_tracer(m: MeshInstance3D) -> void:
	m.visible = false
	tracer_pool.append(m)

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
						# осколки фугаса — радиус ×3; по танкам прежний радиус (heavy_radius)
						targets.splash(th["pos"], HE_SPLASH * HE_SPLASH_X, HE_DMG, b.shooter, TargetsDef.Weapon.HE, HE_SPLASH)
					else:
						targets.hit(th["id"], AP_DMG, b.shooter, TargetsDef.Weapon.AP)
				if b.shell == SHELL_HE:
					_explode(th["pos"], 0.8)
				else:
					_spark(th["pos"])
				dead = true
		if not dead and not building_boxes.is_empty():
			var bp: Variant = _box_hit(prev, b.pos)
			if bp != null:
				if b.shell == SHELL_HE:
					_explode(bp, 0.8)
				else:
					_spark(bp)
				dead = true
		if not dead:
			var g: Variant = _ground_hit(prev, b.pos)
			if g != null:
				if b.shell == SHELL_HE:
					_explode(g, 0.8, true, true)
				elif b.shell == SHELL_AP:
					_dirt(g)
				else:
					_spark(g)
				dead = true
		if dead or b.age > GUN_LIFETIME:
			if b.node:
				_release_tracer(b.node)
				b.node = null
			if not dead:
				_explode(b.pos, 0.55, false, false)
			bullets.remove_at(i)
			continue
		if b.node:
			_orient_bullet(b)

func _rearm_gun(dt: float) -> void:
	if heli.is_crashed or (gun_ammo >= GUN_AMMO and gun_ammo_ap >= GUN_AP_AMMO):
		gun_acc = 0.0
		return
	var on_pad: bool = Terrain.near_pad(heli.pos.x, heli.pos.z, PAD_RADIUS) \
		and _agl() < 0.5 and heli.vel.length() < 1.5
	if not on_pad:
		gun_acc = 0.0
		return
	gun_acc += GUN_REARM_RATE * dt
	while gun_acc >= 1.0 and (gun_ammo < GUN_AMMO or gun_ammo_ap < GUN_AP_AMMO):
		gun_acc -= 1.0
		# оба пула пополняются параллельно (по большей доле дефицита): раньше ББ
		# ждал полного ФУГАСа — у стрелка на авиабазе ББ «не перезаряжался»
		var he_left := float(GUN_AMMO - gun_ammo)
		var ap_left := float(GUN_AP_AMMO - gun_ammo_ap)
		if ap_left * float(GUN_AMMO) > he_left * float(GUN_AP_AMMO):
			gun_ammo_ap += 1
		else:
			gun_ammo += 1

func _rearm_atgm(dt: float) -> void:
	if heli.is_crashed or atgm_ammo >= ATGM_AMMO:
		atgm_acc = 0.0
		return
	var on_pad: bool = Terrain.near_pad(heli.pos.x, heli.pos.z, PAD_RADIUS) \
		and _agl() < 0.5 and heli.vel.length() < 1.5
	if not on_pad:
		atgm_acc = 0.0
		return
	atgm_acc += ATGM_REARM_RATE * dt
	while atgm_acc >= 1.0 and atgm_ammo < ATGM_AMMO:
		atgm_acc -= 1.0
		atgm_ammo += 1
