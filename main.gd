extends Node3D
# Ми-24 от первого лица. Физика живёт в heli.gd, здесь — мир, камера, HUD, звук, ввод.

const Ctl = preload("res://ctl.gd")
const Hud = preload("res://hud.gd")
const Cockpit = preload("res://cockpit.gd")
const Heli = preload("res://heli.gd")
const Terrain = preload("res://terrain.gd")

const Weapons = preload("res://weapons.gd")
const Targets = preload("res://targets.gd")
const Ballistics = preload("res://ballistics.gd")

const EYE := Vector3(-0.028, 0.45, -3.5)   # глаз лётчика в осях корпуса (кресло пилота в Ми-35М)
const GUNNER_SEAT := Vector3(0, 0.32, -4.05)   # кресло стрелка в носовой остеклённой кабине
# Реальный контур прицельного стекла, снят с граней остекления Mi-35M.obj (материал 2dabbeb3),
# в осях корпуса: X — вправо, Y — вверх, Z — вперёд. Проецируется на экран в update_reticle.
const SIGHT_GLASS: Array[Vector3] = [
	Vector3(0.075, 0.361, -3.992),
	Vector3(-0.130, 0.361, -3.992),
	Vector3(-0.130, 0.443, -3.951),
	Vector3(-0.128, 0.459, -3.942),
	Vector3(-0.124, 0.474, -3.934),
	Vector3(-0.116, 0.488, -3.926),
	Vector3(-0.106, 0.501, -3.919),
	Vector3(-0.093, 0.512, -3.912),
	Vector3(-0.079, 0.520, -3.907),
	Vector3(-0.063, 0.527, -3.903),
	Vector3(-0.045, 0.531, -3.901),
	Vector3(-0.027, 0.532, -3.900),
	Vector3(-0.009, 0.531, -3.901),
	Vector3(0.008, 0.527, -3.903),
	Vector3(0.024, 0.520, -3.907),
	Vector3(0.039, 0.512, -3.912),
	Vector3(0.051, 0.501, -3.919),
	Vector3(0.062, 0.488, -3.926),
	Vector3(0.069, 0.474, -3.934),
	Vector3(0.074, 0.459, -3.942),
	Vector3(0.075, 0.443, -3.951),
]
const WORLD_SEED := 12345                  # общий seed: у всех клиентов мир одинаковый

# Интенсивность тряски камеры: 0 — нет, 0.3 — мягко, 1 — как раньше.
const SHAKE := 0.1
const SHAKE_HZ := 12.0

const CFG_PATH := "user://settings.cfg"   # настройки камер/прицела из меню F1
const NECK := Vector3(0, -0.10, 0.12)   # шея относительно глаз: голова поворачивается вокруг неё
const HEAD_YAW := 2.1                   # макс. поворот вбок, рад (~120°)
const HEAD_UP := 0.75
const HEAD_DOWN := 0.55                 # можно заглянуть вниз
const HEAD_SIDE := 0.35                 # сдвиг головы вбок к борту у краёв обзора, м
const HEAD_SIDE_STOP := 1.92            # движение головы замирает здесь (~110°), дальше можно только вращаться до HEAD_YAW
const HEAD_SIDE_STOP_GUNNER_L := 1.658  # у стрелка движение влево замирает здесь (~95°)
const HEAD_SIDE_STOP_GUNNER_R := 1.571  # у стрелка движение вправо замирает здесь (~90°)
const HEAD_DIP := 0.12                  # пилот: при повороте вправо голова опускается вниз вместе с поворотом, рад
const HEAD_LEAN := 0.30                 # подача головы вперёд при повороте, м (слабее — не мешает обзору)
const GUNNER_RAISE := 0.15              # подъём головы стрелка при повороте вбок, м (борта мешают смотреть)

enum Seat { PILOT, GUNNER }
const GUN_SENS := 0.0016        # рад/пиксель при FOV пилота; при зуме масштабируется
const FOV_PILOT := 80.0
const FOV_MIN := 8.0
const FOV_MAX := 60.0
const ZOOM_FOV := 30.0        # ПКМ у пилота: удержание — приближение
const GUN_FOV0 := 35.0        # стартовый FOV камеры стрелка
# Одиночная игра: пока ты стрелок, вертолётом управляют клавиши/джойстик.
# В коопе: SOLO = false, и пилотское управление применяется только при seat == PILOT.
const SOLO := true

