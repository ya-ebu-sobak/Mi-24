extends RefCounted
# Баллистический вычислитель: лазерный дальномер, поправки на падение снаряда,
# упреждение по движущейся цели. Ничего не знает о камере, HUD и вводе.
# Использование: Ballistics.ray_hit(...) — лазерная дальность, impact_point() — CCIP
# (точка падения С-8 и пушки), lead_point() — точка упреждения.

const Terrain = preload("res://terrain.gd")
const G := 9.81
# Доля гравитации у работающего двигателя и время выклинивания наследованной скорости —
# должны совпадать с MOTOR_G/MOTOR_BLEND в weapons.gd (модель полёта ракеты одна на двоих)
const MOTOR_G := 0.15
const MOTOR_BLEND := 0.35

# Луч из from по dir: первая цель (если задан targets.gd) или рельеф.
# Шаг растёт с дальностью, у рельефа — дихотомия. Возвращает {} или {"dist", "id", "pos"}.
static func ray_hit(from: Vector3, dir: Vector3, max_dist := 4500.0, targets = null) -> Dictionary:
	var t_hit := max_dist
	var hit_id := -1
	if targets != null:
		var r: Dictionary = targets.ray_target(from, dir, max_dist)
		if not r.is_empty():
			t_hit = r["t"]
			hit_id = r["id"]
	var t := 0.0
	var prev := from
	var step := 4.0
	while t < t_hit:
		t = minf(t + step, t_hit)
		var p := from + dir * t
		if p.y <= Terrain.surface(p.x, p.z):
			var a := prev
			var b := p
			for i in 8:
				var m := a.lerp(b, 0.5)
				if m.y <= Terrain.surface(m.x, m.z):
					b = m
				else:
					a = m
			return {"dist": from.distance_to(b), "id": -1, "pos": b}
		prev = p
		step = maxf(4.0, t * 0.02)
	if hit_id >= 0:
		return {"dist": t_hit, "id": hit_id, "pos": from + dir * t_hit}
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

# CCIP: куда упадёт снаряд, пущенный прямо сейчас из origin.
# Модель та же, что в weapons._update_rockets: во время motor_t скорость =
# inherit * blend + dir * (muzzle + accel * t), гравитация — долей MOTOR_G (аналитически),
# наследованная скорость вертолёта выклинивается за MOTOR_BLEND; после мотора — баллистика.
# Пересечение с целью (если задан targets.gd) или рельефом. Возвращает {} или {"pos", "tof"}.
static func impact_point(origin: Vector3, inherit: Vector3, dir: Vector3, muzzle: float,
		accel: float, motor_t: float, lifetime: float, targets = null) -> Dictionary:
	var p := origin
	var vel := Vector3.ZERO
	var t := 0.0
	var dt := 0.04
	while t < lifetime:
		var prev := p
		if t < motor_t:
			var blend := 1.0 - clampf(t / MOTOR_BLEND, 0.0, 1.0)
			vel = inherit * blend + dir * (muzzle + accel * t)
			vel.y -= G * MOTOR_G * t
		else:
			vel.y -= G * dt
		p += vel * dt
		t += dt
		if targets != null:
			var th: Dictionary = targets.hit_segment(prev, p)
			if not th.is_empty():
				return {"pos": th["pos"], "tof": t}
		if p.y <= Terrain.surface(p.x, p.z):
			var a := prev
			var b := p
			for i in 8:
				var m := a.lerp(b, 0.5)
				if m.y <= Terrain.surface(m.x, m.z):
					b = m
				else:
					a = m
			return {"pos": b, "tof": t}
	# Не успели за lifetime — добираем баллистику крупным шагом, пока не найдём рельеф/цель
	var dt2 := 0.15
	var safety := 0
	while safety < 1000:               # ~150 с — с запасом на любой тангаж
		safety += 1
		var prev2 := p
		vel.y -= G * dt2
		p += vel * dt2
		t += dt2
		if targets != null:
			var th2: Dictionary = targets.hit_segment(prev2, p)
			if not th2.is_empty():
				return {"pos": th2["pos"], "tof": t}
		if p.y <= Terrain.surface(p.x, p.z):
			var a2 := prev2
			var b2 := p
			for i in 8:
				var m2 := a2.lerp(b2, 0.5)
				if m2.y <= Terrain.surface(m2.x, m2.z):
					b2 = m2
				else:
					a2 = m2
			return {"pos": b2, "tof": t}
	return {}
	
