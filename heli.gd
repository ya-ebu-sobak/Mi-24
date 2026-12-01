extends RefCounted
# Модель полёта Ми-24: тяга ротора, инерция, моменты, вихревое кольцо.
# Ничего не знает про HUD, камеру, звук и источник ввода.
# Использование: heli.step(dt, cmd), где cmd = {pit, rol, yaw, col_abs, dcol, snappy}.

const Terrain = preload("res://terrain.gd")

const G := 9.81
const GEAR := 1.9
# Доля реактивного момента винта, которую компенсирует автомат руддера:
# 0.0 — не компенсирует (нужны педали), 1.0 — компенсирует полностью (аркадно).
const TAIL_AUTO := 1.0

signal crashed(msg: String)
signal reset_done

var pos := Vector3(0, GEAR, 0)
var vel := Vector3.ZERO
var rot := Quaternion.IDENTITY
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

var is_crashed := false

func reset(spawn := Vector3(0, GEAR, 0)) -> void:
	pos = spawn
	vel = Vector3.ZERO
	rot = Quaternion.IDENTITY
	w = Vector3.ZERO
	i_col = 0.0
	i_pit = 0.0
	i_rol = 0.0
	i_yaw = 0.0
	e_pit = 0.0
	e_rol = 0.0
	e_yaw = 0.0
	is_crashed = false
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
	return maxf(0.0, pos.y - GEAR - Terrain.height(pos.x, pos.z))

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

func step(dt: float, cmd: Dictionary) -> void:
	if is_crashed:
		return
	_apply_cmd(dt, cmd)
	_integrate(dt)

func _apply_cmd(dt: float, cmd: Dictionary) -> void:
	var k := 1.0 - exp(-dt * (25.0 if cmd.get("snappy", false) else 4.0))
	i_pit += (float(cmd.get("pit", 0.0)) - i_pit) * k
	i_rol += (float(cmd.get("rol", 0.0)) - i_rol) * k
	i_yaw += (float(cmd.get("yaw", 0.0)) - i_yaw) * k
	var ca := float(cmd.get("col_abs", -1.0))
	if ca >= 0.0:
		i_col = ca
	else:
		i_col = clampf(i_col + float(cmd.get("dcol", 0.0)) * dt, 0.0, 1.0)

func _integrate(dt: float) -> void:
	var col := i_col
	e_pit += (i_pit - e_pit) * (1.0 - exp(-dt / 0.15))
	e_rol += (i_rol - e_rol) * (1.0 - exp(-dt / 0.15))
	e_yaw += (i_yaw - e_yaw) * (1.0 - exp(-dt / 0.10))
	var vb := rot.inverse() * vel
	var hs := Vector2(vb.x, vb.z).length()
	var vf := maxf(0.0, -vb.z)
	var agl_m := pos.y - GEAR - Terrain.height(pos.x, pos.z)
	# тяга: эффект переносной скорости, эффект земли, вихревое кольцо
	var T := col * 20.0 * (1.0 + 0.1 * minf(1.0, hs / 18.0))
	T *= 1.0 + 0.15 * exp(-maxf(agl_m, 0.0) / 5.0)
	if vb.y < -8.0 and hs < 12.0:
		T *= maxf(0.45, 1.0 - (-vb.y - 8.0) * 0.07)
	var ab := Vector3(
		-(0.012 * absf(vb.x) + 0.06) * vb.x,
		T + 0.0008 * vf * vf - (0.04 * absf(vb.y) + 0.08) * vb.y,
		-(0.0012 * absf(vb.z) + 0.03) * vb.z)
	ab = rot * ab
	ab.y -= G
	vel += ab * dt
	pos += vel * dt
	# вращение: момент от циклика, демпфирование, реактивный момент, флюгерная устойчивость
	var ef := 0.35 + 0.65 * minf(1.0, col / 0.5)
	w.x += (-e_pit * 1.7 * ef - 1.4 * w.x) * dt
	w.z += (-e_rol * 2.4 * ef - 1.8 * w.z) * dt
	w.y += (-e_yaw * 1.8 - (col - 0.49) * 2.5 * (1.0 - TAIL_AUTO) - 1.1 * w.y - 0.01 * clampf(vb.x, -30.0, 30.0)) * dt
	var ang := w.length() * dt
	if ang > 1e-8:
		rot = (rot * Quaternion(w.normalized(), ang)).normalized()
	# земля
	var gh := Terrain.height(pos.x, pos.z) + GEAR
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
