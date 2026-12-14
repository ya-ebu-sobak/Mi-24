extends OptionButton

# Готовые сочетания обычных ползунков. В сохранение попадают только их значения.
const OPTIONS := [
	["Равный старт", {}],
	["Сильная экономика", {"eco": 1}],
	["Больше территории", {"terr": 1}],
	["Малая территория", {"eco": 2, "terr": -2}],
	["Большой резерв", {"eco": -1, "army": 2}],
	["Трудный старт", {"eco": -1, "army": -1, "terr": -1}],
]

var _sliders: Dictionary
var _applying := false

func _init(sliders: Dictionary) -> void:
	name = "CampaignProfile"
	allow_reselect = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tooltip_text = "Ползунки усиления — меняют стартовый мир, а не формулы:"
	_sliders = sliders
	for option in OPTIONS:
		add_item(option[0])
	add_item("Своё")
	item_selected.connect(_choose)
	for slider: HSlider in sliders.values():
		slider.value_changed.connect(_custom)

func _choose(index: int) -> void:
	if index == OPTIONS.size():
		_sliders.eco.grab_focus()
		return
	_applying = true
	var values: Dictionary = OPTIONS[index][1]
	for key in _sliders:
		_sliders[key].value = values.get(key, 0)
	_applying = false

func _custom(_value: float) -> void:
	if not _applying:
		select(OPTIONS.size())
