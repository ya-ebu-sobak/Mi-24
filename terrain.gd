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
