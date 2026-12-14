extends RefCounted

# Прогон планирования и просмотр полёта считают завершённые минуты и секунды.
# Сумма 60 кадров по 1/60 может дать 0,9999999999999999 вместо единицы.
static func advance(elapsed: float, delta: float, rate: float) -> float:
	var next := elapsed + delta * rate
	var whole := roundf(next)
	return whole if absf(next - whole) < 1e-9 else next
