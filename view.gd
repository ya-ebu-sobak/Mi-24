extends Node
# Локальная картина: камера, голова, тряска, FOV, сиденья, HUD, прицелы, звук.
# Только читает симуляцию (sim.gd) и пишет в свои узлы (cam, cockpit, hud, snd).
# Ничего не пишет в heli/weapons/targets — поэтому в мультиплеере этот файл
# остаётся чисто клиентским, по одному экземпляру на локального игрока.
# События ввода сюда роутит main.gd (apply_look/handle_button/...).

const Cockpit = preload("res://cockpit.gd")
const Hud = preload("res://hud.gd")
const Terrain = preload("res://terrain.gd")
const Roles = preload("res://roles.gd")
const Ballistics = preload("res://ballistics.gd")

const EYE := Vector3(-0.028, 0.41, -3.5)   # глаз лётчика в осях корпуса (кресло пилота в Ми-35М)
const GUNNER_SEAT := Vector3(0, 0.32, -4.05)   # кресло стрелка в носовой остеклённой кабине
# Реальный контур прицельного стекла, снят с грани остекления Mi-35M.obj (материал 2dabbeb3),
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
const HEAD_DIP := 0.12                  # пилот: при повороте вправо голова слегка опускается вместе с поворотом, рад
const HEAD_LEAN := 0.30                 # подача головы вперёд при повороте, м (слабее — не мешает обзору)
const GUNNER_RAISE := 0.15              # подъём головы стрелка при повороте вбок, м (борта мешают смотреть)

const GUN_SENS := 0.0016        # рад/пиксель при FOV пилота; при зуме масштабируется
const FOV_PILOT := 80.0
const FOV_MIN := 8.0
const FOV_MAX := 60.0
const ZOOM_FOV := 30.0        # ПКМ у пилота: удержание — приближение
const GUN_FOV0 := 35.0        # стартовый FOV камеры стрелка

const CULL_ALL := 0xFFFFF                    # все слои
const CULL_NO_GUN_FX := 0xFFFFF & ~(1 << 1)  # без слоя 2: вспышка/искры своей пушки не рендерятся
# Сдвиги камер (в осях корпуса) — меняются в меню F1, сохраняются в user://settings.cfg
const CFG_VER := 6   # версия настроек: не совпала — сброс к дефолту

var sim
var ctl
var net
var hud
var cam: Camera3D
var cockpit
var snd: AudioStreamPlayer

var seat: int = Roles.Seat.PILOT
var obs_pos := Vector3(0, 60, 120)   # свободный полёт наблюдателя
var thermal_on := false         # неидеальный тепловизор камеры стрелка (N)
var gun_fov := GUN_FOV0
var pilot_fov := FOV_PILOT
var seat_fov := FOV_PILOT   # fov стрелка, пока он сидит в кабине (колесо мыши)
var rmb_zoom := false     # ПКМ у пилота — переключатель зума
var gun_cam_on := false   # ПКМ у стрелка — переключатель камеры из пушки
var gunner_seat_off := Vector3(0, -0.51, -0.70)   # кресло стрелка (дефолт по замерам игрока)
var gunner_eye_off := Vector3(-0.053, -0.149, -0.054) # тонкая подстройка от «глаза» прицела (линзы); дефолт = прежняя калибровка игрока
var pilot_eye_off := Vector3(0, 0.07, 0.05)       # камера пилота (дефолт по замерам игрока)

var head := Vector2.ZERO        # x — рыскание (+ влево), y — тангаж (+ вверх)
var free_look := false          # левый Alt: мышь крутит голову, а не управляет вертолётом
var hardcore := false            # хардкор (шаг 6): без меток целей
var hat_active := false
var head_min := Vector2.ZERO
var head_max := Vector2.ZERO
var shake_t := 0.0
var camera_vibration := 1.0
var _prev_rot := Quaternion.IDENTITY   # кадр назад — для стабилизатора прицела
var _rot_init := false
var _reticle_smooth := PackedVector2Array()   # сглаженный контур прицельного стекла

const OBS_SPEED := 70.0        # скорость свободного полёта наблюдателя, м/с
const STAB_GAIN := 1.0         # доля компенсации у стрелка
const STAB_HOLD_RATE := 2.0    # до этой скорости вращения — полное удержание, рад/с
const STAB_BREAK_RATE := 6.0   # выше — компенсация падает до 40% (только на резких манёврах)

var lp := 0.0
var ph_b := 0.0
var ph_t := 0.0

var _ccip_ms := 0
var _ccip_sol := {}
var _ccip_pos := Vector3.ZERO     # сглаженная 3D-точка падения
var _ccip_has := false

# Непрозрачное меню закрывает весь мир. Окна F1 полупрозрачны,
# поэтому их показ на рендер мира не влияет.
var _paused_render := false

func bind_menu(menu: Control) -> void:
	menu.visibility_changed.connect(_menu_visibility.bind(menu))
	_menu_visibility(menu)