var seat: int = Seat.PILOT
var gun_fov := GUN_FOV0
var pilot_fov := FOV_PILOT
var seat_fov := FOV_PILOT   # fov стрелка, пока он сидит в кабине (колесо мыши)
var rmb_zoom := false     # ПКМ у пилота — переключатель зума
var gun_cam_on := false   # ПКМ у стрелка — переключатель камеры из пушки
const CULL_ALL := 0xFFFFF                    # все слои
const CULL_NO_GUN_FX := 0xFFFFF & ~(1 << 1)  # без слоя 2: вспышка/искры своей пушки не рендерятся
# Сдвиги камер (в осях корпуса) — меняются в меню F1, сохраняются в user://settings.cfg
const CFG_VER := 6   # версия настроек: не совпала — сброс к дефолту
var gunner_seat_off := Vector3(0, -0.51, -0.70)   # кресло стрелка (дефолт по замерам игрока)
var gunner_eye_off := Vector3(-0.053, -0.149, -0.054) # тонкая подстройка от «глаза» прицела (линзы); дефолт = прежняя калибровка игрока
var pilot_eye_off := Vector3(0, 0.07, 0.05)       # камера пилота (дефолт по замерам игрока)
var targets
var heli
var ctl
var hud
var cam: Camera3D
var cockpit
var rng := RandomNumberGenerator.new()
var weapons

var head := Vector2.ZERO        # x — рыскание (+ влево), y — тангаж (+ вверх)
var hat_active := false
var head_min := Vector2.ZERO
var head_max := Vector2.ZERO
var shake_t := 0.0

var snd: AudioStreamPlayer
var lp := 0.0
var ph_b := 0.0
var ph_t := 0.0

func _ready() -> void:
	rng.seed = WORLD_SEED
	heli = Heli.new()
	ctl = Ctl.new()
	load_settings()   # сдвиги камер — до построения меню
	build_world()
	weapons = Weapons.new()
	weapons.heli = heli
	add_child(weapons)
	heli.reset_done.connect(weapons.reload)
	targets = Targets.new()
	add_child(targets)
	targets.spawn(WORLD_SEED)
	weapons.targets = targets
	targets.destroyed.connect(_on_target_destroyed)
	build_cockpit()
	snd = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.15
	snd.stream = gen
	add_child(snd)
	snd.play()
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.ctl = ctl
	hud.game = self
	layer.add_child(hud)
	load_settings()   # повторно — настройки прицела уходят в hud
	# HUD подписывается на события вертолёта, а не наоборот
	heli.crashed.connect(func(m: String): hud.crash_msg = m)
	heli.reset_done.connect(func(): hud.crash_msg = "")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ---------------------------------------------------------------- мир

func tcol(h: float) -> Color:
	var c := Color("61753f").lerp(Color("8a7a58"), clampf(h / 28.0, 0.0, 1.0))
	var k := rng.randf_range(0.93, 1.07)
	return Color(c.r * k, c.g * k, c.b * k)

func tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var col := tcol((a.y + b.y + c.y) / 3.0)
	for v in [a, b, c]:
		st.set_color(col)
		st.add_vertex(v)

