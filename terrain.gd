extends RefCounted
# Детерминированный рельеф: одинаковый у всех клиентов, состояния не хранит.
# Плоская зона у площадки, холмы, горы по краям, реки-каналы и море по окружности.
# Дороги — радиальные полилинии от площадки (движение юнитов, см. targets.gd).

const SIZE := 12000.0          # сторона квадрата карты (центр в 0,0)
const GRID_N := 200            # плотность рендер-сетки рельефа
const SEA_START := 4300.0      # где начинается уход дна под воду
const SEA_END := 5300.0        # дальше — сплошное море
const SEA_DEPTH := -16.0
const WATER_LEVEL := -0.4

# Плавный переход (smoothstep) между e0 и e1
static func _sstep(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / (e1 - e0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

# База вертолёта: за позициями союзников, далеко от фронта. Вокруг неё и вокруг центра карты рельеф плоский.
const BASE_X := -3300.0
const BASE_Z := 0.0
const BASE := Vector2(BASE_X, BASE_Z)

static func height(x: float, z: float) -> float:
	var bx := x - BASE_X
	var bz := z - BASE_Z
	var r := sqrt(minf(x * x + z * z, bx * bx + bz * bz))
	# плоская зона у площадки и у базы союзников
	var f := clampf((r - 70.0) / 260.0, 0.0, 1.0)
	var flat := 1.0 - f * f * (3.0 - 2.0 * f)
	# холмы
	var hills := 14.0 * sin(x * 0.0055 + 1.0) * cos(z * 0.0048) \
		+ 9.0 * sin(x * 0.015 + z * 0.012) \
		+ 6.0 * sin(x * 0.031 - z * 0.027 + 0.6)
	var h := maxf(0.0, hills) * (1.0 - flat)
	# горы по краям карты
	var mf := pow(clampf((r - 2200.0) / 1900.0, 0.0, 1.0), 2.0)
	var ridge := 1.0 - absf(sin(x * 0.0013 + 0.4) + 0.7 * sin(z * 0.0011 - 0.9))
	h += mf * (150.0 * maxf(ridge, 0.0) + 30.0 * sin(x * 0.006 + z * 0.005))
	# реки: извилистые каналы, не режут горы
	var d1 := absf(x - _river1_x(z))
	var d2 := absf(z - _river2_z(x))
	var m1 := 1.0 - clampf(d1 / 130.0, 0.0, 1.0)
	var m2 := 1.0 - clampf(d2 / 130.0, 0.0, 1.0)
	var rf := 1.0 - _sstep(2600.0, 3400.0, r)
	m1 = m1 * m1 * (3.0 - 2.0 * m1) * rf
	m2 = m2 * m2 * (3.0 - 2.0 * m2) * rf
	h = lerpf(h, -3.0, maxf(m1, m2))
	# море по окружности
	h = lerpf(h, SEA_DEPTH, _sstep(SEA_START, SEA_END, r))
	return h

static func _river1_x(z: float) -> float:
	return -900.0 + 700.0 * sin(z * 0.0007 + 0.8)

static func _river2_z(x: float) -> float:
	return 1500.0 + 650.0 * sin(x * 0.0008 + 2.0)

# Точная высота поверхности рендер-меша (билинейная интерполяция по ячейке сетки):
# юниты и камера стоят на видимой земле, а не на аналитическом рельефе.
static func surface(x: float, z: float) -> float:
	var step := SIZE / GRID_N
	var fx := clampf((x + SIZE / 2.0) / step, 0.0, GRID_N - 0.0001)
	var fz := clampf((z + SIZE / 2.0) / step, 0.0, GRID_N - 0.0001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := height(-SIZE / 2.0 + i * step, -SIZE / 2.0 + j * step)
	var h10 := height(-SIZE / 2.0 + (i + 1) * step, -SIZE / 2.0 + j * step)
	var h01 := height(-SIZE / 2.0 + i * step, -SIZE / 2.0 + (j + 1) * step)
	var h11 := height(-SIZE / 2.0 + (i + 1) * step, -SIZE / 2.0 + (j + 1) * step)
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

# ---------------------------------------------------------------- дороги

var _roads: Array = []         # [PackedVector2Array, ...] — полилинии от площадки

# 7 радиальных дорог: точка каждые 250 м до 4100 м, извилистость — боковое смещение
func roads() -> Array:
	if not _roads.is_empty():
		return _roads
	var dirs := [0.0, 0.75, 1.55, 2.5, 3.5, 4.4, 5.35]
	for k in dirs.size():
		var a: float = dirs[k]
		var d := Vector2(cos(a), sin(a))
		var pts := PackedVector2Array()
		for s in range(0, 4101, 250):
			var side := 300.0 * sin(s * 0.0011 + k * 1.7)
			pts.append(d * float(s) + Vector2(-d.y, d.x) * side)
		_roads.append(pts)
	return _roads

func road_length(idx: int) -> float:
	var pts: PackedVector2Array = roads()[idx]
	return float((pts.size() - 1) * 250)

# Точка на дороге idx на дистанции s (м). Возвращает {"p": Vector2, "d": Vector2} —
# позиция и направление дороги в этой точке (для ориентации и движения юнитов).
func road_point(idx: int, s: float) -> Dictionary:
	var pts: PackedVector2Array = roads()[idx]
	var span := 250.0
	var m := clampf(s / span, 0.0, float(pts.size() - 1))
	var i := mini(int(m), pts.size() - 2)
	var t := m - i
	var seg := pts[i + 1] - pts[i]
	return {"p": pts[i] + seg * t, "d": seg.normalized()}