func _menu_visibility(menu: Control) -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if menu.is_visible_in_tree() and not viewport.disable_3d:
		viewport.disable_3d = true
		_paused_render = true
	elif not menu.is_visible_in_tree() and _paused_render:
		viewport.disable_3d = false
		_paused_render = false

func _exit_tree() -> void:
	if _paused_render:
		get_viewport().disable_3d = false
		_paused_render = false

func setup(sim_ref, ctl_ref) -> void:
	sim = sim_ref
	ctl = ctl_ref
	load_settings()   # сдвиги камер — до построения меню
	cam = Camera3D.new()
	cam.fov = 80.0
	cam.near = 0.03
	cam.far = 24000.0
	add_child(cam)
	cam.make_current()
	cockpit = Cockpit.new()
	add_child(cockpit)
	if not cockpit.build():
		push_warning("Кабина не загрузилась: проверь путь к Mi-35M.obj в cockpit.gd")
		cockpit.queue_free()
		cockpit = null
	else:
		sim.weapons.muzzle_of = cockpit.gun_muzzle_body
		sim.weapons.flash_of = cockpit.flash_muzzle
	# ---- ИЗМЕНЕНО: две шины — глухая Cockpit (двигатель) и светлая CockpitSfx (оружие);
	# локальная var lp переименована в lpf, чтобы не затенять поле класса.
	if AudioServer.get_bus_index("Cockpit") == -1:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, "Cockpit")
		AudioServer.set_bus_send(idx, "Master")
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 900.0   # глухая кабина: срезаем почти всё выше гула и лопастей
		AudioServer.add_bus_effect(idx, lpf)
	if AudioServer.get_bus_index("CockpitSfx") == -1:
		AudioServer.add_bus()
		var idx2 := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx2, "CockpitSfx")
		AudioServer.set_bus_send(idx2, "Master")
		var lpf2 := AudioEffectLowPassFilter.new()
		lpf2.cutoff_hz = 2800.0   # оружию оставляем верха: шипение струи, треск пушки
		AudioServer.add_bus_effect(idx2, lpf2)
	if AudioServer.get_bus_index("CockpitRocket") == -1:
		AudioServer.add_bus()
		var idx3 := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx3, "CockpitRocket")
		AudioServer.set_bus_send(idx3, "Master")
		var lpf3 := AudioEffectLowPassFilter.new()
		lpf3.cutoff_hz = 1200.0
		lpf3.db = AudioEffectFilter.FILTER_24DB   # крутой срез: верха уходят полностью, а не «просвечивают»
		AudioServer.add_bus_effect(idx3, lpf3)
	snd = AudioStreamPlayer.new()
	snd.stream = _make_engine_loop()   # один раз считаем секунду звука, дальше она просто зациклена
	snd.bus = "Cockpit"
	add_child(snd)
	snd.play()
	# в главном меню звука нет: main сразу вызывает set_audio(false)
	_init_sfx()
	sim.weapons.cannon_fired.connect(_on_cannon_fired)
	sim.weapons.rocket_launched.connect(_on_rocket_launched)
	sim.weapons.atgm_launched.connect(_on_rocket_launched)
	sim.opfor.sonic_crack.connect(_on_sonic_crack)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.ctl = ctl
	hud.game = self
	hud.dmg = sim.heli.dmg
	layer.add_child(hud)
	load_settings()   # повторно — настройки прицела уходят в hud

# ---------------------------------------------------------------- ввод (роутится из main.gd)

func is_gun_sight() -> bool:
	return seat == Roles.Seat.GUNNER and gun_cam_on

func gun_sens() -> float:
	return GUN_SENS * (cam.fov / FOV_PILOT)


func _look_down_limit() -> float:
	if seat == Roles.Seat.PILOT and cockpit:
		if cockpit.knee and cockpit.knee.visible:
			return 1.28
		# В свободном обзоре можно рассмотреть нижние панели без карты у колена.
		if free_look:
			return 1.12
	return HEAD_DOWN

func apply_look(rel: Vector2) -> void:
	hat_active = false
	if seat == Roles.Seat.OBSERVER:
		# наблюдатель: свободный обзор — полный оборот по рысканию, почти вертикаль
		head.x = wrapf(head.x - rel.x * 0.0022, -PI, PI)
		head.y = clampf(head.y - rel.y * 0.0022, -1.55, 1.55)
		return
	head.x = clampf(head.x - rel.x * 0.0022, -HEAD_YAW, HEAD_YAW)
	head.y = clampf(head.y - rel.y * 0.0022, -_look_down_limit(), HEAD_UP)