func build_world() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.fog_enabled = true
	env.fog_light_color = Color("a9bfcc")
	env.fog_density = 0.0004
	env.fog_sky_affect = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	# рельеф
	var n := 160
	var size := 8000.0
	var grid_step := size / n
	var hs := PackedFloat32Array()
	hs.resize((n + 1) * (n + 1))
	for i in n + 1:
		for j in n + 1:
			hs[i * (n + 1) + j] = Terrain.height(-size / 2 + i * grid_step, -size / 2 + j * grid_step)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		for j in n:
			var x0 := -size / 2 + i * grid_step
			var z0 := -size / 2 + j * grid_step
			var a := Vector3(x0, hs[i * (n + 1) + j], z0)
			var b := Vector3(x0 + grid_step, hs[(i + 1) * (n + 1) + j], z0)
			var c := Vector3(x0, hs[i * (n + 1) + j + 1], z0 + grid_step)
			var d := Vector3(x0 + grid_step, hs[(i + 1) * (n + 1) + j + 1], z0 + grid_step)
			tri(st, a, b, c)
			tri(st, b, d, c)
	st.generate_normals()
	var tm := StandardMaterial3D.new()
	tm.vertex_color_use_as_albedo = true
	tm.roughness = 1.0
	tm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var terr := MeshInstance3D.new()
	terr.mesh = st.commit()
	terr.material_override = tm
	add_child(terr)
	# площадка
	var pad := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 14.0
	pm.bottom_radius = 14.0
	pm.height = 0.3
	pad.mesh = pm
	pad.position = Vector3(0, 0.15, 0)
	var padm := StandardMaterial3D.new()
	padm.albedo_color = Color("4a4a48")
	pad.material_override = padm
	add_child(pad)
	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 10.0
	rm.bottom_radius = 10.0
	rm.height = 0.02
	ring.mesh = rm
	ring.position = Vector3(0, 0.32, 0)
	var ringm := StandardMaterial3D.new()
	ringm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = ringm
	add_child(ring)
	# деревья
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 2.2
	cone.height = 9.0
	cone.radial_segments = 5
	cone.rings = 1
	var tmm := MultiMesh.new()
	tmm.transform_format = MultiMesh.TRANSFORM_3D
	tmm.mesh = cone
	tmm.instance_count = 900
	for i in 900:
		var p := Vector2(rng.randf_range(-2800, 2800), rng.randf_range(-2800, 2800))
		while p.length() < 90.0:
			p = Vector2(rng.randf_range(-2800, 2800), rng.randf_range(-2800, 2800))
		var s := rng.randf_range(0.7, 1.7)
		tmm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(p.x, Terrain.height(p.x, p.y) + 4.5 * s, p.y)))
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = tmm
	var trm := StandardMaterial3D.new()
	trm.albedo_color = Color("2f4a2a")
	tmi.material_override = trm
	add_child(tmi)
	# здания
	var bmm := MultiMesh.new()
	bmm.transform_format = MultiMesh.TRANSFORM_3D
	bmm.use_colors = true
	bmm.mesh = BoxMesh.new()
	bmm.instance_count = 70
	for i in 70:
		var p := Vector2(rng.randf_range(-1800, 1800), rng.randf_range(-1800, 1800))
		while p.length() < 120.0:
			p = Vector2(rng.randf_range(-1800, 1800), rng.randf_range(-1800, 1800))
		var sc := Vector3(rng.randf_range(8, 26), rng.randf_range(5, 16), rng.randf_range(8, 26))
		bmm.set_instance_transform(i, Transform3D(Basis().scaled(sc), Vector3(p.x, Terrain.height(p.x, p.y) + sc.y * 0.5 - 1.0, p.y)))
		bmm.set_instance_color(i, Color.from_hsv(rng.randf_range(0.08, 0.14), 0.12, rng.randf_range(0.5, 0.75)))
	var bmi := MultiMeshInstance3D.new()
	bmi.multimesh = bmm
	var bm := StandardMaterial3D.new()
	bm.vertex_color_use_as_albedo = true
	bmi.material_override = bm
	add_child(bmi)

func build_cockpit() -> void:
	cam = Camera3D.new()
	cam.fov = 80.0
	cam.near = 0.03
	cam.far = 9000.0
	add_child(cam)
	cam.make_current()
	cockpit = Cockpit.new()
	add_child(cockpit)
	if not cockpit.build():
		push_warning("Кабина не загрузилась: проверь путь к Mi-35M.obj в cockpit.gd")
		cockpit.queue_free()
		cockpit = null
	else:
		weapons.muzzle_of = cockpit.gun_muzzle_body
		weapons.flash_of = cockpit.flash_muzzle

# ---------------------------------------------------------------- ввод

