extends RefCounted

# Названия остановок условные, номера соответствуют узлам дорожной сети.
const Route = preload("res://courier/route.gd")
const Vehicle = preload("res://courier/vehicle.gd")
const STOPS := [
	"Липки", "Берёзки", "Мельница", "Дубки", "Заречье", "Роща", "Сады", "Выселки",
	"Ключи", "Озёрный", "Каменка", "Вишнёвый", "Майский", "Парковый", "Залесье",
	"Холмы", "Поляна", "Рассвет", "Луговая", "Верхний", "Еловый", "Восточный",
	"Сосны", "Светлый", "Ручей", "Обрыв", "Устье",
]
const MODELS := ["Автобус", "Фургон", "Техпомощь"]
const CRUISE := [54, 72, 60]  # км/ч
const GRADE := [6, 8, 10]  # %
var kind := Vehicle.Kind.SHUTTLE
var start := 4
var end := 3
var closed := PackedInt32Array()
var route := Route.new()

func plan() -> bool:
	var options := {
		"cruise": CRUISE[kind] / 3.6,
		"wheelbase": Vehicle.WHEELBASE[kind],
		"max_grade": GRADE[kind] / 100.0,
	}
	return route.plan(start, end, closed, options)

func copy_options(previous) -> void:
	kind = previous.kind
	start = previous.start
	end = previous.end
	closed = previous.closed.duplicate()

func toggle(edge: int) -> void:
	var index := closed.find(edge)
	if index < 0:
		closed.append(edge)
	else:
		closed.remove_at(index)

func title() -> String:
	return tr(STOPS[start]) + "  →  " + tr(STOPS[end])

func distance_text(meters: float) -> String:
	var text := tr("%.1f км") % (meters * 0.001)
	return text.replace(".", ",") if TranslationServer.get_locale().begins_with("ru") else text

func steep(edge: int) -> bool:
	return route.road_grade(edge) > GRADE[kind] / 100.0