func handle_button(e: InputEventMouseButton) -> void:
	if e.button_index == MOUSE_BUTTON_RIGHT and not hud.menu_open:
		# ПКМ — переключатель: у пилота зум, у стрелка камера из пушки
		if seat == Roles.Seat.GUNNER:
			gun_cam_on = not gun_cam_on
			_rot_init = false
		else:
			rmb_zoom = not rmb_zoom
	elif e.button_index == MOUSE_BUTTON_MIDDLE:
		head = Vector2.ZERO
	elif (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN) and not hud.menu_open:
		var f := 0.85 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.85
		if seat == Roles.Seat.GUNNER and gun_cam_on:
			gun_fov = clampf(gun_fov * f, FOV_MIN, FOV_MAX)
		elif seat == Roles.Seat.GUNNER:
			seat_fov = clampf(seat_fov * f, FOV_MIN, FOV_PILOT)
		else:
			pilot_fov = clampf(pilot_fov * f, FOV_MIN, FOV_PILOT)

# Свободный обзор: включаем — мышь идёт в голову; выключаем — сбрасываем накопленный обзор
func toggle_free_look() -> void:
	free_look = not free_look
	if not free_look:
		head = Vector2.ZERO

func cycle_seat() -> void:
	set_seat((seat + 1) % 2)   # пилот ↔ стрелок (наблюдатель — кнопкой в меню F1)

# Кнопка «Наблюдатель» в меню F1 (соло): свободный полёт ↔ пилот
func toggle_observer() -> void:
	if net != null and not net.is_solo():
		return
	set_seat(Roles.Seat.OBSERVER if seat != Roles.Seat.OBSERVER else Roles.Seat.PILOT)
	head = Vector2.ZERO
	_rot_init = false

# Смена места без сброса накопленного обзора (кооп: seat = net.role)
func set_seat(s: int) -> void:
	if seat != s and cockpit and cockpit.knee and cockpit.knee.visible:
		cockpit.toggle_knee()
	seat = s
	rmb_zoom = false
	gun_cam_on = false
	_reticle_smooth = PackedVector2Array()
	_rot_init = false

# Возврат из меню не должен переносить наблюдателя и раскрытую карту в другой сеанс.
func start_session(new_seat: int) -> void:
	set_seat(new_seat)
	reset_view()
	free_look = false
	hat_active = false
	hud.map_open = false
	hud.free_look = false

func reset_view() -> void:
	head = Vector2.ZERO
	pilot_fov = FOV_PILOT
	seat_fov = FOV_PILOT
	gun_fov = GUN_FOV0
	rmb_zoom = false
	gun_cam_on = false
	thermal_on = false
	_reticle_smooth = PackedVector2Array()
	obs_pos = Vector3(0, 60, 120)
	_rot_init = false

# N: неидеальный тепловизор камеры стрелка (эффект живёт только в камере пушки)
func toggle_fx() -> void:
	thermal_on = not thermal_on

func reset_head_stats() -> void:
	head_min = head
	head_max = head

# ---------------------------------------------------------------- настройки камер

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

# ---------------------------------------------------------------- кадр