func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not hud.menu_open:
		# у стрелка мышью водит пушку только при зажатой ПКМ (камера из пушки), иначе — обычный обзор головы
		if seat == Seat.GUNNER and gun_cam_on:
			var s: float = GUN_SENS * (cam.fov / FOV_PILOT)
			weapons.aim_gun(-e.relative.x * s, -e.relative.y * s)
		else:
			hat_active = false
			head.x = clampf(head.x - e.relative.x * 0.0022, -HEAD_YAW, HEAD_YAW)
			head.y = clampf(head.y - e.relative.y * 0.0022, -HEAD_DOWN, HEAD_UP)
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT and not hud.menu_open:
		# ПКМ — переключатель: у пилота зум, у стрелка камера из пушки
		if seat == Seat.GUNNER:
			gun_cam_on = not gun_cam_on
		else:
			rmb_zoom = not rmb_zoom
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_MIDDLE:
		head = Vector2.ZERO
	elif e is InputEventMouseButton and e.pressed and not hud.menu_open and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		var f := 0.85 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.85
		if seat == Seat.GUNNER and gun_cam_on:
			gun_fov = clampf(gun_fov * f, FOV_MIN, FOV_MAX)
		elif seat == Seat.GUNNER:
			seat_fov = clampf(seat_fov * f, FOV_MIN, FOV_PILOT)
		else:
			pilot_fov = clampf(pilot_fov * f, FOV_MIN, FOV_PILOT)
	elif e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_TAB and not hud.menu_open:
		toggle_seat()
		get_viewport().set_input_as_handled()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_R:
			heli.reset()
		elif e.keycode == KEY_F1 or e.keycode == KEY_ESCAPE:
			hud.toggle_menu()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if hud.menu_open else Input.MOUSE_MODE_CAPTURED
		elif e.keycode == KEY_C:
			head = Vector2.ZERO
			pilot_fov = FOV_PILOT
			seat_fov = FOV_PILOT
			gun_fov = GUN_FOV0
			rmb_zoom = false
			gun_cam_on = false
		elif e.keycode == KEY_X:
			head_min = head
			head_max = head
		elif e.keycode == KEY_F4:
			hud.show_panel = not hud.show_panel
		elif e.keycode == KEY_F5:
			targets.respawn()

# Единственное место, где устройство ввода превращается в команду вертолёту.
func pilot_cmd(dt: float) -> Dictionary:
	var r: Dictionary = ctl.read(dt)
	return {
		"pit": r["pit"],
		"rol": r["rol"],
		"yaw": r["yaw"],
		"col_abs": r["col_abs"],
		"dcol": r["dcol"],
		"snappy": r["pad"],
	}
	
	# ЛКМ, пробел или кнопка 0 джойстика (курок)
func fire_pressed() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		or Input.is_key_pressed(KEY_SPACE) \
		or ctl.pad_button(0)

func toggle_seat() -> void:
	seat = Seat.GUNNER if seat == Seat.PILOT else Seat.PILOT
	rmb_zoom = false
	gun_cam_on = false

func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("camera", "version", CFG_VER)
	c.set_value("camera", "gunner_off", gunner_eye_off)
	c.set_value("camera", "pilot_off", pilot_eye_off)
	c.set_value("camera", "gunner_seat", gunner_seat_off)
	c.set_value("camera", "seat_fov", seat_fov)
	c.save(CFG_PATH)

func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(CFG_PATH) != OK:
		return
	if int(c.get_value("camera", "version", 0)) != CFG_VER:
		return   # настройки старой версии с испорченными значениями — берём дефолт
	var g: Vector3 = c.get_value("camera", "gunner_off", gunner_eye_off)
	gunner_eye_off = g
	var p: Vector3 = c.get_value("camera", "pilot_off", pilot_eye_off)
	pilot_eye_off = p
	var s: Vector3 = c.get_value("camera", "gunner_seat", gunner_seat_off)
	gunner_seat_off = s
	var sf: float = c.get_value("camera", "seat_fov", seat_fov)
	seat_fov = sf

func _on_target_destroyed(id: int, _killer: int) -> void:
	weapons._explode(targets.get_pos(id))

# Пилот: ЛКМ/пробел/курок — ракеты, G — пушка по текущей наводке.
# Стрелок: ЛКМ/пробел/курок — пушка, ПКМ/F/кнопка 1 — ракеты.
func cannon_pressed() -> bool:
	if seat == Seat.GUNNER:
		return fire_pressed()
	return Input.is_key_pressed(KEY_G)

