extends SceneTree

# Собственный атлас обивки для галереи. Выполняется один раз при подготовке
# рисунка. В игре читаем готовую текстуру со сглаженными копиями.
var sheet := Image.create_empty(512, 512, false, Image.FORMAT_RGB8)
var random := RandomNumberGenerator.new()
var grain := FastNoiseLite.new()

func _initialize() -> void:
	random.seed = 5624
	grain.seed = 918
	grain.frequency = 0.046
	sheet.fill(Color.WHITE)
	_pad(0, 384, 5)
	_pad(384, 128, 3)
	_webbing()
	_lining()
	var result := sheet.save_png("res://showroom/weave.png")
	if result != OK:
		quit(1)
		return
	print("WEAVE_OK")
	quit()

func _thread(x: int, y: int, amount: float) -> void:
	var v := clampf(amount + 0.044 * grain.get_noise_2d(x, y) + random.randf_range(-0.038, 0.038), 0.04, 1.0)
	sheet.set_pixel(x, y, Color(v, v, v))

func _pad(row: int, height: int, stripes: int) -> void:
	for y in height:
		for x in 320:
			var ax := mini(x, 319 - x)
			var ay := mini(y, height - 1 - y)
			var edge := mini(ax, ay)
			var stitch := x if ay < ax else y
			var fold := float(320 - 52) / stripes
			var phase := fposmod(x - 26, fold)
			var rib := minf(phase, fold - phase)
			var v := 0.91
			if edge < 8:
				v = 0.37 + 0.28 * sin(edge * 0.42)
			elif edge < 23:
				v = 0.67 + 0.17 * sin((edge - 8) * 0.21)
				if edge in [11, 12, 18] and stitch % 7 < 5:
					v = 0.98
			elif edge < 26:
				v = 0.44
			else:
				v -= 0.235 * exp(-0.017 * rib * rib) + 0.085 * exp(-0.02 * (edge - 26))
				v += (0.055 if (x + y / 2) % 3 else -0.105) * sin(y * 1.57)
				if rib < 2.0 and y % 6 < 4:
					v = 0.54
				if stripes > 3 and (y in [136, 137, 240, 241]):
					v *= 0.66
			_thread(x, row + y, v)

func _webbing() -> void:
	for y in 384:
		for x in 64:
			var edge := mini(x, 63 - x)
			var v := 0.82 if (x + y / 2) % 4 else 0.71
			if edge < 7:
				v = 0.38 + edge * 0.05
			elif edge in [10, 11, 16] or (y % 122 in [23, 28] and x % 5 < 4):
				v = 1.0 if y % 7 < 5 else 0.47
			_thread(320 + x, y, v)

func _lining() -> void:
	for y in 384:
		for x in 128:
			var edge := mini(x, 127 - x)
			var v := 0.69 + 0.1 * sin(x * 0.025)
			if edge < 14:
				v = 0.35 + 0.56 * smoothstep(0.0, 11.0, edge)
			elif edge < 22:
				v = 0.37
			elif y % 96 in [1, 2, 3]:
				v = 0.32
			elif y % 96 in [4, 5]:
				v = 0.93
			var d := Vector2(edge - 32, y % 48 - 24).length()
			if d < 5.5:
				v = 0.27 if d > 4 or d < 1 else 0.94
			_thread(384 + x, y, v)