func update(d: float) -> void:
	var heli = sim.heli
	var weapons = sim.weapons
	var targets = sim.targets
	# после сворачивания/разворачивания окна система снимает захват мыши — возвращаем,
	# но только когда стартовый экран с выбором режима уже закрыт (там нужен курсор)
	if not hud.menu_open and not hud.start_open and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var vib: float = 0.0 if heli.is_crashed or seat == Roles.Seat.OBSERVER else (0.003 * heli.i_col + 0.00004 * heli.vel.length()) * SHAKE
	# голова: ограниченный поворот вокруг шеи (мышь, хэт джойстика)
	if seat != Roles.Seat.OBSERVER and head.y < -_look_down_limit():
		head.y = move_toward(head.y, -_look_down_limit(), 3.0 * d)
	var hv: Vector2 = ctl.hat()
	if hv != Vector2.ZERO:
		hat_active = true
		head.x = move_toward(head.x, -hv.x * HEAD_YAW * 0.85, 4.0 * d)
		head.y = move_toward(head.y, hv.y * (HEAD_UP if hv.y > 0.0 else _look_down_limit()), 3.0 * d)
	elif hat_active:
		head = head.move_toward(Vector2.ZERO, 3.0 * d)
		if head.length() < 0.01:
			hat_active = false
	head_min = head_min.min(head)
	head_max = head_max.max(head)

	var gunner := seat == Roles.Seat.GUNNER
	var gun_cam := gunner and gun_cam_on
	hud.gun_cam = gun_cam
	var tfov: float = gun_fov if gun_cam else (seat_fov if gunner else (ZOOM_FOV if seat == Roles.Seat.PILOT and rmb_zoom else pilot_fov))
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
	if seat == Roles.Seat.OBSERVER:
		# наблюдатель: свободный полёт, обзор мышью
		_obs_move(d)
		eye = obs_pos
	elif gun_cam:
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
	) * vib * camera_vibration
	eye.y = maxf(eye.y, Terrain.height(eye.x, eye.z) + 0.3)     # камера не уходит под землю
	var cb: Basis
	if seat == Roles.Seat.OBSERVER:
		cb = Basis.from_euler(Vector3(head.y, head.x, 0.0))
	else:
		cb = Basis(rot) * (weapons.gun_basis() if gun_cam else hb)
	# эффект камеры тепловизора: лёгкое дрожание картинки
	cam.global_transform = Transform3D(cb, eye)
	if cockpit:
		cockpit.global_transform = Transform3D(Basis(rot), pos)
		cockpit.visible = seat != Roles.Seat.OBSERVER
		cockpit.update_rotors(heli.i_col, heli.is_crashed, d)

	hud.pitch = heli.pitch_rad()
	hud.roll = heli.roll_rad()
	hud.speed = heli.speed_kmh()
	hud.alt = heli.agl()
	hud.vs = heli.vel.y
	hud.hdg = heli.heading_deg()
	hud.col = heli.i_col
	if seat == Roles.Seat.PILOT and cockpit and cockpit.flight_display and hud.game_ui and not hud.menu_open:
		var location := Vector2(pos.x, pos.z)
		cockpit.flight_display.refresh(hud, location)
		if cockpit.flight_display.map_open:
			cockpit.right_display.refresh(hud)
		if cockpit.knee and cockpit.knee.visible:
			cockpit.knee_map.refresh(hud, location)
	hud.ammo = weapons.ammo_total()
	hud.ammo_max = weapons.capacity()
	hud.seat = seat
	hud.gun_ammo = weapons.gun_pool()
	hud.gun_cap = weapons.gun_cap()
	hud.gun_yaw = weapons.gun_yaw
	hud.gun_pitch = weapons.gun_pitch
	hud.gun_limited = absf(weapons.gun_yaw) >= weapons.GUN_YAW_LIM - 0.005 \
		or weapons.gun_pitch <= weapons.GUN_PITCH_MIN + 0.005 or weapons.gun_pitch >= weapons.gun_pitch_max() - 0.005
	hud.shell = weapons.shell_type
	hud.atgm = weapons.atgm_ammo
	hud.atgm_cap = weapons.ATGM_AMMO
	hud.free_look = free_look
	hud.fov = cam.fov
	hud.tgt_alive = targets.alive_count()
	hud.tgt_total = targets.total()
	hud.kills = sim.kills
	hud.thermal = thermal_on and gun_cam
	hud.kill_log = sim.kill_log
	hud.clock = targets.clock
	if hud.map_open:
		hud.heli_pos = Vector2(pos.x, pos.z)
		var fwd := rot * Vector3(0, 0, -1)
		hud.heli_fwd = Vector2(fwd.x, fwd.z)
		hud.obs_pos = Vector2(obs_pos.x, obs_pos.z)
		var units := []
		for tg in targets.targets:
			units.append({"p": Vector2(tg.pos.x, tg.pos.z), "alive": tg.alive,
				"friend": tg.side != targets.Side.OPFOR,
				"kind": tg.kind, "hp": tg.hp / maxf(tg.max_hp, 1.0)})
		hud.units = units
	# ---- ИЗМЕНЕНО: передаём dt в fill_audio — сглаживание питча теперь по реальному шагу кадра
	fill_audio(d)
	update_reticle(pos, rot, d)
	update_sight(pos, rot, d)
	if hud.thermal:
		_update_heat_spots(targets)
	elif not hud.heat_spots.is_empty():
		hud.heat_spots = []

# Баллистический вычислитель. Пилот: CCIP — непрерывный расчёт точки падения
# С-8 и пушки от текущих положения/скорости вертолёта, без дальномера.
# Стрелок: лазерная дальность, пиппер с поправкой на падение, захват, упреждение.
func update_sight(pos: Vector3, rot: Quaternion, d: float = 0.016) -> void:
	var heli = sim.heli
	var weapons = sim.weapons
	var targets = sim.targets
	hud.rng_valid = false
	hud.ball_vis = false
	hud.pilot_gun_vis = false
	hud.tof = 0.0
	if heli.is_crashed:
		return
	if seat == Roles.Seat.OBSERVER:
		return
	var gunner := seat == Roles.Seat.GUNNER and gun_cam_on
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
	else:
		var fwd := rot * Vector3(0, 0, -1)
		var rdir: Vector3 = (fwd + rot * Vector3.UP * weapons.LAUNCH_ELEV).normalized()
		var launch: Vector3 = pos + rot * (weapons.PYLONS[0] + weapons.PYLONS[1]) * 0.5
		var now := Time.get_ticks_msec()
		if now - _ccip_ms >= 33:   # CCIP пересчитываем 30 раз/с, на экран проецируем каждый кадр со сглаживанием
			_ccip_ms = now
			_ccip_sol = Ballistics.impact_point(launch, heli.vel, rdir, weapons.MUZZLE_SPEED, weapons.MOTOR_ACCEL, weapons.MOTOR_TIME, weapons.LIFETIME, targets)
		var rsol: Dictionary = _ccip_sol
		if not rsol.is_empty():
			var raw: Vector3 = rsol["pos"]
			if not _ccip_has:
				_ccip_pos = raw
				_ccip_has = true
			else:
				# 20 Гц в 3D — сглаживает 30 Гц шаги без параллакс-бага
				_ccip_pos = _ccip_pos.lerp(raw, 1.0 - exp(-20.0 * maxf(d, 0.001)))
			if not cam.is_position_behind(_ccip_pos):
				hud.ball_pos = cam.unproject_position(_ccip_pos)
				hud.ball_kind = "С-8"
				hud.tof = rsol["tof"]
				hud.rng_dist = launch.distance_to(_ccip_pos)
				hud.rng_valid = true
				hud.ball_vis = true
			else:
				hud.ball_vis = false
		else:
			_ccip_has = false
			hud.ball_vis = false
		# пилоту: куда смотрит прицел стрелка (перекрестие на ИЛС, стрелка — если вне ИЛС)
		var gp: Vector3 = weapons.gun_muzzle_world() + weapons.gun_dir_world() * 2000.0
		hud.pilot_gun_vis = not cam.is_position_behind(gp)
		if hud.pilot_gun_vis:
			hud.pilot_gun_pos = cam.unproject_position(gp)

