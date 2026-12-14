extends ConfirmationDialog

# Незавершённый вылет и изменения на карте остаются в памяти, пока игрок
# не выберет, что с ними делать. За один раз держим только одно действие.
var _game
var _next := Callable()
var _campaign
var _discard: Button
var _reload := false
var _mouse := Input.MOUSE_MODE_VISIBLE
var _process_before := false
var _physics_before := false
var _owns_quit := false
var _shade := ColorRect.new()

func bind(game) -> void:
	_game = game
	theme = game.menu._navigation.dialog_theme()
	get_label().horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shade.color = Color(0.01, 0.04, 0.05, 0.58)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.hide()
	game.view.hud.add_child(_shade)
	transparent_bg = true
	title = "Кампания не сохранена"
	cancel_button_text = "Отмена"
	dialog_hide_on_ok = false
	_discard = add_button("Не сохранять", true)
	_discard.pressed.connect(_continue)
	confirmed.connect(_confirm)
	# Godot прячет окно позже. Enter в том же кадре после Esc уже не действует.
	canceled.connect(func(): _next = Callable())
	visibility_changed.connect(_restore)
	# Только корневая игра перехватывает крестик окна. Встроенные сцены
	# не меняют поведение приложения, в котором они запущены.
	var tree := get_tree()
	if game.get_parent() == tree.root and tree.auto_accept_quit:
		_owns_quit = true
		tree.auto_accept_quit = false
		tree.root.close_requested.connect(request_quit)

func _exit_tree() -> void:
	if _owns_quit:
		get_tree().root.close_requested.disconnect(request_quit)
		get_tree().auto_accept_quit = true

func request_quit() -> void:
	_offer(get_tree().quit, "Сохранить кампанию перед выходом?", "Сохранить и выйти", true)

func change_mode(mode: int, hard: bool, slot: String) -> void:
	var action: Callable = _game._on_mode_selected.bind(mode, hard, slot)
	if mode == _game.menu.Mode.CAMPAIGN_LOAD:
		if _game.campaign != null and slot == _game.campaign.save_name():
			_offer(action, "Загрузить с диска? Изменения после последней записи будут потеряны.", "Загрузить с диска", false, true)
		else:
			_offer(action, "Сохранить текущую кампанию перед загрузкой другой?", "Сохранить и загрузить", true)
	else:
		_offer(action, "Сохранить кампанию перед отдельной игрой?", "Сохранить и продолжить", true)

func create(eco: int, army: int, terr: int, faction: String) -> void:
	_offer(_game._on_campaign_created.bind(eco, army, terr, faction),
		"Сохранить текущую кампанию перед созданием новой?", "Сохранить и создать", true)

func host(port: int, seat: int, hard: bool) -> void:
	_offer(_game._on_menu_host.bind(port, seat, hard),
		"Сохранить кампанию перед созданием совместной игры?", "Сохранить и создать")

func join(ip: String, port: int) -> void:
	_offer(_game._connect_to_host.bind(ip, port),
		"Сохранить кампанию перед подключением к другой игре?", "Сохранить и подключиться")

func _offer(action: Callable, question: String, accept: String, allow_discard := false, reload := false) -> void:
	if visible:
		return
	if _game.campaign == null or not _game.campaign.has_unsaved_changes():
		action.call()
		return
	_next = action
	_campaign = _game.campaign
	_reload = reload
	_discard.visible = allow_discard
	ok_button_text = accept
	dialog_text = question
	# При закрытии окна из полёта или ускоренного планирования время
	# не идёт за диалогом. Сеть и ввод самого окна продолжают работать.
	_process_before = _game.is_processing()
	_physics_before = _game.is_physics_processing()
	_game.set_process(false)
	_game.set_physics_process(false)
	_mouse = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_shade.show()
	reset_size()
	popup_centered()
	get_cancel_button().grab_focus()

func _confirm() -> void:
	if not visible or not _next.is_valid() or _game.campaign != _campaign:
		return
	if not _reload and not _game._save_before_leaving():
		dialog_text = "Не удалось сохранить. Попробуйте ещё раз."
		return
	_continue()

func _continue() -> void:
	if not visible or not _next.is_valid() or _game.campaign != _campaign:
		return
	var action := _next
	hide()
	action.call()

func _restore() -> void:
	if visible or _campaign == null:
		return
	_shade.hide()
	_next = Callable()
	_campaign = null
	_game.set_process(_process_before)
	_game.set_physics_process(_physics_before)
	Input.mouse_mode = _mouse
