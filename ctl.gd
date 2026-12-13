extends RefCounted
# Универсальный ввод: любой джойстик, оси назначаются в меню (F1) и сохраняются.
# W/S управляют тягой (общим шагом) даже при подключённом джойстике.
# Автокалибровка центра осей — убирает увод из-за дрейфа покоя.
#
# Скорость W/S не зависит от FPS, если вызывать read(delta) из _process(delta).
# Без аргумента берётся 1/60 (как было в старом коде).

const ORDER := ["rol", "pit", "yaw", "col"]
const NAMES := {"rol": "Крен (ручка влево/вправо)", "pit": "Тангаж (ручка вперёд/назад)", "yaw": "Педали (твист / руддер)", "col": "Общий шаг (газ)"}
const SHORT := {"rol": "крен", "pit": "тангаж", "yaw": "педали", "col": "шаг"}
const MAXAX := 10
const MAX_DEAD := 0.30
const PATH := "user://joystick.cfg"

const KBD_COL_SPEED := 0.5
const KBD_DCOL_SPEED := 0.3
const KBD_RELEASE_EPS := 0.05
# Максимальное отклонение оси, при котором разрешена автокалибровка.
# Если ручку держат (например, в меню) — калибровка ждёт, пока её отпустят.
const CALIB_MAX_RAW := 0.5

var dev := -1
var map := {}
var col_abs := true
var dead := 0.05
var binding := ""
var base := []

# Калибровка: покой каждой оси. Ключ — номер оси, значение — сырое показание.
var center := {}
var calibrated := false
var calibrated_device := -1

# Клавиатурное управление шагом.
var kbd_col := 0.0
var kbd_active := false
var kbd_joy_ref := 0.0

func _init() -> void:
	map = {
		"rol": {"axis": 0, "inv": false},
		"pit": {"axis": 1, "inv": true},
		"yaw": {"axis": 2, "inv": false},
		"col": {"axis": 3, "inv": true},
	}
	for i in MAXAX:
		center[i] = 0.0
	load_cfg()
	Input.joy_connection_changed.connect(_device_changed)

# После переподключения даже прежний номер может принадлежать другому устройству.
func _device_changed(id: int, connected: bool) -> void:
	if id == dev and not connected:
		dev = -1
	if id == calibrated_device or id == device() or calibrated_device != device():
		_reset_input()

func _reset_input() -> void:
	binding = ""
	base.clear()
	calibrated_device = -1
	calibrated = false
	kbd_active = false
	for i in MAXAX:
		center[i] = 0.0

func device() -> int:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return -1
	if dev in pads:
		return dev
	return pads[0]

func device_name() -> String:
	var d := device()
	return tr("джойстик не найден") if d < 0 else "%d: %s" % [d, Input.get_joy_name(d)]

func next_device() -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var i := pads.find(device())
	dev = pads[(i + 1) % pads.size()]
	_reset_input()

func raw(a: int) -> float:
	var d := device()
	if d < 0 or a < 0 or a >= MAXAX:
		return 0.0
	return Input.get_joy_axis(d, a as JoyAxis)

func pad_button(b: int) -> bool:
	var d := device()
	return d >= 0 and Input.is_joy_button_pressed(d, b as JoyButton)

func begin_bind(a: String) -> void:
	if not map.has(a) or device() < 0:
		return
	binding = a
	base = []
	for i in MAXAX:
		base.append(raw(i))

func update_bind() -> void:
	if binding == "" or base.size() < MAXAX or device() < 0:
		return
	for i in MAXAX:
		if absf(raw(i) - float(base[i])) > 0.5:
			map[binding].axis = i
			binding = ""
			save_cfg()
			return

func dz(v: float) -> float:
	if absf(v) < dead:
		return 0.0
	return signf(v) * (absf(v) - dead) / (1.0 - dead)

# Запоминает текущее положение всех осей как "покой".
# Вызывается автоматически при первом read(), либо вручную (например, из меню).
func calibrate() -> void:
	for i in MAXAX:
		center[i] = raw(i)
	calibrated = true
	calibrated_device = device()