# Свободный полёт наблюдателя: WASD вдоль камеры, E/Q вверх/вниз, Shift — быстрее
func _obs_move(d: float) -> void:
	var b := Basis.from_euler(Vector3(head.y, head.x, 0.0))
	var v := Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		v += -b.z
	if Input.is_key_pressed(KEY_S):
		v += b.z
	if Input.is_key_pressed(KEY_A):
		v += -b.x
	if Input.is_key_pressed(KEY_D):
		v += b.x
	if Input.is_key_pressed(KEY_E):
		v += Vector3.UP
	if Input.is_key_pressed(KEY_Q):
		v += Vector3.DOWN
	if v != Vector3.ZERO:
		var sp := OBS_SPEED * (2.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		obs_pos += v.normalized() * sp * d
	obs_pos.y = maxf(obs_pos.y, Terrain.surface(obs_pos.x, obs_pos.z) + 2.0)

# Накопленная компенсация наводки за кад (рад). Считается от ФАКТИЧЕСКОГО
# направления ствола (gun_yaw/gun_pitch), а не только от «вперёд» — так
# компенсация корректна при любой наводке (в сторону, вверх, вниз).
func stab_compensation(dt: float, active: bool) -> Vector2:
	if not _rot_init:
		_rot_init = true
		_prev_rot = sim.heli.rot
		return Vector2.ZERO
	var cur: Quaternion = sim.heli.rot
	var rel: Quaternion = _prev_rot.inverse() * cur
	_prev_rot = cur
	if not active or dt <= 0.0:
		return Vector2.ZERO
	# Угол поворота корпуса за кадр. get_angle() для w < 0 даёт >π —
	# берём короткую дугу, иначе rate раздувается и компенсация проваливается.
	var angle := rel.get_angle()
	if angle > PI:
		angle = TAU - angle
	var rate := angle / maxf(dt, 0.0001)
	# Мягкое ослабление только на реально резких манёврах:
	# до STAB_HOLD_RATE — полное удержание, к STAB_BREAK_RATE — 40%.
	var t := clampf((rate - STAB_HOLD_RATE) / (STAB_BREAK_RATE - STAB_HOLD_RATE), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	var k := 1.0 - 0.6 * t

	# Текущее направление ствола в осях корпуса (yaw > 0 — влево, pitch > 0 — вверх).
	var gy: float = sim.weapons.gun_yaw
	var gp: float = sim.weapons.gun_pitch
	var cg := cos(gp)
	var d := Vector3(-cg * sin(gy), sin(gp), -cg * cos(gy))
	# Куда должен смотреть ствол в осях корпуса, чтобы мировая наводка сохранилась.
	var d_comp: Vector3 = rel.inverse() * d
	# Обратная развёртка направления в углы.
	var gp_new := asin(clampf(d_comp.y, -1.0, 1.0))
	var gy_new := atan2(-d_comp.x, -d_comp.z)
	var dyaw := wrapf(gy_new - gy, -PI, PI)
	var dpitch := gp_new - gp
	return Vector2(dyaw * k, dpitch * k)

func update_reticle(pos: Vector3, rot: Quaternion, d: float) -> void:
	if seat != Roles.Seat.PILOT:
		hud.reticle_visible = false
		return
	# Проекция стекла: вершины за камерой прижимаем к near-plane вдоль луча,
	# чтобы контур не пропадал при повороте головы. Прячем только если ВСЁ
	# стекло за камерой (смотрим назад).
	var glass_ctr := Vector3.ZERO
	for v in SIGHT_GLASS:
		glass_ctr += v
	glass_ctr /= float(SIGHT_GLASS.size())
	if cam.is_position_behind(pos + rot * glass_ctr):
		hud.reticle_visible = false
		_reticle_smooth = PackedVector2Array()
		return
	var basis := cam.global_transform.basis
	var eye := cam.global_position
	var poly := PackedVector2Array()
	for v in SIGHT_GLASS:
		var w := pos + rot * v
		var rel := w - eye
		var depth := -rel.dot(basis.z)
		if depth < cam.near:
			w = eye + rel.normalized() * 2000.0
		poly.append(cam.unproject_position(w))
	if _reticle_smooth.size() != poly.size():
		_reticle_smooth = poly.duplicate()
	else:
		var k := 1.0 - exp(-22.0 * d)
		for i in poly.size():
			_reticle_smooth[i] = _reticle_smooth[i].lerp(poly[i], k)
	hud.glass_poly = _reticle_smooth
	hud.reticle_visible = true

# Тепловизор: «горячие пятна» только юнитов (техника и пехота, свои и чужие).
# Здания и рельеф в кадре остаются холодными — их подсвечивает шейдер HUD.
func _update_heat_spots(targets) -> void:
	var arr: Array = []
	var eye := cam.global_position
	for tg in targets.targets:
		if not tg.alive or tg.kind == "depot" or tg.kind == "factory":
			continue
		var p: Vector3 = tg.pos + Vector3(0, 1.5, 0)
		if cam.is_position_behind(p):
			continue
		var dist := p.distance_to(eye)
		if dist > 3000.0:
			continue
		arr.append({"p": cam.unproject_position(p),
			"r": clampf(1100.0 / maxf(dist, 20.0), 3.0, 30.0)})
	hud.heat_spots = arr

# Звук двигателя: секунда шума с модуляцией лопастей записана один раз и зациклена;
# обороты — это pitch_scale, громкость — volume_db (раньше каждый кадр считались тысячи сэмплов)
func _make_engine_loop() -> AudioStreamWAV:
	var rate := 44100
	var n := rate * 2                 # 2 секунды — повтор менее заметен
	var xf := 4410                    # 100 мс кроссфейда (только для шума)
	var blade_hz := 18.0              # частота взмахов (36 штук на цикл — целое число)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	# 1) шум: два фильтрованных слоя, кроссфейд ТОЛЬКО здесь (некоррелированный → sqrt верно)
	var lo_raw := PackedFloat32Array(); lo_raw.resize(n + xf)
	var air_raw := PackedFloat32Array(); air_raw.resize(n + xf)
	var lo := 0.0
	var air := 0.0
	for _w in 3000:   # прогрев фильтров
		var wn := rng.randf() * 2.0 - 1.0
		lo += (wn - lo) * 0.10
		air += (wn - air) * 0.35
	for i in n + xf:
		var wn := rng.randf() * 2.0 - 1.0
		lo += (wn - lo) * 0.10        # ~700 Гц — «хлопок» лопасти
		air += (wn - air) * 0.35      # ~2.5 кГц — шипение воздуха
		lo_raw[i] = lo
		air_raw[i] = air
	for i in xf:
		var k := float(i) / float(xf)
		var a := sqrt(k)
		var b := sqrt(1.0 - k)
		lo_raw[i] = lo_raw[i] * a + lo_raw[n + i] * b
		air_raw[i] = air_raw[i] * a + air_raw[n + i] * b

	# 2) синтез: всё детерминированное строго периодично (без кроссфейда)
	var buf := PackedFloat32Array(); buf.resize(n)
	var peak := 0.0
	for i in n:
		var t := float(i) / float(rate)
		var ph := fposmod(t * blade_hz, 1.0)
		var env := 0.5 - 0.5 * cos(TAU * ph)                    # мягкий полукосинусный шлёпок лопасти
		var thump := sin(TAU * 48.0 * t) * env                    # 48*36=1728 целых циклов
		var slap := lo_raw[i] * 1.4 * env
		var rumble := lo_raw[i] * 0.9
		var hiss := air_raw[i] * 0.12
		var whine := sin(TAU * 340.0 * t) * 0.010 + sin(TAU * 680.0 * t) * 0.004   # турбина, вдалеке
		var s := thump * 0.8 + slap * 0.5 + rumble * 0.5 + hiss + whine
		buf[i] = s
		peak = maxf(peak, absf(s))
	var data := PackedByteArray()
	data.resize(n * 2)
	var g := 0.85 / maxf(peak, 0.001)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i] * g, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w

func fill_audio(d: float = 0.016) -> void:
	var heli = sim.heli
	var col: float = heli.i_col
	# питч почти не плавает — свист турбины не задирается на высокой тяге; растёт громкость низа
	var target_p := 0.94 + col * 0.08
	snd.pitch_scale = lerpf(snd.pitch_scale, target_p, 1.0 - exp(-d * 4.0))
	snd.volume_db = -60.0 if heli.is_crashed else -17.0 + col * 6.0

func set_comfort(volume: float, vibration: float) -> void:
	camera_vibration = vibration
	AudioServer.set_bus_mute(0, volume == 0.0)
	if volume > 0.0:
		AudioServer.set_bus_volume_db(0, linear_to_db(volume))

# Звук двигателя только в игре: в главном меню тишина (main.gd: _begin/to_menu)
func set_audio(on: bool) -> void:
	if snd == null:
		return
	if on and not snd.playing:
		snd.play()
	elif not on and snd.playing:
		snd.stop()

func _wav_from(buf: PackedFloat32Array, rate: int) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	return w

# Выстрел пушки (ГШ-2-30): резкий треск + короткий низкий удар
func _make_shot() -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * 0.35)
	var buf := PackedFloat32Array(); buf.resize(n)
	var rng := RandomNumberGenerator.new(); rng.seed = 11
	var lp1 := 0.0
	for i in n:
		var t := float(i) / rate
		lp1 += ((rng.randf() * 2.0 - 1.0) - lp1) * 0.4
		var crack := lp1 * exp(-t * 40.0)
		var boom := sin(TAU * (90.0 - 60.0 * t) * t) * exp(-t * 14.0)
		buf[i] = crack * 0.9 + boom * 0.7
	return _wav_from(buf, rate)