func rocket_pressed() -> bool:
	if seat == Seat.GUNNER:
		return Input.is_key_pressed(KEY_F) or ctl.pad_button(1)   # ПКМ занята камерой пушки
	return fire_pressed()

func _physics_process(dt: float) -> void:
	if hud.menu_open:
		return
	if cockpit:
		cockpit.set_gun_pose(weapons.gun_yaw, weapons.gun_pitch)   # до step: пуля летит из дула текущей наводки
	weapons.step(dt, rocket_pressed(), cannon_pressed())
	if heli.is_crashed:
		if ctl.pad_button(0):
			heli.reset()
		return
	heli.step(dt, pilot_cmd(dt))

# ---------------------------------------------------------------- камера, HUD, звук

func _process(d: float) -> void:
	# после сворачивания/разворачивания окна система снимает захват мыши — возвращаем
	if not hud.menu_open and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var vib: float = 0.0 if heli.is_crashed else (0.003 * heli.i_col + 0.00004 * heli.vel.length()) * SHAKE
	# голова: ограниченный поворот вокруг шеи (мышь, хэт джойстика)
	var hv: Vector2 = ctl.hat()
	if hv != Vector2.ZERO:
		hat_active = true
		head.x = move_toward(head.x, -hv.x * HEAD_YAW * 0.85, 4.0 * d)
		head.y = move_toward(head.y, hv.y * (HEAD_UP if hv.y > 0.0 else HEAD_DOWN), 3.0 * d)
	elif hat_active:
		head = head.move_toward(Vector2.ZERO, 3.0 * d)
		if head.length() < 0.01:
			hat_active = false
	head_min = head_min.min(head)
	head_max = head_max.max(head)
	hud.head_info = "Голова (влево +, вверх +): %+.0f° / %+.0f°   · крайние: рыскание %.0f…%.0f°, тангаж %.0f…%.0f°   · X — сбросить" % [rad_to_deg(head.x), rad_to_deg(head.y), rad_to_deg(head_min.x), rad_to_deg(head_max.x), rad_to_deg(head_min.y), rad_to_deg(head_max.y)]

	var gunner := seat == Seat.GUNNER
	var gun_cam := gunner and gun_cam_on
	hud.gun_cam = gun_cam
	var tfov: float = gun_fov if gun_cam else (seat_fov if gunner else (ZOOM_FOV if seat == Seat.PILOT and rmb_zoom else pilot_fov))
	cam.fov = lerpf(cam.fov, tfov, 1.0 - exp(-d * 10.0))
	# у камеры пушки свой состав сцены: эффекты выстрела (слой 2) в неё не попадают
	cam.cull_mask = CULL_NO_GUN_FX if gun_cam else CULL_ALL
	if cockpit:
		cockpit.set_optic_visible(not gun_cam)
	var rot: Quaternion = heli.rot
	var pos: Vector3 = heli.pos
	# смещение к борту и подача вперёд — только у краёв обзора, при обычном повороте головы их нет
	var ax := absf(head.x)
	# вся движуха головы (сдвиг вбок, подача вперёд, подъём) замирает у краёв: у пилота ~110°, у стрелка влево ~95° и вправо ~90°; дальше только вращение до 120°
	var stop := HEAD_SIDE_STOP
	if gunner:
		stop = HEAD_SIDE_STOP_GUNNER_L if head.x > 0.0 else HEAD_SIDE_STOP_GUNNER_R
	var edge_stop := clampf((ax - HEAD_YAW * 0.6) / (stop - HEAD_YAW * 0.6), 0.0, 1.0)
	var ax_stop := minf(ax, stop)
	# пилот: при повороте вправо голова слегка опускается вниз вместе с поворотом
	var dip := 0.0
	if not gunner:
		dip = clampf(-head.x, 0.0, HEAD_YAW) / HEAD_YAW * HEAD_DIP
	var hb := Basis.from_euler(Vector3(head.y - dip, head.x, 0.0))
	# у краёв обзора голова не наклоняется, а смещается к борту, куда смотрит пилот
	var lean_v := Vector3(-signf(head.x) * ax_stop / HEAD_YAW * HEAD_SIDE * edge_stop, 0.0, -edge_stop * HEAD_LEAN)
	var eye: Vector3
	if gun_cam:
		# обзор стрелка — от «глаза» физической камеры-прицела справа: как глаз в голове,
		# он крутится вместе с головкой и физически перемещается; подстройка — gunner_eye_off (F1)
		var cam_off: Vector3 = weapons.GUN_MOUNT
		if cockpit:
			cam_off = cockpit.optic_cam_body() + gunner_eye_off
		eye = pos + rot * cam_off
	elif gunner:
		# при повороте вбок голова ещё и поднимается: борта мешают смотреть
		var raise := ax_stop / HEAD_YAW * GUNNER_RAISE
		eye = pos + rot * (GUNNER_SEAT + gunner_seat_off + NECK + lean_v + Vector3(0, raise, 0)) + (Basis(rot) * hb) * (-NECK)
	else:
		eye = pos + rot * (EYE + pilot_eye_off + NECK + lean_v) + (Basis(rot) * hb) * (-NECK)
	# плавная вибрация винта вместо покадрового рандома
	shake_t += d
	eye += Vector3(
		sin(shake_t * TAU * SHAKE_HZ) * 0.5,
		sin(shake_t * TAU * (SHAKE_HZ * 1.27)),
		sin(shake_t * TAU * (SHAKE_HZ * 0.83)) * 0.4
	) * vib
	eye.y = maxf(eye.y, Terrain.height(eye.x, eye.z) + 0.3)     # камера не уходит под землю
	var cb: Basis = Basis(rot) * (weapons.gun_basis() if gun_cam else hb)
	cam.global_transform = Transform3D(cb, eye)
	if cockpit:
		cockpit.global_transform = Transform3D(Basis(rot), pos)

	hud.pitch = heli.pitch_rad()
	hud.roll = heli.roll_rad()
	hud.speed = heli.speed_kmh()
	hud.alt = heli.agl()
	hud.vs = heli.vel.y
	hud.hdg = heli.heading_deg()
	hud.col = heli.i_col
	hud.ammo = weapons.ammo_total()
	hud.ammo_max = weapons.capacity()
	hud.seat = seat
	hud.gun_ammo = weapons.gun_ammo
	hud.gun_cap = weapons.GUN_AMMO
	hud.gun_yaw = weapons.gun_yaw
	hud.gun_pitch = weapons.gun_pitch
	hud.gun_limited = absf(weapons.gun_yaw) >= weapons.GUN_YAW_LIM - 0.005 \
		or weapons.gun_pitch <= weapons.GUN_PITCH_MIN + 0.005 or weapons.gun_pitch >= weapons.gun_pitch_max() - 0.005
	hud.fov = cam.fov
	hud.tgt_alive = targets.alive_count()
	hud.tgt_total = targets.total()
	hud.markers = build_markers()
	fill_audio()
	update_reticle(pos, rot)
	update_sight(pos, rot)