func ensure_calibrated() -> void:
	var d := device()
	if d < 0 or (calibrated and calibrated_device == d):
		return
	# Ждём, пока ручку отпустят — не калибруем "на ходу".
	for i in MAXAX:
		if absf(raw(i)) > CALIB_MAX_RAW:
			return
	calibrate()

func raw_centered(a: int) -> float:
	return raw(a) - float(center.get(a, 0.0))

func val(a: String) -> float:
	var v := raw_centered(map[a].axis)
	if map[a].inv:
		v = -v
	return dz(v)

# Возвращает:
#   pit/rol/yaw — в [-1;1];
#   col_abs >= 0 — абсолютный шаг/газ (0..1);
#   dcol — скорость шага, если col_abs < 0.
# dt — время кадра; передавайте delta из своего _process.
func read(dt: float = -1.0) -> Dictionary:
	if dt <= 0.0:
		dt = 1.0 / 60.0
	if binding == "":
		ensure_calibrated()

	var r := {"pit": 0.0, "rol": 0.0, "yaw": 0.0, "col_abs": -1.0, "dcol": 0.0, "pad": false}
	var w_s := float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_S))

	if device() >= 0:
		r.pad = true
		r.rol = val("rol")
		r.pit = val("pit")
		r.yaw = val("yaw")

		var c := raw_centered(map["col"].axis)
		if map["col"].inv:
			c = -c

		if col_abs:
			var joy_col := clampf((c + 1.0) * 0.5, 0.0, 1.0)
			if w_s != 0.0:
				if not kbd_active:
					kbd_col = joy_col
					kbd_joy_ref = joy_col
					kbd_active = true
				kbd_col = clampf(kbd_col + KBD_COL_SPEED * w_s * dt, 0.0, 1.0)
				r.col_abs = kbd_col
			elif kbd_active:
				if absf(joy_col - kbd_joy_ref) > KBD_RELEASE_EPS:
					kbd_active = false
					r.col_abs = joy_col
				else:
					r.col_abs = kbd_col
			else:
				r.col_abs = joy_col
		else:
			r.dcol = dz(c) * 0.5 + KBD_DCOL_SPEED * w_s
	else:
		r.dcol = KBD_DCOL_SPEED * w_s

	r.pit = clampf(r.pit + float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN)), -1.0, 1.0)
	r.rol = clampf(r.rol + float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT)), -1.0, 1.0)
	r.yaw = clampf(r.yaw + float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)), -1.0, 1.0)
	return r

func save_cfg() -> void:
	var c := ConfigFile.new()
	for a in ORDER:
		c.set_value("axes", a + "_axis", map[a].axis)
		c.set_value("axes", a + "_inv", map[a].inv)
	c.set_value("opt", "col_abs", col_abs)
	c.set_value("opt", "dead", dead)
	c.save(PATH)

func load_cfg() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return
	for a in ORDER:
		var axis = c.get_value("axes", a + "_axis", map[a].axis)
		var inv = c.get_value("axes", a + "_inv", map[a].inv)
		if axis is int and axis >= 0 and axis < MAXAX:
			map[a].axis = axis
		if inv is bool:
			map[a].inv = inv
	var absolute = c.get_value("opt", "col_abs", col_abs)
	if absolute is bool:
		col_abs = absolute
	var zone = c.get_value("opt", "dead", dead)
	if (zone is float or zone is int) and is_finite(float(zone)):
		dead = clampf(float(zone), 0.0, MAX_DEAD)

# Хэт джойстика (POV): x — вправо, y — вверх. Для поворота головы.
func hat() -> Vector2:
	var d := device()
	if d < 0:
		return Vector2.ZERO
	var x := float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_RIGHT)) - float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_LEFT))
	var y := float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_UP)) - float(Input.is_joy_button_pressed(d, JOY_BUTTON_DPAD_DOWN))
	return Vector2(x, y)
