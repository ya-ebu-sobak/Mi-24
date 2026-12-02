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
#   rocket/cannon — спусковые крюки оружия, замапленные по текущей роли
#   aim          — накопленный сдвиг наводки турели за кадр (рад)
#   reset_pad    — кнопка 0 джойстика (сброс после аварии)

const Ctl = preload("res://ctl.gd")

enum Seat { PILOT, GUNNER }

var ctl

var pending_aim := Vector2.ZERO

func _init() -> void:
	ctl = Ctl.new()

func add_gun_aim(rel: Vector2, sens: float) -> void:
	pending_aim += Vector2(-rel.x, -rel.y) * sens

func take_gun_aim() -> Vector2:
	var a := pending_aim
	pending_aim = Vector2.ZERO
	return a

# ЛКМ, пробел или кнопка 0 джойстика (курок)
func fire_pressed() -> bool:
	return Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		or Input.is_key_pressed(KEY_SPACE) \
		or ctl.pad_button(0)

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

# Пилот: ЛКМ/пробел/курок — ракеты, G — пушка по текущей наводке.
# Стрелок: ЛКМ/пробел/курок — пушка, ПКМ/F/кнопка 1 — ракеты.
func actions(dt: float, seat: int, solo: bool) -> Dictionary:
	var gunner := seat == Seat.GUNNER
	return {
		"seat": seat,
		"pilot": pilot_cmd(dt),
		"pilot_active": solo or seat == Seat.PILOT,
		"rocket": (Input.is_key_pressed(KEY_F) or ctl.pad_button(1)) if gunner else fire_pressed(),
		"cannon": fire_pressed() if gunner else Input.is_key_pressed(KEY_G),
		"aim": take_gun_aim(),
		"reset_pad": ctl.pad_button(0),
	}
