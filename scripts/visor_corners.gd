extends RefCounted

class Balance extends MarginContainer:
	const BRAND := preload("res://assets/brand/outpost-aster.svg")
	var amount: Label
	var _unit: Label
	var _logo: TextureRect
	var _line := HBoxContainer.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_line)
		# Only the emblem to the left of the wordmark, from the original 784 × 187 viewBox.
		var badge := AtlasTexture.new()
		badge.atlas = BRAND
		badge.region = Rect2(0,0,BRAND.get_width() * 174. / 784.,BRAND.get_height())
		_logo = AsterUI.picture(_line,Vector2.ZERO,badge)
		_unit = AsterUI.label(_line,"Очки",18,AsterUI.WARNING,&"UIHeading")
		amount = AsterUI.label(_line,"0",28,AsterUI.INK,&"UIValue")
		amount.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_unit.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		minimum_size_changed.connect(reset_size)

	func fit(factor: float) -> void:
		custom_minimum_size.y = roundf(52 * factor)
		_logo.custom_minimum_size = Vector2.ONE * roundf(33 * factor)
		_line.add_theme_constant_override(&"separation",roundi(12 * factor))
		add_theme_constant_override(&"margin_left",roundi(14 * factor))
		add_theme_constant_override(&"margin_right",roundi(22 * factor))
		amount.add_theme_font_size_override(&"font_size",roundi(28 * factor))
		_unit.add_theme_font_size_override(&"font_size",roundi(18 * factor))
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var cut := roundf(h * .24)
		var ink := Color("#0c1116ec")
		var edge := Color("#10171cd6")
		draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(w,0),Vector2(w,h-cut),
			Vector2(w-cut,h),Vector2(0,h)]),PackedColorArray([ink,edge,edge,edge,ink]))
		draw_rect(Rect2(0,0,roundf(h * .06),h),AsterUI.WARNING)
		draw_rect(Rect2(0,h-1,w-cut,1),Color("#e8f4ff4d"))
		draw_line(Vector2(w-cut,h-1),Vector2(w,h-cut),Color("#e8f4ff4d"),1.,true)

class KillRow extends MarginContainer:
	var left := 0.
	var personal := false
	var text: String:
		get: return "%s → %s" % [_killer,_victim]
	var _killer := ""
	var _victim := ""
	var _source: Label
	var _arrow: Label
	var _target: Label
	var _line := HBoxContainer.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_SHRINK_END
		_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_line)
		_source = AsterUI.label(_line,"",17,Color("#cbd3da"),&"UIHeading")
		_arrow = AsterUI.label(_line,"→",18,Color("#a3b6c4"),&"UIHeading")
		_target = AsterUI.label(_line,"",17,AsterUI.INK,&"UIHeading")
		for label: Label in [_source,_arrow,_target]:
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	func fit(factor: float, target_width: float) -> void:
		custom_minimum_size.y = roundf(31 * factor)
		_line.add_theme_constant_override(&"separation",roundi(10 * factor))
		add_theme_constant_override(&"margin_left",roundi(25 * factor))
		add_theme_constant_override(&"margin_right",roundi(14 * factor))
		_source.add_theme_font_size_override(&"font_size",roundi(17 * factor))
		_arrow.add_theme_font_size_override(&"font_size",roundi(18 * factor))
		_target.add_theme_font_size_override(&"font_size",roundi(17 * factor))
		_target.custom_minimum_size.x = target_width

	func show_kill(killer: String, victim: String, own: bool, duration: float) -> void:
		_killer = killer
		_victim = victim
		if personal != own:
			personal = own
			_source.add_theme_color_override(&"font_color",AsterUI.WARNING if own else Color("#cbd3da"))
			_arrow.add_theme_color_override(&"font_color",AsterUI.WARNING if own else Color("#a3b6c4"))
			queue_redraw()
		left = duration

	func publish() -> void:
		_source.text = _killer
		_target.text = _victim
		modulate.a = 1.
		show()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var cut := roundf(h * .36)
		var shade := Color("#201b15e6") if personal else Color("#0c1116de")
		var inner := Color("#2d2014c2") if personal else Color("#10171cb0")
		draw_polygon(PackedVector2Array([Vector2.ZERO,Vector2(w,0),Vector2(w,h),
			Vector2(cut,h),Vector2(0,h-cut)]),PackedColorArray([inner,shade,shade,inner,inner]))
		var rail := roundf(h * .1)
		draw_rect(Rect2(w-rail,0,rail,h),AsterUI.WARNING if personal else Color("#a8b8c5cc"))
		if personal:
			draw_rect(Rect2(w-2. * rail-2.,0,rail,h),Color(AsterUI.WARNING,.50))
