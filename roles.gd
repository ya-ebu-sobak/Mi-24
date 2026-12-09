extends RefCounted
# Ввод -> действия роли. Единственное место, где устройства ввода превращаются
# в словари действий пилота и стрелка. Симуляция (sim.gd) принимает только эти
# словари и никогда не читает Input сама — поэтому в мультиплеере их можно
# сериализовать и отправлять на хост без изменений.
#
# Формат actions(dt, seat, solo):
#   seat         — роль локального игрока (Roles.Seat.*)
#   solo         — true в одиночной игре: пилотское управление активно всегда
#   pilot        — команда вертолёту {pit, rol, yaw, col_abs, dcol, snappy}
#   pilot_active — применять ли pilot к heli (solo или seat == PILOT)
#   rocket/cannon — спусковые крючки оружия, замапленные по текущей роли
#   shell        — выбранный тип снаряда пушки (абсолютный индекс, кооп-безопасно)
#   aim          — накопленный сдвиг наводки турели за кадр (рад)
#   reset_pad    — кнопка 0 джойстика (сброс после аварии)

const Ctl = preload("res://ctl.gd")
const Bindings = preload("res://bindings.gd")

enum Seat { PILOT, GUNNER, OBSERVER }

# Виртуальная ручка мыши (пилот): движение мыши накапливает отклонение ручки,
# без ввода ручка медленно возвращается к центру (самовыравнивание).
# Мышь вверх — ручка на себя -> нос вниз; мышь вправо — крен вправо.
const STICK_SENS := 0.0016      # отклонение ручки на пиксель мыши
const STICK_RETURN := 0.8       # скорость возврата к центру, 1/с
const STICK_IDLE := 0.35        # столько секунд без ввода — начинаем возврат

var ctl
var bindings                    # bindings.gd — клавиши F/G/Пробел (переназначаются в главном меню)

var pending_aim := Vector2.ZERO
var pending_stab := Vector2.ZERO
var stick := Vector2.ZERO       # накопленное отклонение виртуальной ручки
var stick_idle := 0.0
var f_prev := false             # прошлое состояние F (фронт переключения снаряда)
var t_prev := false             # прошлое состояние T (фронт стабилизатора)
var stab_on := false            # стабилизатор прицела стрелка (T)
var shell_sel := 0              # выбранный снаряд: 0 фугас, 1 бронебойный, 2 ПТУР (стрелок)

func _init() -> void:
	ctl = Ctl.new()
	bindings = Bindings.new()

func add_gun_aim(rel: Vector2, sens: float) -> void:
	pending_aim += Vector2(-rel.x, -rel.y) * sens

func take_gun_aim() -> Vector2:
	var m := pending_aim
	var s := pending_stab
	pending_aim = Vector2.ZERO
	pending_stab = Vector2.ZERO
	# Если игрок ведёт мышью против стабилизатора (например, выводит ствол с упора ±92°),
	# стабилизатор на этой оси не должен бороться с рукой игрока.
	if m.x != 0.0 and m.x * s.x < 0.0:
		s.x = 0.0
	if m.y != 0.0 and m.y * s.y < 0.0:
		s.y = 0.0
	return m + s

# Мышь-пилотирование: копим отклонение виртуальной ручки
func add_pilot_stick(rel: Vector2) -> void:
	stick += Vector2(rel.x, -rel.y) * STICK_SENS
	stick = stick.limit_length(1.0)
	stick_idle = 0.0

# Отдаёт отклонение ручки; без ввода мыши дольше STICK_IDLE — ручка сама возвращается
func take_pilot_stick(dt: float) -> Vector2:
	stick_idle += dt
	if stick_idle > STICK_IDLE:
		stick = stick.move_toward(Vector2.ZERO, STICK_RETURN * dt)
	return stick

# Клавиша снаряда (по умолчанию F): циклическое переключение. Пилот — без ПТУР (0..1), стрелок — 0..2.
func take_shell(gunner: bool) -> int:
	var f_now: bool = bindings.just_pressed("shell")
	if f_now and not f_prev:
		var m := 2 if gunner else 1
		shell_sel = (shell_sel + 1) % (m + 1)
	f_prev = f_now
	return shell_sel

# T: стабилизатор прицела — только у стрелка (доводка турели в камере пушки)
func take_stab(active: bool) -> void:
	var t_now := Input.is_key_pressed(KEY_T)
	if active and t_now and not t_prev:
		stab_on = not stab_on
	t_prev = t_now

# Сдвиг наводки от стабилизатора (раутит main: view.stab_compensation -> сюда)
func add_stab(v: Vector2) -> void:
	pending_stab += v

# ЛКМ, клавиша «огонь» (по умолчанию пробел) или кнопка 0 джойстика (курок)
func fire_pressed() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		or bindings.pressed("fire") \
		or ctl.pad_button(0)

func pilot_cmd(dt: float) -> Dictionary:
	var r: Dictionary = ctl.read(dt)
	var st := take_pilot_stick(dt)
	return {
		"pit": clampf(r["pit"] + st.y, -1.0, 1.0),
		"rol": clampf(r["rol"] + st.x, -1.0, 1.0),
		"yaw": r["yaw"],
		"col_abs": r["col_abs"],
		"dcol": r["dcol"],
		"snappy": r["pad"],
	}

# Пилот: ЛКМ/клавиша огня/курок — ракеты, пушка (по умолчанию G) по текущей наводке, снаряд (F).
# Стрелок: ЛКМ/пробел/курок — пушка или ПТУР (см. shell), кн. 1 джойстика — ракеты, F — снаряд.
func actions(dt: float, seat: int, solo: bool) -> Dictionary:
	var gunner := seat == Seat.GUNNER
	var shell := take_shell(gunner)
	take_stab(gunner)
	return {
		"seat": seat,
		"pilot": pilot_cmd(dt),
		"pilot_active": (solo or seat == Seat.PILOT) and seat != Seat.OBSERVER,
		"rocket": ctl.pad_button(1) if gunner else fire_pressed(),
		"cannon": fire_pressed() if gunner else bindings.pressed("cannon"),
		"shell": shell,
		"aim": take_gun_aim(),
		"reset_pad": ctl.pad_button(0),
	}