# Пуск: «рёв» реактивной струи. Тело — глубокий шум до ~400 Гц, средина — резонансный
# проход, который уезжает вниз (ракета удаляется), верха почти нет.
# Турбулентность — медленная случайная модуляция громкости, а не периодичная.
func _make_rocket_launch() -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * 2.8)
	var buf := PackedFloat32Array(); buf.resize(n)
	var rng := RandomNumberGenerator.new(); rng.seed = 37
	var b1 := 0.0; var b2 := 0.0        # тело, два полюса (~400 Гц)
	var low := 0.0; var band := 0.0     # резонансный фильтр («рёв»)
	var a1 := 0.0; var a2 := 0.0        # лёгкий воздух (~800 Гц), совсем тихо
	var tn := 0.0                       # медленная турбулентность (~10 Гц)
	var peak := 0.0
	for i in n:
		var t := float(i) / rate
		var w := rng.randf() * 2.0 - 1.0
		b1 += (w - b1) * 0.045
		b2 += (b1 - b2) * 0.045
		# резонанс 900 → 380 Гц: тембр темнеет, пока ракета уходит
		var fc := lerpf(900.0, 380.0, clampf(t / 2.4, 0.0, 1.0))
		var f := 2.0 * sin(PI * fc / rate)
		low += f * band
		var high := w - low - 0.55 * band
		band += f * high
		a1 += (w - a1) * 0.12
		a2 += (a1 - a2) * 0.12
		tn += ((rng.randf() * 2.0 - 1.0) - tn) * 0.0015
		var turb := clampf(1.0 + tn * 8.0, 0.5, 1.5)
		var ign := smoothstep(0.0, 0.35, t)                         # тяга нарастает плавно
		var whoomp := exp(-t * 6.0) * smoothstep(0.0, 0.05, t)      # мягкий «вумп» в начале
		var fade := exp(-t * 0.8)
		var tail := smoothstep(0.0, 0.3, float(n - i) / rate)
		var s := (b2 * (1.5 + whoomp * 1.5) + band * 1.3 + a2 * 0.3 * exp(-t * 1.5)) * turb * ign * fade * tail
		buf[i] = s
		peak = maxf(peak, absf(s))
	var g := 0.55 / maxf(peak, 0.0001)
	for i in n:
		buf[i] *= g
	return _wav_from(buf, rate)