# Баллистический вычислитель. Пилот: CCIP — непрерывный расчёт точки падения
# С-8 и пушки от текущих положения/скорости вертолёта, без дальномера.
# Стрелок: лазерная дальность, пиппер с поправкой на падение, захват, упреждение.
func update_sight(pos: Vector3, rot: Quaternion) -> void:
	hud.rng_valid = false
	hud.ball_vis = false
	hud.lead_vis = false
	hud.lock_vis = false
	hud.gun_mark_vis = false
	hud.tof = 0.0
	if heli.is_crashed:
		return
	var gunner := seat == Seat.GUNNER and gun_cam_on
	if gunner:
		var origin: Vector3 = weapons.gun_muzzle_world()
		var dir: Vector3 = weapons.gun_dir_world()
		var res := Ballistics.ray_hit(origin, dir, 4500.0, targets)
		if res.is_empty():
			return
		var dist: float = res["dist"]
		var t_id: int = res["id"]
		hud.rng_dist = dist
		hud.rng_id = t_id
		hud.rng_valid = true
		var rh: float = dist * sqrt(maxf(0.0001, 1.0 - dir.y * dir.y))
		var v0: float = weapons.GUN_SPEED + maxf(0.0, heli.vel.dot(dir))
		hud.ball_kind = "ПУШКА"
		hud.tof = Ballistics.gun_tof(v0, dist)
		var elev: float = Ballistics.gun_elevation(v0, rh)
		var rb := rot * Vector3.RIGHT
		var pip := origin + (Quaternion(rb, elev) * dir).normalized() * dist
		if not cam.is_position_behind(pip):
			hud.ball_pos = cam.unproject_position(pip)
			hud.ball_vis = true
		if t_id >= 0:
			var lt: Vector3 = targets.get_pos(t_id) + Vector3(0, 1.6, 0)
			if not cam.is_position_behind(lt):
				hud.lock_pos = cam.unproject_position(lt)
				hud.lock_vis = true
			var lead := Ballistics.lead_point(lt, targets.target_vel(t_id), origin, heli.vel, v0)
			if not cam.is_position_behind(lead["pos"]):
				hud.lead_pos = cam.unproject_position(lead["pos"])
				hud.lead_vis = true
	else:
		var fwd := rot * Vector3(0, 0, -1)
		var rdir: Vector3 = (fwd + rot * Vector3.UP * weapons.LAUNCH_ELEV).normalized()
		var launch: Vector3 = pos + rot * (weapons.PYLONS[0] + weapons.PYLONS[1]) * 0.5
		var rsol := Ballistics.impact_point(launch, heli.vel + rdir * weapons.MUZZLE_SPEED, weapons.MOTOR_ACCEL, weapons.MOTOR_TIME, weapons.LIFETIME, targets)
		if not rsol.is_empty() and not cam.is_position_behind(rsol["pos"]):
			hud.ball_pos = cam.unproject_position(rsol["pos"])
			hud.ball_kind = "С-8"
			hud.tof = rsol["tof"]
			hud.ball_vis = true
		var gsol := Ballistics.impact_point(weapons.gun_muzzle_world(), heli.vel + weapons.gun_dir_world() * weapons.GUN_SPEED, 0.0, 0.0, weapons.GUN_LIFETIME, targets)
		hud.gun_mark_vis = not gsol.is_empty() and not cam.is_position_behind(gsol["pos"])
		if hud.gun_mark_vis:
			hud.gun_mark = cam.unproject_position(gsol["pos"])


