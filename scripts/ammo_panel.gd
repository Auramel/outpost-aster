extends VBoxContainer

const Ammo := preload("res://scripts/personal_ammo.gd")
const Catalog := preload("res://scripts/weapon_tuning.gd")

var buttons: Array[Button] = []
var _game: Node

func setup(game: Node) -> void:
	_game = game
	add_theme_constant_override(&"separation", 10)
	for id in Catalog.Kind.KNIFE:
		var panel := PanelContainer.new()
		add_child(panel)
		panel.add_theme_stylebox_override(&"panel", AsterUI.box(AsterUI.CARD, AsterUI.FRAME, 14))
		var row := HBoxContainer.new()
		panel.add_child(row)
		row.add_theme_constant_override(&"separation", 24)
		var portrait := load("res://assets/ui/armory/%s.png" % Catalog.IDS[id]) as Texture2D
		AsterUI.picture(row, Vector2(206, 90), portrait).texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var weapon := _column(row)
		weapon.custom_minimum_size.x = 388
		AsterUI.label(weapon, Catalog.NAMES[id], 24, AsterUI.INK, &"UIHeading")
		AsterUI.label(weapon, Catalog.TITLES[id], 19, AsterUI.MUTED)
		row.add_child(VSeparator.new())
		var cartridge := _column(row)
		cartridge.size_flags_horizontal = SIZE_EXPAND_FILL
		AsterUI.label(cartridge, Ammo.NAMES[id], 23, AsterUI.INK, &"UIHeading")
		AsterUI.label(cartridge, Ammo.effect(id), 20, AsterUI.MUTED)
		var button := AsterUI.button(row, "", 50)
		button.custom_minimum_size.x = 236
		button.size_flags_vertical = SIZE_SHRINK_CENTER
		button.pressed.connect(_buy.bind(id))
		buttons.append(button)

func _column(parent: Control) -> VBoxContainer:
	var column := AsterUI.column(parent, 4)
	column.size_flags_vertical = SIZE_SHRINK_CENTER
	column.size_flags_horizontal = SIZE_FILL
	return column

func refresh() -> void:
	for id in buttons.size():
		var installed: bool = _game.player.weapons.has_ammo_upgrade(id)
		var button := buttons[id]
		button.text = "Установлено" if installed else "Купить  ·  %s" % AsterUI.count(Ammo.PRICE)
		button.disabled = installed or _game.combat_points < Ammo.PRICE
		button.tooltip_text = "Недостаточно средств" if button.disabled and not installed else ""
		if installed:
			button.add_theme_color_override(&"font_disabled_color", AsterUI.READY)

func _buy(id: int) -> void:
	if _game.purchase_personal_ammo(id):
		_game.hud._tuning.refresh()
