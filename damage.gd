successfully downloaded text file (SHA: c2a61507d13d3c4b1487f2a530cfddb7e8bbd4dd)extends RefCounted
# Боевая модель повреждений Ми-24. Узлы: два двигателя, несущий ротор, хвост
# (рулевой винт и его передача), турель. Состояние узла — «живучесть» 0..1
# (1 — цел, 0 — разрушен). Модель знают только sim/heli/weapons/net;
# HUD читает состояние напрямую.
#
# Реализм:
#   - двигатели работают суммарно: один разрушен — оставшийся выдаёт аварийную
#     форсировку 115%, машина летит, если тяги хватает (висение может быть
#     недоступно, особенно в хардкоре);
#   - несущий ротор: тяга и эффективность цикликов падают пропорционально
#     живучести, разрушенный ротор = падение без управления;
#   - хвост: рулевой винт слабее — педали хуже держат реактивный момент,
#     авторулдер компенсирует только живую часть; разрушен — машину крутит;
#   - турель: привод замедляется пропорционально живучести, при разрушении
#     заклинивает (наведение стоит, огонь из пушки невозможен).

# Ось X — правый борт, Y — вверх, Z — назад (оси корпуса, как в weapons/heli).
# Опорные точки узлов в осях корпуса (м) — для выбора узла по близости взрыва.
const PART_POS := [
	Vector3(-0.9, 1.05, 1.0),   # ENGINE_L — левый двигатель
	Vector3(0.9, 1.05, 1.0),    # ENGINE_R — правый двигатель
	Vector3(0.0, 2.0, 0.4),     # ROTOR — втулка несущего винта
	Vector3(0.0, 0.5, 6.2),     # TAIL — хвостовая балка / рулевой винт
	Vector3(0.0, -0.75, -4.3),  # TURRET — установка пушки под носом
]
const PART_NAMES := ["ДВ ЛЕВ", "ДВ ПРАВ", "РОТОР", "ХВОСТ", "ТУРЕЛЬ"]
const PART_HP := [80.0, 80.0, 140.0, 100.0, 50.0]   # урон до полного разрушения узла
const ENGINE_SURGE := 1.15       # аварийная форсировка единственного двигателя
const JAM_THRESHOLD := 0.05       # ниже — привод турели заклинен

enum Part { ENGINE_L, ENGINE_R, ROTOR, TAIL, TURRET }

var cond := [1.0, 1.0, 1.0, 1.0, 1.0]   # живучесть узлов, 0..1

func reset() -> void:
	cond = [1.0, 1.0, 1.0, 1.0, 1.0]

# Ремонт на базе: узлы восстанавливаются медленно и одновременно.
func repair(dt: float) -> void:
	for i in cond.size():
		cond[i] = minf(1.0, cond[i] + dt * 0.04)

# Нанести урон узлу (dmg — «единицы урона», живучесть падает на dmg/hp).
func hit(part: int, dmg: float) -> void:
	if part < 0 or part >= cond.size() or dmg <= 0.0:
		return
	cond[part] = clampf(cond[part] - dmg / PART_HP[part], 0.0, 1.0)

# Урон по близости: выбирает ближайший узел к точке взрыва (в осях корпуса).
# Возвращает true, если хоть один узел задет.
func hit_near(local_p: Vector3, radius: float, dmg: float) -> bool:
	var any := false
	for p in cond.size():
		var d := local_p.distance_to(PART_POS[p])
		if d < radius:
			hit(p, dmg * (1.0 - d / radius))
			any = true
	return any

# Доля располагаемой мощности двигателей 0..1. Резерв мощности ТВД: повреждение
# снижает тягу вдвое слабее живучести (50% узла = ~75% тяги, целые = 100%).
# Единственный оставшийся двигатель выдаёт чуть меньше номинала, аварийная
# форсировка почти компенсирует; оба разрушены — тяги нет.
func thrust_factor() -> float:
	var l := cond[Part.ENGINE_L]
	var r := cond[Part.ENGINE_R]
	if l <= 0.0 and r <= 0.0:
		return 0.0
	var c: float = 0.5 + (l + r) * 0.25
	if (l <= 0.0) != (r <= 0.0):
		c *= 0.85 * ENGINE_SURGE
	return minf(c, 1.0)

func rotor_factor() -> float:
	return cond[Part.ROTOR]

func tail_factor() -> float:
	return cond[Part.TAIL]

# Скорость привода турели 0..1 (замедление при повреждении).
func turret_factor() -> float:
	return cond[Part.TURRET]

func turret_jammed() -> bool:
	return cond[Part.TURRET] <= JAM_THRESHOLD

func intact() -> bool:
	for c in cond:
		if c < 1.0:
			return false
	return true

# Перечень разрушенных узлов текстом (для плашки «ОТКАЗ»).
func failed_text() -> String:
	var names: Array[String] = []
	for p in cond.size():
		if cond[p] <= JAM_THRESHOLD:
			var n: String = PART_NAMES[p]
			names.append(n + " ЗАКЛИНИЛО" if p == Part.TURRET else n + " ОТКАЗ")
	return " · ".join(PackedStringArray(names))

# --- сеть: состояние в снапшоте (5 живучестей) ---

func snapshot() -> Array:
	var a := []
	for c in cond:
		a.append(c)
	return a

func apply_snapshot(a) -> void:
	for i in mini(a.size(), cond.size()):
		cond[i] = clampf(float(a[i]), 0.0, 1.0)
