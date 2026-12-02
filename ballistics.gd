extends RefCounted
# Баллистический вычислитель: лазерный дальномер, поправки на падение снаряда,
# упреждение по движущейся цели. Ничего не знает о камере, HUD и вводе.
# Использование: Ballistics.ray_hit(...) — лазерная дальность, impact_point() — CCIP
# (точка падения С-8 и пушки), lead_point() — точка упреждения.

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

# CCIP: куда упадёт снаряд, пущенный прямо сейчас из origin со скоростью v0.
# Тяга вдоль вектора скорости в течение motor_t, дальше — баллистика.
# Пересечение с целью (если задан targets.gd) или рельефом. Возвращает {} или {"pos", "tof"}.
static func impact_point(origin: Vector3, v0: Vector3, accel: float, motor_t: float, lifetime: float, targets = null) -> Dictionary:
	var p := origin
	var vel := v0
	var t := 0.0
	var dt := 0.02
	while t < lifetime:
		var prev := p
		var sp := vel.length()
		if sp > 0.1 and t < motor_t:
			vel += vel * (accel * dt / sp)
		vel.y -= G * dt
		p += vel * dt
		t += dt
		if targets != null:
			var th: Dictionary = targets.hit_segment(prev, p)
			if not th.is_empty():
				return {"pos": th["pos"], "tof": t}
		if p.y <= Terrain.height(p.x, p.z):
			var a := prev
			var b := p
			for i in 8:
				var m := a.lerp(b, 0.5)
				if m.y <= Terrain.height(m.x, m.z):
					b = m
				else:
					a = m
			return {"pos": b, "tof": t}
	return {}
