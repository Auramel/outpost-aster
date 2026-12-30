class_name AsterTerminalPreview
extends Control

const PIXELS := Vector2i(640, 320)
const Page = AsterTuningPanel.Page
const BORDER := Color("#343639")
const FILL := Color("#121415")
const CARD := Color("#191b1d")

var _outpost: AsterOutpost
var _page: int

func setup(outpost: AsterOutpost, page: int) -> void:
	_outpost = outpost
	_page = page
	size = Vector2(PIXELS)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func refresh() -> void:
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(_outpost):
		return
	draw_rect(Rect2(Vector2.ZERO, size), FILL)
	draw_rect(Rect2(Vector2(2, 2), size - Vector2(4, 4)), BORDER, false, 2)
	_text(Vector2(16, 35), AsterOutpost.TERMINAL_TITLES[_page].to_upper(), 30, AsterUI.INK, &"UIHeading")
	match _page:
		Page.ARMORY:
			_tabs(AsterTurretTuning.Products.TURRETS.map(AsterTurretTuning.Products.code) + ["Боеприпасы", AsterTurretTuning.Products.code(&"repair")])
			_armory()
		Page.BASE:
			_tabs(AsterTuningPanel.BASE_TABS)
			_economy()
		Page.COMMANDER:
			_tabs(AsterCommandPanel.TABS)
			_status()

func _tabs(titles: Array) -> void:
	var face := AsterUI.font(&"UIHeading")
	var x := 16.0
	for index in range(titles.size()):
		var title: String = titles[index]
		var width := face.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x + 22.0
		var tab := Rect2(x, 48, width, 29)
		draw_rect(tab, CARD)
		draw_rect(tab, AsterUI.MUTED if index == 0 else BORDER, false, 1)
		_text(Vector2(x + 11, 69), title, 21, AsterUI.INK if index == 0 else AsterUI.MUTED)
		x += width + 5.0

func _armory() -> void:
	const FIRST := AsterTurretTuning.Type.THRESHER
	var tuning: AsterTurretTuning = _outpost.turret_tunings[FIRST]
	_text(Vector2(16, 106), AsterTuningPanel.ARMORY_TABS[FIRST], 25, AsterUI.INK, &"UIHeading")
	for path in range(AsterTuningPanel.TURRET_FIELDS.size()):
		var rect := _card(path, 116)
		var origin := rect.position + Vector2(11, 25)
		var rank := tuning.upgrade_level(path)
		var unit: String = AsterTuningPanel.TURRET_UNITS[path]
		var value := tuning.stat(path) * (100.0 if unit == "%" else 1.0)
		var current := "%s %s" % [AsterUI.amount(value), unit]
		_text(origin, AsterTuningPanel.TURRET_FIELDS[path], 23, AsterUI.INK, &"UIHeading")
		_text(origin + Vector2(0, 27), current, 22, AsterUI.INK, &"UIValue")
		_text(origin + Vector2(202, 27), "Ранг %d / %d" % [rank, tuning.level_cap(path)], 19, AsterUI.MUTED)
		var track := Rect2(rect.position + Vector2(11, 70), Vector2(rect.size.x - 22, 3))
		draw_rect(track, BORDER)
		track.size.x *= float(rank) / tuning.level_cap(path)
		if rank > 0:
			draw_rect(track, AsterUI.MUTED)

func _economy() -> void:
	var tuning := _outpost.economy_tuning
	var headings := ["Боевая экономика", "Премия за уничтожение"]
	for path in tuning.path_count():
		var rect := _card(path, 95)
		var origin := rect.position + Vector2(11, 25)
		var rank := tuning.upgrade_level(path)
		_text(origin, headings[path], 22, AsterUI.INK, &"UIHeading")
		_text(origin + Vector2(0, 29), "+%d%%" % tuning.income_bonus(path), 22, AsterUI.INK, &"UIValue")
		_text(origin + Vector2(160, 29), "Ранг %d / %d" % [rank, tuning.level_cap(path)], 19, AsterUI.MUTED)
		var track := Rect2(rect.position + Vector2(11, 69), Vector2(rect.size.x - 22, 4))
		draw_rect(track, BORDER)
		if rank > 0:
			track.size.x *= float(rank) / tuning.level_cap(path)
			draw_rect(track, AsterUI.MUTED)

func _status() -> void:
	var totals := [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	for wall in _outpost.walls:
		var index := 2 if wall.is_gate else 1 if wall.is_outwork else 0
		totals[index] += Vector2(wall.hp, wall.max_hp)
	totals[3] = Vector2(_outpost.core.hp, _outpost.core.max_hp)
	var headings := ["Основная стена", "Передовая стена", "Ворота", "Бункер"]
	for index in range(totals.size()):
		var rect := _card(index, 95)
		var total: Vector2 = totals[index]
		var health := total.x / maxf(total.y, 1.0)
		var ink := AsterUI.DANGER if health < .35 else AsterUI.WARNING if health < 1.0 else AsterUI.INK
		var origin := rect.position + Vector2(11, 25)
		_text(origin, headings[index], 23, AsterUI.INK, &"UIHeading")
		_text(origin + Vector2(0, 27), "%d / %d HP" % [ceili(total.x), ceili(total.y)], 21, ink, &"UIValue")
		var track := Rect2(rect.position + Vector2(11, 69), Vector2(rect.size.x - 22, 4))
		draw_rect(track, BORDER)
		track.size.x *= health
		draw_rect(track, ink)

func _card(index: int, top: float) -> Rect2:
	var rect := Rect2(16 + (index % 2) * 307, top + floori(index / 2.0) * 96, 301, 88)
	draw_rect(rect, CARD)
	draw_rect(rect, BORDER, false, 1)
	return rect

func _text(at: Vector2, words: String, points: int, ink: Color, weight := &"Label") -> void:
	draw_string(AsterUI.font(weight), at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, points, ink)
