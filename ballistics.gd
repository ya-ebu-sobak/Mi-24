extends RefCounted
# Баллистический вычислитель: лазерный дальномер, поправки на падение снаряда,
# упреждение по движущейся цели. Ничего не знает о камере, HUD и вводе.
# Использование: Ballistics.ray_hit(...) — дальность, gun_elevation()/rocket_solution() —
# угол возвышения для попадания, lead_point() — точка упреждения.

const Terrain = preload("res://terrain.gd")
const G := 9.81

# Луч из from по dir: первая цель (если задан targets.gd) или рельеф.
# Шаг растёт с дальностью, у рельефа — дихотомия. Возвращает {} или {"dist", "id", "pos"}.
static func ray_hit(from: Vector3, dir: Vector3, max_dist := 4500.0, targets = null) -> Dictionary:
	var t := 0.0
	var prev := from
	var step := 2.0
	while t < max_dist:
		t = minf(t + step, max_dist)
		var p := from + dir * t
		if targets != null:
			var th: Dictionary = targets.hit_segment(prev, p)
			if not th.is_empty():
				return {"dist": from.distance_to(th["pos"]), "id": th["id"], "pos": th["pos"]}
		if p.y <= Terrain.height(p.x, p.z):
			var a := prev
			var b := p
			for i in 8:
				var m := a.lerp(b, 0.5)
				if m.y <= Terrain.height(m.x, m.z):
					b = m
				else:
					a = m
			return {"dist": from.distance_to(b), "id": -1, "pos": b}
		prev = p
		step = maxf(2.0, t * 0.01)
	return {}

# Угол возвышения ствола (рад) для настильной траектории (пушка):
# малая ветвь решения sin(2θ) = g·R / v².
static func gun_elevation(v: float, r: float) -> float:
	if r < 1.0 or v < 1.0:
		return 0.0
	return 0.5 * asin(clampf(G * r / (v * v), -1.0, 1.0))

# Время полёта снаряда с постоянной скоростью на наклонную дальность r.
static func gun_tof(v: float, r: float) -> float:
	return r / maxf(v, 1.0)

# Дальнейшая точка упреждения: цель + (v_цели − v_стрелка)·t, t уточняется итерациями.
static func lead_point(target_pos: Vector3, target_vel: Vector3, shooter_pos: Vector3, shooter_vel: Vector3, speed: float) -> Dictionary:
	var rel := target_vel - shooter_vel
	var tof := shooter_pos.distance_to(target_pos) / maxf(speed, 1.0)
	var aim := target_pos
	for i in 3:
		aim = target_pos + rel * tof
		tof = shooter_pos.distance_to(aim) / maxf(speed, 1.0)
	return {"pos": aim, "tof": tof}

# Пробная траектория С-8 в вертикальной плоскости: тяга вдоль вектора скорости,
# как в weapons.gd. Запуск с высоты h0 над целью; y отсчитывается от точки пуска.
# Возвращает {} или {"range": м, "tof": с}.
static func _rocket_sim(v0: float, accel: float, motor_t: float, elev: float, h0: float) -> Dictionary:
	var vx := v0 * cos(elev)
	var vy := v0 * sin(elev)
	var x := 0.0
	var y := 0.0
	var t := 0.0
	var dt := 0.02
	while t < 45.0:
		var px := x
		var py := y
		var sp := sqrt(vx * vx + vy * vy)
		var a := accel if t < motor_t else 0.0
		if sp > 0.1:
			vx += a * vx / sp * dt
			vy += a * vy / sp * dt
		vy -= G * dt
		x += vx * dt
		y += vy * dt
		t += dt
		if y <= -h0:
			var k := 0.0 if absf(y - py) < 1e-6 else clampf((-h0 - py) / (y - py), 0.0, 1.0)
			return {"range": lerpf(px, x, k), "tof": t - dt + dt * k}
	return {}

# Угол возвышения пуска С-8 (рад), чтобы поразить цель на горизонтальной дальности r
# при превышении места пуска над целью h0. Возвращает {} если решение не найдено.
static func rocket_solution(v0: float, accel: float, motor_t: float, r: float, h0: float) -> Dictionary:
	if r < 5.0:
		return {}
	# Реалистичный диапазон углов пуска НАР по наземной цели: от −14° до ~20°.
	var lo := -0.25
	var hi := 0.35
	var hi_sim := _rocket_sim(v0, accel, motor_t, hi, h0)
	if hi_sim.is_empty() or hi_sim["range"] < r:
		return {}
	for i in 20:
		var mid := 0.5 * (lo + hi)
		var s := _rocket_sim(v0, accel, motor_t, mid, h0)
		var rr: float = -1.0 if s.is_empty() else float(s["range"])
		if rr < r:
			lo = mid
		else:
			hi = mid
	var sol := _rocket_sim(v0, accel, motor_t, 0.5 * (lo + hi), h0)
	return {"elev": 0.5 * (lo + hi), "tof": sol["tof"]}
