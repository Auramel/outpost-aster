extends RefCounted

const Products := preload("res://scripts/products.gd")

const Config := preload("res://scripts/fleet_config.gd")
var _system: Node
var _start: Callable
var _cancel: Callable
var _selection := Vector2.INF
var _picking := false
var _status: Label
var _fuel: ProgressBar
var _message: Label
var _buy: Button
var _point: Button
var _reset: Button
var _stream: Button
var _contact: Label

func setup(system: Node, parent: VBoxContainer, start_pick: Callable, cancel_pick: Callable) -> void:
	_system = system
	_start = start_pick
	_cancel = cancel_pick
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 14))
	parent.add_child(card)
	var body := AsterUI.column(card, 10)
	AsterUI.label(body, Products.service(&"scout"), 25, AsterUI.INK, &"UIHeading")
	_status = AsterUI.label(body, "", 19, AsterUI.READY, &"UIValue")
	_fuel = ProgressBar.new()
	_fuel.custom_minimum_size.y = 6
	_fuel.show_percentage = false
	_fuel.max_value = Config.PATROL_TIME
	body.add_child(_fuel)
	_message = AsterUI.label(body, "", 18, AsterUI.MUTED)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_buy = AsterUI.button(body, "Купить   ·   %s" % AsterUI.count(Config.PRICE))
	_buy.pressed.connect(_system.purchase)
	_point = AsterUI.button(body, "Выбрать точку")
	_point.pressed.connect(_confirm)
	_reset = AsterUI.button(body, "Отмена")
	_reset.pressed.connect(_cancel)
	_stream = AsterUI.button(body, "Открыть камеру")
	_stream.pressed.connect(_system.open_scout)
	AsterUI.label(parent, "Сопровождение", 21, AsterUI.INK, &"UIHeading")
	_contact = AsterUI.label(parent, "", 18, AsterUI.MUTED)
	_contact.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _confirm() -> void:
	if not _picking:
		_start.call()
	elif _system.assign(_selection):
		_cancel.call()

func refresh(selection: Vector2, picking: bool) -> void:
	if not _status or not is_instance_valid(_system.game):
		return
	_selection = selection
	_picking = picking
	var ship = _system.flight
	var acquired: bool = ship.acquired
	_buy.visible = not acquired
	_buy.disabled = _system.game.combat_points < Config.PRICE
	_point.visible = acquired
	_reset.visible = acquired and picking
	_stream.visible = acquired
	_stream.disabled = not _system.online()
	_fuel.visible = acquired
	_fuel.value = ship.fuel
	var text := "Радиус %d м   ·   Полёт %s\nДозаправка %s   ·   Оптика ×%s–×%d" % [
		Config.PATROL_RADIUS, AsterUI.timer(Config.PATROL_TIME), AsterUI.timer(Config.REFUEL_TIME),
		AsterUI.amount(Config.MIN_ZOOM), Config.MAX_ZOOM]
	_status.text = ship.status()
	if not acquired:
		if _buy.disabled:
			_status.text = "Недостаточно средств"
	elif picking:
		if not selection.is_finite():
			text = "Укажите центр патруля в зелёной рамке на карте."
		elif not Config.AIRSPACE.has_point(selection):
			text = "За пределами патруля. Выберите точку над базой или долиной."
		else:
			text = "Центр патруля   X %.0f   ·   Z %.0f" % [selection.x, selection.y]
		_point.text = "Назначить точку"
		_point.disabled = not Config.AIRSPACE.has_point(selection)
	else:
		_status.text += "   ·   запас %s" % AsterUI.timer(ship.fuel)
		_point.disabled = false
		var goal: Vector2 = ship.destination
		_point.text = "Изменить точку" if goal.is_finite() else "Выбрать точку"
		if goal.is_finite():
			text = "Назначено   X %.0f   ·   Z %.0f\n" % [goal.x, goal.y]
			if ship.storm:
				text += "Камера недоступна до конца бури."
			elif _system.online():
				text += "Оптика и тепловизор доступны."
			else:
				text += "Камера включится на высоте патруля."
	_message.text = text
	var track = _system.contacts
	if track.last_position.is_finite():
		_contact.text = "%s\n%s" % [track.caption, track.description()]
	else:
		_contact.text = "Выберите жука в кадре. Пунктир показывает известный участок пути."
