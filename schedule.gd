extends RefCounted

# Условные гражданские аэродромы. Координаты в метрах от центра квадрата 48 км.
const FIELDS := ["Берег", "Лесной", "Озёрный"]
const POINTS := [Vector2(-14800, 9200), Vector2(-2600, -14500), Vector2(15400, 4400)]
const CREWS := ["Анна", "Борис"]
const ROUTES := [[0, 1, 2], [2, 1, 0]]
const FLIGHT := 600
const STOP := 300
const PERIOD := FLIGHT + STOP
const HISTORY := 6

# Номер рейса и время вылета не зависят от количества вызовов или порядка кадров.
static func _leg(crew: int, number: int) -> Dictionary:
	var route: Array = ROUTES[crew]
	var departure := (crew + 1) * STOP + number * PERIOD
	return {"crew": crew, "number": number + 1, "from": route[number % route.size()],
		"to": route[(number + 1) % route.size()], "departure": departure, "arrival": departure + FLIGHT}

# Только чтение часов кампании. Даже после большого скачка перебираем лишь хвост журнала.
static func snapshot(war_clock: float) -> Dictionary:
	var now := maxi(0, floori(war_clock))
	var pilots := []
	var history := []
	for crew in CREWS.size():
		var elapsed := now - (crew + 1) * STOP
		var completed := maxi(0, (elapsed + STOP) / PERIOD)
		var leg := _leg(crew, completed)
		var airborne: bool = now >= leg.departure
		var seconds := maxi(0, now - leg.departure)
		var progress := float(seconds) / FLIGHT
		var origin: Vector2 = POINTS[leg.from]
		pilots.append({"leg": leg, "airborne": airborne, "progress": progress,
			"position": origin.lerp(POINTS[leg.to], progress),
			"completed": completed, "air_seconds": completed * FLIGHT + seconds})
		for number in range(completed - 1, maxi(0, completed - HISTORY) - 1, -1):
			history.append(_leg(crew, number))
	history.sort_custom(func(a, b): return a.arrival > b.arrival)
	return {"time": now, "pilots": pilots, "history": history.slice(0, HISTORY)}
