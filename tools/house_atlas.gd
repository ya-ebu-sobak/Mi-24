extends SceneTree

# Разовая сборка. На старте игра загружает готовый атлас из репозитория.
# godot --headless -s res://tools/house_atlas.gd
const PATH := "res://assets/scenery/facade.png"
const WOOD := ["315c56", "46637a", "874e39", "6d704a"]
const FRAME := ["efeada", "e4e0cf", "614637", "e8e2d4"]
const WALL := Color("e9e6da")

var rng := RandomNumberGenerator.new()
var sheet := Image.create_empty(1024, 512, false, Image.FORMAT_RGB8)
var cell := Vector2i.ZERO

func _initialize() -> void:
	rng.seed = 20589
	# Слева по три окна и одному входу на каждый вид отделки.
	for style in 4:
		for variant in 4:
			cell = Vector2i(style, variant) * 128
			box(0, 0, 128, 128, WALL)
			if variant < 3:
				window(style, variant)
			else:
				door(style)
	cell = Vector2i(512, 0)
	roof()
	for i in 2:
		cell = Vector2i(512 + 128 * i, 384)
		masonry(i == 1)
	cell = Vector2i(768, 384)
	box(0, 0, 256, 128, WALL)
	mottle()
	tiles()
	var result := sheet.save_png(PATH)
	if result != OK:
		push_error("Не удалось сохранить атлас фасадов. " + error_string(result))
		quit(1)
		return
	print("HOUSES_OK")
	quit()

func box(x: int, y: int, w: int, h: int, color: Color) -> void:
	sheet.fill_rect(Rect2i(cell + Vector2i(x, y), Vector2i(w, h)), color)

func raised(x: int, y: int, w: int, h: int, c: Color) -> void:
	box(x, y, w, h, c * 0.64)
	box(x, y, w - 1, h - 1, c * 1.16)
	box(x + 1, y + 1, w - 2, h - 2, c)

func shadow(x: int, y: int, w: int, h: int, strength: float) -> void:
	for i in range(6, 0, -1):
		var m := 1.0 - strength * (1.0 - i * 0.14)
		box(x - i + 2, y - i + 3, w + 2 * i, h + 2 * i, WALL * m)

func shutter(x: int, y: int, w: int, h: int, c: Color) -> void:
	raised(x, y, w, h, c)
	for v in range(y + 4, y + h - 3, 3):
		box(x + 3, v, w - 6, 2, c * 1.18)
		box(x + 3, v + 1, w - 6, 1, c * 0.67)
	box(x, y + h / 2, w, 3, c)
	for v in [y + 4, y + h - 7]:
		box(x + 1, v, w - 2, 2, Color("37403e"))
		box(x + 3, v, 1, 1, Color("999788"))

func pane(x: int, y: int, w: int, h: int, variant: int) -> void:
	var light := rng.randf_range(0.72, 1.09)
	var curtain := rng.randi_range(0, 5) if variant != 1 else rng.randi_range(7, 13)
	var blind := int(h * rng.randf_range(0.4, 0.82)) if variant == 2 else 0
	for j in h:
		var t := float(j) / h
		var reflection := Color("91aabc").lerp(Color("2c3942"), minf(1, t * 1.3))
		if j < blind:
			reflection = Color("c1b6a6") if j % 3 else Color("8c8679")
		for i in w:
			var c := reflection
			var d := mini(i, w - 1 - i)
			if j >= blind and d < curtain * (0.86 + 0.20 * cos(4 * t)):
				c = c.lerp(Color("d7c8b5"), 0.42 + 0.18 * sin(d * 2.0))
			if j >= blind and j > h * 0.65 + sin(0.53 * i) * 1.8 + cos(0.85 * i):
				c *= 0.84
			var depth := minf(1.0, 0.54 + minf(j, i * 2) * 0.108)
			sheet.set_pixelv(cell + Vector2i(x + i, y + j), c * (light * depth))

func window(style: int, variant: int) -> void:
	var frame := Color(FRAME[style])
	var wood := Color(WOOD[style])
	shadow(35, 25, 58, 76, 0.54)
	if style != 1:
		for x in [12, 96]:
			shadow(x, 30, 20, 63, 0.59)
			shutter(x, 30, 20, 63, wood)
	raised(35, 24, 58, 74, Color("f6f2e8"))
	box(38, 28, 52, 68, Color("96897a"))
	box(39, 30, 51, 65, Color("443f3a"))
	raised(42, 32, 47, 62, frame)
	for x in [45, 67]:
		pane(x, 35, 19, 12, 0)
		pane(x, 50, 19, 41, variant)
	box(38, 27, 52, 2, Color("766859"))
	for i in 6:
		box(31 + i, 98 + i, 66 - 2 * i, 1, Color("877865").lerp(Color("decfb8"), i / 6.0))
	raised(31, 95, 66, 4, Color("ebe4d9"))
	raised(33, 23, 62, 4, Color("faf7f1"))
	if variant == 1 and style != 1:
		for i in 72:
			var x := rng.randi_range(47, 83)
			var y := rng.randi_range(83, 94)
			var c := Color("466234") * rng.randf_range(0.7, 1.5)
			box(x, y, 3, 3, Color("db765e") if i % 6 == 0 else c)
		raised(45, 93, 44, 7, Color("9c5d42"))
		raised(43, 92, 48, 3, Color("c5815e"))

