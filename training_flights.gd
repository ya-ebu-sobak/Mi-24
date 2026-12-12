extends Label

# Условные гражданские аэродромы. Читаем только часы кампании, без записи в сейв.
const FIELDS := ["Берег", "Лесной", "Озёрный"]
const PILOTS := ["Анна", "Борис"]
const ROUTES := [[0, 1, 2], [2, 1, 0]]
const FLIGHT := 600
const STOP := 300
const PERIOD := FLIGHT + STOP
var _second := -1
var _locale := ""

func _init() -> void:
	add_theme_font_size_override("font_size", 14)
	mouse_filter = Control.MOUSE_FILTER_PASS

func update_clock(seconds: float) -> void:
	# Как у часов кампании, допускаем погрешность в одну микросекунду.
	var now := maxi(0, floori(seconds + 0.000001))
	var locale := TranslationServer.get_locale()
	if now == _second and locale == _locale:
		return
	_second = now
	_locale = locale
	var info := PackedStringArray([tr("Учебные рейсы")])
	var totals := PackedStringArray()
	for i in PILOTS.size():
		# После посадки показываем стоянку на новом аэродроме.
		var elapsed := now - (i + 1) * STOP
		var completed := maxi(0, (elapsed + STOP) / PERIOD)
		var flown := elapsed - completed * PERIOD
		var route: Array = ROUTES[i]
		var pilot := tr(PILOTS[i])
		var field := tr(FIELDS[route[completed % route.size()]])
		if flown >= 0:
			var dest := tr(FIELDS[route[(completed + 1) % route.size()]])
			info.append("%s → %s %d%%" % [pilot, dest, flown * 100 / FLIGHT])
		else:
			info.append("%s · %s" % [pilot, field])
		var minutes := (completed * FLIGHT + maxi(0, flown)) / 60
		totals.append(tr("%s · посадок %d · налёт %d мин") % [pilot, completed, minutes])
	text = "    |    ".join(info)
	tooltip_text = "\n".join(totals)
