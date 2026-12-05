extends RefCounted
# Модель полёта Ми-24: тяга ротора, инерция, моменты, вихревое кольцо.
# Ничего не знает про HUD, камеру, звук и источник ввода.
# Использование: heli.step(dt, cmd), где cmd = {pit, rol, yaw, col_abs, dcol, snappy}.

const Terrain = preload("res://terrain.gd")
const Damage = preload("res://damage.gd")

const G := 9.81
const GEAR := 1.9
const SPAWN := Vector3(Terrain.BASE_X, GEAR, Terrain.BASE_Z)   # стартовая площадка
const SPAWN_YAW := -PI / 2.0   # нос на восток — к фронту
# Доля реактивного момента винта, которую компенсирует автомат руддера:
# 0.0 — не компенсирует (нужны педали), 1.0 — компенсирует полностью (аркадно).
const TAIL_AUTO := 1.0

signal crashed(msg: String)
signal reset_done

var pos := SPAWN
var vel := Vector3.ZERO
var rot := Quaternion(Vector3.UP, SPAWN_YAW)
var w := Vector3.ZERO          # угловая скорость в осях корпуса

# Сглаженные команды пилота
var i_col := 0.0
var i_pit := 0.0
var i_rol := 0.0
var i_yaw := 0.0
# Запаздывание винта
var e_pit := 0.0
var e_rol := 0.0
var e_yaw := 0.0
var e_col := 0.0   # раскрутка тяги: циклик меняется мгновенно, обороты винта — с инерцией

var is_crashed := false
var hardcore := false          # хардкор: сильнее инерция, слабее демпфирование и драг — вертолёт тяжелее
var dmg := Damage.new()        # боевая модель узлов: двигатели, ротор, хвост, турель

func reset(spawn := SPAWN) -> void:
	pos = spawn
	vel = Vector3.ZERO
	rot = Quaternion(Vector3.UP, SPAWN_YAW)
	w = Vector3.ZERO
	i_col = 0.0
	i_pit = 0.0
	i_rol = 0.0
	i_yaw = 0.0
	e_pit = 0.0
	e_rol = 0.0
	e_yaw = 0.0
	e_col = 0.0
	is_crashed = false
	dmg.reset()
	reset_done.emit()

func _crash(m: String) -> void:
	is_crashed = true
	crashed.emit(m)

# --- Удобные геттеры для камеры и HUD ---

func forward() -> Vector3:
	return rot * Vector3(0, 0, -1)

func right() -> Vector3:
	return rot * Vector3(1, 0, 0)

func agl() -> float:
	return maxf(0.0, pos.y - GEAR - Terrain.surface(pos.x, pos.z))

func pitch_rad() -> float:
	return asin(clampf(forward().y, -1.0, 1.0))

func roll_rad() -> float:
	return asin(clampf(-right().y, -1.0, 1.0))

func heading_deg() -> float:
	var fw := forward()
	return fposmod(rad_to_deg(atan2(fw.x, -fw.z)), 360.0)

func speed_kmh() -> float:
	return vel.length() * 3.6

# --- Симуляция ---

func set_hardcore(on: bool) -> void:
	hardcore = on

func step(dt: float, cmd: Dictionary) -> void:
	if is_crashed:
		return
	_apply_cmd(dt, cmd)
	_integrate(dt)

func _apply_cmd(dt: float, cmd: Dictionary) -> void:
	# В хардкоре команды отрабатываются ленивее — инерция управления
	var rate := (5.0 if hardcore else 25.0) if cmd.get("snappy", false) else (1.1 if hardcore else 4.0)
	var k := 1.0 - exp(-dt * rate)
	i_pit += (float(cmd.get("pit", 0.0)) - i_pit) * k
	i_rol += (float(cmd.get("rol", 0.0)) - i_rol) * k
	i_yaw += (float(cmd.get("yaw", 0.0)) - i_yaw) * k
	var ca := float(cmd.get("col_abs", -1.0))
	if ca >= 0.0:
		i_col = ca
	else:
		i_col = clampf(i_col + float(cmd.get("dcol", 0.0)) * dt, 0.0, 1.0)