func _make_rocket_loop() -> AudioStreamWAV:
	var rate := 44100
	var n := rate * 2
	var xf := 8820                    # 200 мс кроссфейда
	var rng := RandomNumberGenerator.new(); rng.seed = 41
	var raw := PackedFloat32Array(); raw.resize(n + xf)
	var a1 := 0.0; var a2 := 0.0
	var b1 := 0.0; var b2 := 0.0
	for _w in 4000:                   # прогрев фильтров
		var w0 := rng.randf() * 2.0 - 1.0
		a1 += (w0 - a1) * 0.10; a2 += (a1 - a2) * 0.10
		b1 += (w0 - b1) * 0.03; b2 += (b1 - b2) * 0.03
	for i in n + xf:
		var w := rng.randf() * 2.0 - 1.0
		a1 += (w - a1) * 0.10; a2 += (a1 - a2) * 0.10     # ~700 Гц
		b1 += (w - b1) * 0.03; b2 += (b1 - b2) * 0.03     # ~200 Гц
		raw[i] = a2 + b2 * 2.5
	for i in xf:
		var k := float(i) / float(xf)
		raw[i] = raw[i] * sqrt(k) + raw[n + i] * sqrt(1.0 - k)
	var buf := PackedFloat32Array(); buf.resize(n)
	var peak := 0.0
	for i in n:
		buf[i] = raw[i]
		peak = maxf(peak, absf(raw[i]))
	var g := 0.5 / maxf(peak, 0.0001)
	for i in n:
		buf[i] *= g
	var w := _wav_from(buf, rate)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w

