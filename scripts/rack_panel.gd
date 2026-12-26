extends ColorRect

const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const P = Catalog.P

var game: Node
var funds: Label
var buttons: Array[Button] = []
var details: Array[Label] = []
var portraits: Array[Texture2D] = []
var _keys: Array[Label] = []
var _hint: Label
var _delay := 0.0

func setup(session: Node) -> void:
	game = session
	color = AsterUI.WASH
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.BACKGROUND, AsterUI.FRAME, 24))
	var body := AsterUI.column(panel, 15)
	var header := HBoxContainer.new()
	body.add_child(header)
	var heading := AsterUI.label(header, "Арсенал склада", 36, AsterUI.INK, &"UIHeading")
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	funds = AsterUI.label(header, "", 26, AsterUI.INK, &"UIValue")
	AsterUI.label(body, "Цена указана за одну смену оружия. %s выдаётся бесплатно. Запас и тип патронов сохраняются за каждым стволом." % Catalog.NAMES[Kind.RIFLE], 19, AsterUI.MUTED)
	var grid := GridContainer.new()
	body.add_child(grid)
	grid.columns = 4
	grid.add_theme_constant_override(&"h_separation", 13)
	grid.add_theme_constant_override(&"v_separation", 13)
	for id in Kind.size():
		_add_item(grid, id)
	var footer := HBoxContainer.new()
	body.add_child(footer)
	_hint = AsterUI.label(footer, "", 18, AsterUI.MUTED)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var close := AsterUI.button(footer, "Esc   Закрыть")
	close.custom_minimum_size.x = 168
	close.pressed.connect(game.set_tuning.bind(false))
	hide()

func _add_item(grid: GridContainer, id: int) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(335, 318)
	grid.add_child(panel)
	panel.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 15))
	var card := AsterUI.column(panel, 5)
	var header := HBoxContainer.new()
	card.add_child(header)
	var code := AsterUI.label(header, Catalog.NAMES[id], 25, AsterUI.INK, &"UIHeading")
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var slot := AsterUI.label(header, "", 18, AsterUI.MUTED, &"UIValue")
	_keys.append(slot)
	slot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var category := AsterUI.label(card, Catalog.TITLES[id], 19, AsterUI.MUTED)
	category.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var portrait := load("res://assets/ui/armory/%s.png" % Catalog.IDS[id]) as Texture2D
	portraits.append(portrait)
	var image := AsterUI.picture(card, Vector2(298, 114), portrait)
	image.size_flags_vertical = Control.SIZE_EXPAND_FILL
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	card.add_child(HSeparator.new())
	var info := AsterUI.label(card, "", 18)
	info.custom_minimum_size.y = 54
	info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	details.append(info)
	var button := AsterUI.button(card, "")
	button.pressed.connect(_choose.bind(id))
	buttons.append(button)

func show_menu() -> void:
	for id in _keys.size():
		var action := &"rifle"
		match id:
			Kind.KNIFE: action = &"knife"
			Kind.FRAG, Kind.PULSE: action = &"grenade"
		_keys[id].text = AsterSettings.binding_name(action)
	_hint.text = "%s  Достать гранату или сменить тип      %s  Бросить          ·          Тюнинг пяти стволов в боевом терминале" % [
		_keys[Kind.FRAG].text, AsterSettings.binding_name(&"fire")]
	show()
	refresh()

func _choose(id: int) -> void:
	game.purchase_weapon(id)
	if visible:
		refresh()

func _process(delta: float) -> void:
	if not visible:
		return
	_delay -= delta
	if _delay <= 0.0:
		_delay = .18
		if not game.player.interaction.can_reach(game.weapon_rack):
			game.set_tuning(false)
			return
		refresh()

func _readout(id: int) -> String:
	var player: AsterPlayer = game.player
	var tuning := player.weapons.tunings[id]
	var damage := AsterUI.amount(tuning.stat(P.DAMAGE))
	if id == Kind.SHOTGUN:
		damage += " × %d" % Catalog.PELLETS
	var stats := "Урон %s   ·   Пробитие %s" % [damage, AsterUI.amount(tuning.stat(P.PENETRATION))]
	if id >= Kind.FRAG:
		return stats + "\nРадиус %s м   ·   Взято %d/%d" % [AsterUI.amount(tuning.stat(Catalog.RADIUS)), player.weapons.grenades[id - Kind.FRAG], Catalog.GRENADE_LIMIT]
	if id == Kind.KNIFE:
		return stats + "\nДальность удара %s м" % AsterUI.amount(tuning.stat(P.RANGE))
	var count := player.weapons.available(id)
	var mag := mini(roundi(tuning.stat(P.MAGAZINE)), count)
	var reserve := mini(roundi(tuning.stat(P.RESERVE)), count - mag)
	if id == player.weapons.primary:
		mag = player.magazine
		reserve = player.reserve
	var load_label := "Заряжено" if id == Kind.LAUNCHER else "Магазин"
	return stats + "\n%s %d   ·   Резерв %d" % [load_label, mag, reserve]

func refresh() -> void:
	funds.text = "%s БО" % AsterUI.count(game.combat_points)
	for id in buttons.size():
		var button := buttons[id]
		var reason: String = game.player.weapons.unavailable(id)
		var price: int = Catalog.PRICES[id]
		var action := "Купить" if id >= Kind.FRAG else "Сменить"
		button.text = "%s  ·  %s" % [action, "%d БО" % price if price else "Бесплатно"]
		button.disabled = not reason.is_empty()
		button.tooltip_text = reason
		if button.disabled and not reason.begins_with("Не хватает"):
			button.text = reason
		if id == game.player.weapons.primary or id == Kind.KNIFE:
			button.add_theme_color_override(&"font_disabled_color", AsterUI.READY)
		else:
			button.remove_theme_color_override(&"font_disabled_color")
		details[id].text = _readout(id)
