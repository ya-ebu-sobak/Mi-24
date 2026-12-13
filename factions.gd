extends RefCounted
# В сохранении хранится только код стороны игрока. Номера сторон в игре не меняются.
const COAST := "coast"
const HIGHLANDS := "highlands"

static func normalize(id: Variant) -> String:
	return HIGHLANDS if id is String and id == HIGHLANDS else COAST

static func other(id: String) -> String:
	return COAST if id == HIGHLANDS else HIGHLANDS

static func name_key(id: String) -> String:
	return "Нагорье" if id == HIGHLANDS else "Побережье"
