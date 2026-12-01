extends RefCounted
# Детерминированный рельеф: одинаков у всех клиентов, состояния не хранит.

static func height(x: float, z: float) -> float:
	var f := clampf((Vector2(x, z).length() - 70.0) / 220.0, 0.0, 1.0)
	var s := f * f * (3.0 - 2.0 * f)
	return s * maxf(0.0, 20.0 * sin(x * 0.0055 + 1.0) * cos(z * 0.0048) + 8.0 * sin(x * 0.015 + z * 0.012))
