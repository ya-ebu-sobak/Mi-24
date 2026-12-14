extends RefCounted

# Справочник для обзора Балкан. Индекс один и тот же на обоих языках.
const Data = preload("res://balkans/data/places.gd")
const COUNT := Data.COUNT
const PRIMARY := Data.PRIMARY

# Как на карте, x — долгота к востоку, y — широта к северу, в градусах.
static func point(index: int) -> Vector2:
	return Data.ROWS[index][0]

# Меньший ранг означает, что подпись видна и на более мелкой карте.
static func rank(index: int) -> int:
	return Data.ROWS[index][1]

static func _english(language: String) -> bool:
	var locale := TranslationServer.get_locale() if language.is_empty() else language
	return locale.begins_with("en") or locale.begins_with("EN")

static func label(index: int, language := "") -> String:
	return Data.ROWS[index][3 if _english(language) else 2]

static func _key(text: String) -> String:
	var result := ""
	for c in text.replace("İ", "i").to_lower():
		var code := c.unicode_at(0)
		if code <= 32 or c in "’'.-‑–—" or (code >= 0x300 and code <= 0x36f):
			continue
		result += Data.FOLD.get(c, c)
	return result

# Ищем на обоих языках независимо от языка меню.
# Сначала точное совпадение, затем начало и остальные вхождения.
static func search(query: String, language := "") -> Array[int]:
	var order: Array = Data.EN if _english(language) else Data.RU
	var exact: Array[int] = []
	if query.strip_edges().is_empty():
		exact.assign(order)
		return exact
	var key := _key(query)
	if key.is_empty():
		return exact
	var prefix: Array[int] = []
	var partial: Array[int] = []
	for index: int in order:
		var row: Array = Data.ROWS[index]
		var score := 3
		for column in range(2, row.size()):
			var value: String = row[column]
			var where := value.findn(key)
			if where == 0:
				if key.length() == value.length():
					score = 0
					break
				score = 1
			elif where > 0 and score == 3:
				score = 2
		match score:
			0: exact.append(index)
			1: prefix.append(index)
			2: partial.append(index)
	exact.append_array(prefix)
	exact.append_array(partial)
	return exact

# Сравниваем дуги на сфере без пересчёта каждой в километры.
static func nearest(lonlat: Vector2, max_km := INF) -> int:
	if not lonlat.is_finite() or absf(lonlat.y) > 90.0 or is_nan(max_km) or max_km < 0.0:
		return -1
	var scale := cos(deg_to_rad(lonlat.y))
	var span := max_km / 6371.0
	var radius := sin(minf(PI * 0.5, span * 0.5))
	var best := radius * radius
	var found := -1
	for i in COUNT:
		var there: Vector2 = Data.ROWS[i][0]
		var latitude := deg_to_rad(there.y - lonlat.y)
		if absf(latitude) > span:
			continue
		var x := sin(deg_to_rad(there.x - lonlat.x) * 0.5)
		var y := sin(latitude * 0.5)
		var d := y * y + x * x * scale * cos(deg_to_rad(there.y))
		if d < best or (d == best and found < 0):
			best = d
			found = i
	return found