func door(style: int) -> void:
	var c := Color(WOOD[style])
	shadow(33, 18, 62, 98, 0.52)
	raised(32, 19, 64, 103, Color("e3dbcc"))
	box(35, 23, 58, 98, Color("776958"))
	box(37, 27, 56, 95, Color("3d3530"))
	raised(39, 29, 53, 92, c)
	for x in [42, 67]:
		pane(x, 32, 22, 13, 1)
		raised(x, 49, 22, 65, c)
		pane(x + 3, 52, 16, 27, 1)
		raised(x + 3, 84, 16, 23, c * 0.81)
		raised(x + 5, 86, 12, 19, c * 1.08)
	box(58, 81, 4, 6, Color("362d27"))
	box(54, 82, 8, 2, Color("d9b56d"))
	raised(26, 17, 76, 6, Color("beb19e"))
	raised(28, 115, 72, 11, Color("beb9aa"))
	raised(25, 120, 78, 6, Color("aca493"))
	raised(98, 66, 9, 13, Color("7e7a71"))
	box(100, 68, 5, 4, Color("343b40"))
	raised(15, 42, 11, 14, Color("423932"))
	box(17, 46, 7, 7, Color("e7cc97"))

func masonry(opening: bool) -> void:
	box(0, 0, 128, 128, Color("77716a"))
	for row in 8:
		for col in 5:
			var a := col * 32 - 16 * (row % 2)
			var x := maxi(a, 0)
			var w := mini(a + 32, 128) - x
			if w > 0:
				box(x, row * 16, w - 1, 15, Color("9b978f") * rng.randf_range(0.94, 1.04))
				box(x, row * 16, w - 1, 1, Color("aaa79e"))
	if opening:
		raised(30, 32, 68, 49, Color("adaca3"))
		box(33, 35, 62, 43, Color("423e3a"))
		raised(36, 39, 58, 36, Color("76776f"))
		for x in [39, 66]:
			pane(x, 42, 24, 30, 0)
		raised(27, 78, 74, 5, Color("c6c6bb"))

func roof() -> void:
	box(0, 0, 512, 384, Color("beb9ac"))
	raised(4, 4, 504, 376, Color("b6b4ae"))
	for i in 15:
		box(11 + i, 11 + i, 490 - i * 2, 362 - i * 2, Color("484848").lerp(Color("8d8b84"), i / 15.0))
	for i in 16:
		var x := 24 + i * 29
		box(x, 24, 29, 336, Color("9a9b98") * rng.randf_range(0.97, 1.035))
		box(x, 24, 2, 336, Color("676866"))
		box(x + 2, 24, 1, 336, Color("bbbbb5"))
		for j in 3:
			box(x + 3, 60 + j * 112 + (i % 2) * 41, 26, 1, Color("767976"))
	for i in 3:
		var x := 82 + i * 69
		shadow_roof(x, 82, 47, 57)
		raised(x, 82, 47, 57, Color("c3c3b7"))
		for j in 12:
			box(x + 5, 87 + j * 4, 37, 3, Color("525956"))
	for i in 2:
		var y := 235 + 46 * i
		shadow_roof(394, y, 29, 30)
		raised(394, y, 29, 30, Color("d1c6b6"))
		raised(398, y + 4, 21, 22, Color("837b6b"))
		box(401, y + 7, 15, 16, Color("43413d"))

func shadow_roof(x: int, y: int, w: int, h: int) -> void:
	for i in range(12, 0, -1):
		box(x + i, y + i, w, h, Color("5c5d59"))

func mottle() -> void:
	var grain := FastNoiseLite.new()
	grain.seed = 1738
	grain.frequency = 0.044
	grain.fractal_octaves = 4
	for j in sheet.get_height():
		for i in sheet.get_width():
			var grain_value := grain.get_noise_2d(i, j)
			if i < 512 or (j >= 384 and i >= 768):
				# Штукатурка у кромки совпадает с соседними ячейками.
				var x := mini(i % 128, 127 - i % 128)
				var y := mini(j % 128, 127 - j % 128)
				var blend := smoothstep(2.5, 11.0, mini(x, y))
				grain_value = lerpf(grain.get_noise_2d(x, y), grain_value, blend)
			var m := 1.0 + 0.083 * grain_value + rng.randf_range(-0.034, 0.034)
			sheet.set_pixel(i, j, sheet.get_pixel(i, j) * m)

func tiles() -> void:
	# В последней ячейке восемь рядов черепицы. Защитная рамка
	# повторяет края рисунка, чтобы на скатах не проступала сетка.
	var tile := Image.create_empty(112, 112, false, Image.FORMAT_RGB8)
	for row in 8:
		for col in 8:
			var clay := Color("9c513b").lerp(Color("c77d57"), rng.randf_range(0.07, 0.94))
			for i in 14:
				# Край полукруглой плитки нависает над нижним рядом.
				var shift := 1.65 * smoothstep(0, 5.0, absf(i - 5.0))
				for j in 14:
					var x := (i - 5.0) / (5.0 - j * 0.08)
					var arch := maxf(0, 1.0 - x * x)
					var cut := absf(j - 1.0 - shift)
					var lip := 0.62 + 0.38 * smoothstep(0.0, 1.3, cut)
					var shade := 0.88 + arch * (0.26 - x * 0.29) + (j - 7.0) * 0.008
					if i == 10:
						shade *= 0.8
					var v := shade * lip * rng.randf_range(0.94, 1.06)
					tile.set_pixel(col * 14 + i, row * 14 + j, clay * v)
	for j in 128:
		for i in 128:
			sheet.set_pixel(896 + i, 384 + j, tile.get_pixel((i + 104) % 112, (j + 104) % 112))
