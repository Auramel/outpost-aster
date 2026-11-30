class_name AsterTerminalIcons
extends RefCounted

enum Glyph {
	BOLT, DAMAGE, TARGET, AMMO, RECOIL, FLAME, PIERCE, FRAGMENT,
	CLUSTER, CRATE, SPEED, RELOAD, COINS, DELIVERY, AUTOMATION, REPAIR,
	BUILD, HEALTH, SHIELD, CLOCK, INTERACTION, BARRAGE, UPGRADE, CLOSE,
	PLUS, WALL, CART, PRIORITY, SIGNAL, FORTIFY, AIM, MAGAZINE,
}

const TURRETS := [
	preload("res://assets/art/turrets/turret_1.png"),
	preload("res://assets/art/turrets/turret_2.png"),
	preload("res://assets/art/turrets/turret_3.png"),
	preload("res://assets/art/turrets/turret_4.png"),
	preload("res://assets/art/turrets/turret_5.png"),
]
const RIFLE := preload("res://assets/art/terminal/rifle.png")
const REPAIR_TOOL := preload("res://assets/art/terminal/repair.png")
const OPERATOR := preload("res://assets/art/terminal/operator.png")
const DRONE := preload("res://assets/art/terminal/drone.png")
const ROBOT := preload("res://assets/art/terminal/robot.png")
const DEPOT := preload("res://assets/art/terminal/depot.png")
const WAREHOUSE := preload("res://assets/art/terminal/warehouse.png")
const CRATE := preload("res://assets/art/terminal/crate.png")
const FORTIFICATIONS := [
	preload("res://assets/art/terminal/wall.png"),
	preload("res://assets/art/terminal/gate.png"),
	preload("res://assets/art/terminal/bunker_gate.png"),
]
const GLYPHS := preload("res://assets/art/terminal/glyphs.svg")
const GLYPH_SIZE := 32
const GLYPH_COLUMNS := 8

static var _glyphs: Dictionary[int, AtlasTexture] = {}

static func glyph(kind: int) -> Texture2D:
	if not _glyphs.has(kind):
		var icon := AtlasTexture.new()
		icon.atlas = GLYPHS
		var row := floori(float(kind) / GLYPH_COLUMNS)
		icon.region = Rect2((kind % GLYPH_COLUMNS) * GLYPH_SIZE, row * GLYPH_SIZE, GLYPH_SIZE, GLYPH_SIZE)
		icon.filter_clip = true
		_glyphs[kind] = icon
	return _glyphs[kind]

static func button(control: Button, icon: Texture2D, width := 25) -> void:
	control.icon = icon
	control.add_theme_constant_override(&"icon_max_width", width)

class Choices extends HBoxContainer:
	signal item_selected(index: int)

	var selected := -1
	var _buttons: Array[Button] = []

	func add_choice(appearance: Control, title: String, icon: Texture2D) -> void:
		var choice: Button = appearance._button(self, title)
		choice.toggle_mode = true
		choice.custom_minimum_size.y = 42.0
		choice.add_theme_font_size_override(&"font_size", 17)
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		AsterTerminalIcons.button(choice, icon, 30)
		choice.pressed.connect(_choose.bind(_buttons.size()))
		_buttons.append(choice)
		if selected < 0:
			select(0)

	func select(index: int) -> void:
		if index < 0 or index >= _buttons.size():
			return
		selected = index
		for item in range(_buttons.size()):
			_buttons[item].set_pressed_no_signal(item == selected)

	func _choose(index: int) -> void:
		select(index)
		item_selected.emit(index)

static func image(parent: Control, icon: Texture2D, size: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture = icon
	picture.custom_minimum_size = size
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(picture)
	return picture
