extends RefCounted

# Положение камеры хранится в градусах с двойной точностью. Векторы рисования
# остаются возле локального начала координат независимо от длины прогулки.
const Elevation = preload("res://balkans/elevation.gd")
const METRES := 111195.0
const MARGIN := 37500.0
const MIN_HEIGHT := 120.0
const MAX_HEIGHT := 6800.0
# Долгота, широта, высота над поверхностью, направление по часовой стрелке, наклон.
const STOPS := [
	["Которский залив", 18.713, 42.513, 1020, 228, -14],
	["Сплит", 16.529, 43.552, 1260, 236, -11],
	["Корнаты", 15.281, 43.84, 1480, 317, -19],
	["Долина Дравы", 18.825, 45.49, 920, 315, -19],
	["Австрийские Альпы", 12.887, 47.003, 1680, 300, -10],
	["Горы Рила", 23.706, 42.223, 1120, 241, -11],
	["Санторини", 25.466, 36.416, 1290, 248, -18],
	["Адриатика", 16.588, 43.247, 180, 224, -13],
]
var index := 0
var lon := 0.0
var lat := 0.0
var heading := 0.0
var pitch := 0.0
var height := 0.0
var altitude := 0.0
var ground := 0.0
var distance := 0.0
var _data: Elevation

func _init(grid: Elevation) -> void:
	_data = grid
	visit(0)

func location() -> Vector2:
	return Vector2(lon, lat)

func title() -> String:
	return STOPS[index][0] if index >= 0 else "Свободный обзор"

func visit(number: int) -> void:
	index = posmod(number, STOPS.size())
	var stop: Array = STOPS[index]
	heading = stop[4]
	pitch = stop[5]
	height = stop[3]
	_place(stop[1], stop[2])

func pick(point: Vector2) -> void:
	if not point.is_finite():
		return
	index = -1
	height = 1500.0
	pitch = -16.0
	_place(point.x, point.y)

func _place(east: float, north: float) -> void:
	_move(east, north)
	distance = 0
	altitude = ground + height

func _move(east: float, north: float) -> void:
	# За границей сетки нет высот. Оставляем полосу до полного затухания дымки.
	lat = latitude(north, _data.bounds)
	lon = longitude(east, lat, _data.bounds)
	ground = maxf(0.0, _data.sample(lon, lat))

# Границы указателя на карте совпадают с границами движения камеры.
static func latitude(north: float, bounds: Rect2) -> float:
	var edge := MARGIN / METRES
	return clampf(north, bounds.position.y + edge, bounds.end.y - edge)

static func longitude(east: float, north: float, bounds: Rect2) -> float:
	var edge := MARGIN / METRES / cos(deg_to_rad(north))
	return clampf(east, bounds.position.x + edge, bounds.end.x - edge)

func turn(degrees: Vector2) -> bool:
	var old_heading := heading
	var old_pitch := pitch
	heading = wrapf(heading + degrees.x, 0.0, 360.0)
	pitch = clampf(pitch + degrees.y, -87.0, 36.0)
	return old_heading != heading or old_pitch != pitch

func climb(factor: float) -> bool:
	var was := height
	height = clampf(height * factor, MIN_HEIGHT, MAX_HEIGHT)
	altitude = maxf(ground + MIN_HEIGHT, altitude + height - was)
	return was != height

func advance(delta: float, axes: Vector2, fast: bool) -> bool:
	var seconds := clampf(delta, 0.0, 0.1)
	var speed := clampf(height * 0.18, 65.0, 425.0) * (6.0 if fast else 1.0)
	var dir := axes.limit_length(1.0).rotated(-deg_to_rad(heading)) * speed * seconds
	var prior_lon := lon
	var prior_lat := lat
	var metres_east := METRES * cos(deg_to_rad(lat))
	_move(lon + dir.x / metres_east, lat + dir.y / METRES)
	var step := Vector2((lon - prior_lon) * metres_east, (lat - prior_lat) * METRES).length()
	distance += step
	if index >= 0 and distance > 20000.0:
		index = -1
	# Сглаживаем перепады высоты, но камера не опускается в склон.
	var goal := ground + height
	var diff := goal - altitude
	altitude = maxf(ground + MIN_HEIGHT, lerpf(altitude, goal, 1.0 - exp(-2.6 * seconds)))
	if absf(diff) < 0.05:
		altitude = goal
	return step > 0.001 or absf(diff) > 0.001