func _integrate(dt: float) -> void:
	# Тяга следует за цикликом с инерцией раскрутки винта: в хардкоре двигатель тяжёлый,
	# падение нельзя «загасить» мгновенным выбросом шага
	var tau_col := 1.1 if hardcore else 0.15
	e_col += (i_col - e_col) * (1.0 - exp(-dt / tau_col))
	var col := e_col
	# Лаг винта: в хардкоре циклик "догоняет" команды заметно дольше
	var tau_cyc := 0.5 if hardcore else 0.15
	var tau_ped := 0.3 if hardcore else 0.10
	e_pit += (i_pit - e_pit) * (1.0 - exp(-dt / tau_cyc))
	e_rol += (i_rol - e_rol) * (1.0 - exp(-dt / tau_cyc))
	e_yaw += (i_yaw - e_yaw) * (1.0 - exp(-dt / tau_ped))
	var vb := rot.inverse() * vel
	var hs := Vector2(vb.x, vb.z).length()
	var vf := maxf(0.0, -vb.z)
	var agl_m := pos.y - GEAR - Terrain.surface(pos.x, pos.z)
	# тяга: эффект переносной скорости, эффект земли, вихревое кольцо
	# в хардкоре машина тяжелей: висение ближе к 0.75 циклика, запас тяги ~1.3g (как у загруженного Ми-24)
	# повреждения: располагаемая мощность узлов (двигатели суммарно, один разрушен —
	# оставшийся с аварийной форсировкой) и живучесть несущего ротора
	var T := col * (13.0 if hardcore else 20.0) * (1.0 + 0.1 * minf(1.0, hs / 18.0))
	T *= dmg.thrust_factor() * dmg.rotor_factor()
	T *= 1.0 + 0.15 * exp(-maxf(agl_m, 0.0) / 5.0)
	if vb.y < -8.0 and hs < 12.0:
		T *= maxf(0.45, 1.0 - (-vb.y - 8.0) * 0.07)
	# Драг: в хардкоре заметно слабее — скорость не сбрасывается сама, нужна контр-тяга цикликом
	var dx := 0.0035 if hardcore else 0.012
	var dy := 0.015 if hardcore else 0.06
	var dz := 0.0004 if hardcore else 0.0012
	var dzc := 0.006 if hardcore else 0.03
	var ab := Vector3(
		-(dx * absf(vb.x) + dy) * vb.x,
		T + 0.0008 * vf * vf - (0.04 * absf(vb.y) + 0.08) * vb.y,
		-(dz * absf(vb.z) + dzc) * vb.z)
	ab = rot * ab
	ab.y -= G
	vel += ab * dt
	pos += vel * dt
	# вращение: момент от циклика, демпфирование, реактивный момент, флюгерная устойчивость
	# авторотация циклика в хардкоре сдвинута к висению (0.75); момент циклика вдвое слабее —
	# угловая инерция: вращение разгоняется и останавливается медленно, не дёргается
	var ef := 0.35 + 0.65 * minf(1.0, col / (0.75 if hardcore else 0.5))
	# Угловое демпфирование: в хардкоре слабее — вертолёт продолжает движение по инерции,
	# наклонённый сам не выравнивается
	var d_pit := 0.45 if hardcore else 1.4
	var d_rol := 0.55 if hardcore else 1.8
	var m_pit := (0.6 if hardcore else 1.7) * dmg.rotor_factor()   # повреждённый ротор слабее держит циклики
	var m_rol := (0.8 if hardcore else 2.4) * dmg.rotor_factor()
	w.x += (-e_pit * m_pit * ef - d_pit * w.x) * dt
	w.z += (-e_rol * m_rol * ef - d_rol * w.z) * dt
	if hardcore:
		# потолок угловой скорости: бочку сделать нельзя, крен/тангаж нарастают медленно
		w.x = clampf(w.x, -0.55, 0.55)
		w.z = clampf(w.z, -0.8, 0.8)
	# рулевой винт: живой хвост держит реактивный момент и компенсирует авторулдер,
	# повреждённый — педали вялые, разрушенный — машину крутит реактивным моментом
	var tf := dmg.tail_factor()
	w.y += (-e_yaw * 1.8 * tf - (col - 0.49) * 2.5 * (1.0 - TAIL_AUTO * tf) - 1.1 * w.y - 0.01 * clampf(vb.x, -30.0, 30.0)) * dt
	var ang := w.length() * dt
	if ang > 1e-8:
		rot = (rot * Quaternion(w.normalized(), ang)).normalized()
	# земля
	var gh := Terrain.surface(pos.x, pos.z) + GEAR
	if pos.y < gh:
		var upv := rot * Vector3.UP
		var tilt := acos(clampf(upv.y, -1.0, 1.0))
		var h2 := Vector2(vel.x, vel.z).length()
		var im := -vel.y
		if im > 5.5:
			_crash("Жёсткая посадка: вертикальная скорость %.1f м/с." % im)
			return
		elif tilt > 0.6:
			_crash("Касание с большим креном или тангажем.")
			return
		elif h2 > 15.0:
			_crash("Слишком высокая скорость при касании: %d км/ч." % int(h2 * 3.6))
			return
		pos.y = gh
		if vel.y < 0.0:
			vel.y = 0.0
		var f := exp(-dt * 1.5)
		vel.x *= f
		vel.z *= f
		w *= exp(-dt * 3.0)
		if col < 0.42:
			var fw := rot * Vector3(0, 0, -1)
			var lv := Quaternion(Vector3.UP, atan2(-fw.x, -fw.z))
			rot = rot.slerp(lv, 1.0 - exp(-dt * 2.0))
