extends RefCounted

# Часы общие для карты и мира. Смена рейса и перемотка не требуют прохода
# по истории. Точность до секунды нужна только тексту на карточке.
const FIELDS := ["Берег", "Лесной", "Озёрный"]
const SITES := [Vector2(-8750, 3290), Vector2(0, 4280), Vector2(8750, 3290)]
const PILOTS := ["Анна", "Борис"]
const ROUTES := [[0, 1, 2], [2, 1, 0]]
const FLIGHT := 600
const STOP := 300
const PERIOD := FLIGHT + STOP
const RADIUS := 500.0
const CIRCLE := TAU * RADIUS

static func flight_at(i: int, now: float) -> Dictionary:
	var elapsed := maxf(0.0, now) - (i + 1) * STOP
	var whole := floori(elapsed + 0.000001)
	var completed := maxi(0, (whole + STOP) / PERIOD)
	var flown := whole - completed * PERIOD
	var route: Array = ROUTES[i]
	var start: int = route[completed % route.size()]
	var end: int = route[(completed + 1) % route.size()]
	var seconds := maxf(0.0, elapsed - completed * PERIOD)
	return {"start": start, "end": end, "flying": flown >= 0, "remaining": FLIGHT - flown if flown >= 0 else -flown,
		"percent": maxi(0, flown) * 100 / FLIGHT, "position": point(start, end, seconds / FLIGHT),
		"landings": completed, "minutes": (completed * FLIGHT + maxi(0, flown)) / 60, "seconds": seconds}

# По одному кругу в каждую сторону. Длина дуги входит в общее расстояние,
# поэтому скорость и касательная совпадают на стыках с прямыми.
static func point(start: int, end: int, t: float) -> Vector2:
	var a: Vector2 = SITES[start]
	var b: Vector2 = SITES[end]
	if t <= 0.0 or t >= 1.0 or t == 0.5:
		return a.lerp(b, clampf(t, 0.0, 1.0))
	var length := a.distance_to(b)
	var direction := a.direction_to(b)
	var s := (length + 2.0 * CIRCLE) * t
	for k in 2:
		var along := length * (0.25 + k * 0.5)
		if s <= along:
			break
		if s < along + CIRCLE:
			var angle := (s - along) / RADIUS
			var side := 1.0 if k == 0 else -1.0
			return a + direction * (along + RADIUS * sin(angle)) + direction.rotated(PI * 0.5) * (side * RADIUS * (1.0 - cos(angle)))
		s -= CIRCLE
	return a + direction * s

# Вход и выход проходят над условными аэродромами. Высоту задаём один раз
# для маршрута, без опроса рельефа по каждому кадру. Запас проверяет тест.
static func location(i: int, start: int, end: int, t: float) -> Vector3:
	var p := point(start, end, t)
	var climb := smoothstep(0.0, 0.20, minf(t, 1.0 - t))
	var top := 1050.0 if start == 2 or end == 2 else 550.0
	var height := lerpf(340.0, top, climb) + 105.0 * i
	return Vector3(p.x, height, p.y)

# В модели нос направлен по локальной оси −X. Крен плавно меняется на входе в круг и на выходе.
static func pose(i: int, start: int, end: int, t: float) -> Transform3D:
	var center := location(i, start, end, t)
	var from := location(i, start, end, maxf(0.0, t - 0.001))
	var to := location(i, start, end, minf(1.0, t + 0.001))
	var fwd := from.direction_to(to)
	var right := fwd.cross(Vector3.UP).normalized()
	var axes := Basis(-fwd, right.cross(fwd), -right)
	var length: float = SITES[start].distance_to(SITES[end]) + 2.0 * CIRCLE
	var speed := length / FLIGHT
	var s := length * t
	var arc := (length - 2.0 * CIRCLE) * 0.25
	var travel := minf(s, length - s) - arc
	var weight := smoothstep(0.0, 2.5 * speed, minf(travel, CIRCLE - travel))
	var bank := atan(speed * speed / (9.81 * RADIUS)) * weight * (1 if t < 0.5 else -1)
	return Transform3D(axes.rotated(fwd, bank), center)