# Баллистический щелчок: снаряд врага прошёл рядом (как в ARMA)
func _make_snap() -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * 0.12)
	var buf := PackedFloat32Array(); buf.resize(n)
	var rng := RandomNumberGenerator.new(); rng.seed = 53
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		lp += ((rng.randf() * 2.0 - 1.0) - lp) * 0.7   # широкополосный щелчок
		buf[i] = lp * exp(-t * 55.0)
	return _wav_from(buf, rate)

# Взрыв: шум с падающим срезом + суб-удар
func _make_explosion() -> AudioStreamWAV:
	var rate := 44100
	var n := int(rate * 2.2)
	var buf := PackedFloat32Array(); buf.resize(n)
	var rng := RandomNumberGenerator.new(); rng.seed = 23
	var lp1 := 0.0
	for i in n:
		var t := float(i) / rate
		var k := clampf(0.5 * exp(-t * 3.0) + 0.02, 0.02, 0.5)   # срез падает со временем
		lp1 += ((rng.randf() * 2.0 - 1.0) - lp1) * k
		var env := exp(-t * 2.2) * minf(t * 200.0, 1.0)
		var sub := sin(TAU * (55.0 - 25.0 * minf(t, 1.0)) * t) * exp(-t * 3.0)
		buf[i] = (lp1 * 2.2 * env + sub * 0.8)
	return _wav_from(buf, rate)

var _sfx_shot: AudioStreamWAV
var _sfx_rocket: AudioStreamWAV
var _sfx_snap: AudioStreamWAV
var _sfx_boom: AudioStreamWAV
var _sfx_pool: Array[AudioStreamPlayer3D] = []
var _sfx_i := 0
# ---- ДОБАВЛЕНО: отдельный пул для длинных звуков (ракеты, взрывы),
# чтобы автомат пушки не обрывал пуск на полуслове.
var _sfx_long: Array[AudioStreamPlayer3D] = []
var _sfx_long_i := 0

func _init_sfx() -> void:     # вызовется в setup()
	_sfx_shot = _make_shot()
	_sfx_rocket = _make_rocket_launch()
	_sfx_snap = _make_snap()
	_sfx_boom = _make_explosion()
	for i in 16:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 25.0
		p.max_distance = 6000.0
		add_child(p)
		_sfx_pool.append(p)
	# ---- ДОБАВЛЕНО: маленький пул для длинных звуков
	for i in 4:
		var p := AudioStreamPlayer3D.new()
		p.max_distance = 6000.0
		add_child(p)
		_sfx_long.append(p)

func play_sfx(stream: AudioStream, world_pos: Vector3, db := 0.0, unit := 25.0, bus := "Master") -> void:
	var p := _sfx_pool[_sfx_i]
	_sfx_i = (_sfx_i + 1) % _sfx_pool.size()
	p.stream = stream
	p.unit_size = unit
	p.volume_db = db
	p.bus = bus
	p.pitch_scale = randf_range(0.92, 1.08)
	p.global_position = world_pos
	p.play()

# ---- ДОБАВЛЕНО: длинные звуки — свой пул, не конфликтуют с пушкой
func play_long_sfx(stream: AudioStream, world_pos: Vector3, db := 0.0, unit := 25.0, bus := "Master") -> void:
	var p := _sfx_long[_sfx_long_i]
	_sfx_long_i = (_sfx_long_i + 1) % _sfx_long.size()
	p.stream = stream
	p.unit_size = unit
	p.volume_db = db
	p.bus = bus
	p.pitch_scale = randf_range(0.95, 1.05)
	p.global_position = world_pos
	p.play()

# Звук своего оружия — через шину CockpitSfx: из кабины приглушено, но верха сохранены.
# На клиенте выстрелы прилетают событиями net ("r"/"m"/"c") — там те же вызовы.
# ---- ИЗМЕНЕНО: пушка переведена на CockpitSfx (900 Гц её глушит).
func play_cannon_sfx(pos: Vector3) -> void:
	play_sfx(_sfx_shot, pos, -6.0, 40.0, "CockpitSfx")

# ---- ИЗМЕНЕНО: пуск — на CockpitSfx (шипение живёт в 1–5 кГц) и через длинный пул.
func play_rocket_sfx(pos: Vector3) -> void:
	play_long_sfx(_sfx_rocket, pos, -12.0, 60.0, "CockpitRocket")

func _on_cannon_fired(pos: Vector3, _vel: Vector3, _shell: int) -> void:
	play_cannon_sfx(pos)

func _on_rocket_launched(pos: Vector3, _vel: Vector3, _dir: Vector3, _inherit: Vector3) -> void:
	play_rocket_sfx(pos)

# Щелчок пролёта чужого снаряда: только вражеские (opfor), свои пули стрелка
# живут в weapons.gd и здесь не проверяются — своего выстрела щелчком не слышно
# ---- ИЗМЕНЕНО: щелчок тоже на CockpitSfx — иначе его широкополосный треск срезается.
func _on_sonic_crack(pos: Vector3) -> void:
	play_sfx(_sfx_snap, pos, -2.0, 12.0, "CockpitSfx")