func build_markers() -> Array:
	var out := []
	for tg in targets.targets:
		if not tg.alive:
			continue
		var p: Vector3 = tg.pos + Vector3(0, 2.5, 0)
		if cam.is_position_behind(p):
			continue
		var dist := cam.global_position.distance_to(p)
		if dist > 3500.0:
			continue
		out.append({"p": cam.unproject_position(p), "d": dist, "hp": tg.hp / tg.max_hp, "kind": tg.kind})
	return out

func update_reticle(pos: Vector3, rot: Quaternion) -> void:
	# у стрелка прицел пилота не показывается: в камере из пушки у него свой HUD
	if seat == Seat.GUNNER:
		hud.reticle_visible = false
		return
	# реальный контур прицельного стекла из модели: проецируем его на экран,
	# поэтому контур всегда совпадает со стеклом и даёт честный параллакс
	var poly := PackedVector2Array()
	for v in SIGHT_GLASS:
		var w := pos + rot * v
		if cam.is_position_behind(w):
			hud.reticle_visible = false
			return
		poly.append(cam.unproject_position(w))
	hud.glass_poly = poly
	hud.reticle_visible = true

func fill_audio() -> void:
	var pb := snd.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var col: float = heli.i_col
	var rate := 22050.0
	var bf := 12.0 + col * 10.0
	var tf := 160.0 + col * 60.0
	var amp := 0.05 if heli.is_crashed else 0.35
	var a := 0.04 + col * 0.03
	for i in pb.get_frames_available():
		lp += (randf() * 2.0 - 1.0 - lp) * a
		ph_b = fmod(ph_b + bf / rate, 1.0)
		ph_t = fmod(ph_t + tf / rate, 1.0)
		var m := pow(0.5 + 0.5 * sin(TAU * ph_b), 3.0)
		var s := clampf((lp * 3.0 * (0.3 + m) + (ph_t * 2.0 - 1.0) * 0.04) * amp, -1.0, 1.0)
		pb.push_frame(Vector2(s, s))
