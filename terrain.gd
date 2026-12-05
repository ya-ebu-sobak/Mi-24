extends RefCounted
# Детерминированный рельеф: одинаков у всех клиентов, состояния не хранит.

# База вертолёта: за позициями союзников, далеко от фронта. Вокруг неё и вокруг центра карты рельеф плоский.
const BASE_X := -3300.0
const BASE_Z := 0.0
const BASE := Vector2(BASE_X, BASE_Z)

static func height(x: float, z: float) -> float:
	var bx := x - BASE_X
	var bz := z - BASE_Z
	var d2 := minf(x * x + z * z, bx * bx + bz * bz)
	var f := clampf((sqrt(d2) - 70.0) / 220.0, 0.0, 1.0)
	var s := f * f * (3.0 - 2.0 * f)
	return s * maxf(0.0, 20.0 * sin(x * 0.0055 + 1.0) * cos(z * 0.0048) + 8.0 * sin(x * 0.015 + z * 0.012))
