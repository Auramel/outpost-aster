class_name AsterAudioAcceptanceView
extends CenterContainer

signal play_requested
signal replay_requested
signal stop_requested
signal series_requested
signal playback_changed

const UI = preload("res://scripts/audio_review_ui.gd")
const Review = preload("res://scripts/audio_review_catalog.gd")
const Profile = preload("res://scripts/audio_review_profile.gd")

var variant: OptionButton
var distance: OptionButton
var source: OptionButton
var repeat: CheckButton
var play: Button
var series: Button
var message: Label
var _category: Label
var _title: Label
var _description: Label
var _options: VBoxContainer

func _ready() -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_EXPAND_FILL
	var column := UI.vbox(self, 15)
	column.custom_minimum_size.x = 560.0
	_category = UI.add_label(column, "", 19, UI.AMBER)
	_title = UI.add_label(column, "", 45)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description = UI.add_label(column, "", 22, UI.MUTED)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.custom_minimum_size.y = 56
	_options = UI.vbox(column, 13)
	play = UI.add_button(_options, "▶   Воспроизвести", func() -> void: play_requested.emit())
	play.custom_minimum_size.y = 72.0
	play.add_theme_font_size_override(&"font_size", 25)
	play.add_theme_color_override(&"font_color", Color("#161b1f"))
	play.add_theme_color_override(&"font_hover_color", Color("#161b1f"))
	play.add_theme_color_override(&"font_pressed_color", Color("#161b1f"))
	play.add_theme_stylebox_override(&"normal", UI.box(UI.AMBER, UI.AMBER, 1, 13))
	play.add_theme_stylebox_override(&"hover", UI.box(Color("#ffd09d"), Color("#ffd09d"), 1, 13))
	play.add_theme_stylebox_override(&"pressed", UI.box(Color("#d89859"), UI.AMBER, 1, 13))
	var transport := UI.hbox(_options, 10)
	for button in [
		UI.add_button(transport, "Остановить", func() -> void: stop_requested.emit()),
		UI.add_button(transport, "Повторить", func() -> void: replay_requested.emit()),
	]:
		button.size_flags_horizontal = SIZE_EXPAND_FILL
	repeat = CheckButton.new()
	repeat.text = "Зациклить"
	transport.add_child(repeat)
	var row := UI.hbox(_options, 10)
	var variant_column := UI.vbox(row, 5)
	variant_column.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.add_label(variant_column, "Вариант", 17, UI.MUTED)
	variant = UI.add_options(variant_column)
	variant.item_selected.connect(_option_changed)
	var distance_column := UI.vbox(row, 5)
	distance_column.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.add_label(distance_column, "Расстояние", 17, UI.MUTED)
	distance = UI.add_options(distance_column)
	for title in Profile.DISTANCES:
		distance.add_item(title)
	distance.item_selected.connect(_option_changed)
	var render_column := UI.vbox(row, 5)
	render_column.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.add_label(render_column, "Звучание", 17, UI.MUTED)
	source = UI.add_options(render_column)
	source.add_item("Как в игре")
	source.add_item("Исходный звук")
	source.item_selected.connect(_option_changed)
	series = UI.add_button(_options, "Прослушать все варианты по порядку", func() -> void: series_requested.emit())
	message = UI.add_label(_options, "", 17, UI.CYAN)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.y = 23.0

func set_entry(entry: Review.Entry) -> void:
	_options.visible = entry != null
	if entry == null:
		_category.text = ""
		_title.text = "События не найдены"
		_description.text = "Измените поиск или фильтр статуса."
		return
	_category.text = Review.CATEGORIES[entry.category]
	_title.text = entry.label
	_description.text = Review.description(entry)
	variant.clear()
	for index in entry.cue.clips.size():
		variant.add_item("Вариант %d" % (index + 1))
	if entry.cue.clips.size() > 1:
		variant.add_item("Случайный вариант")
	variant.select(0)
	distance.disabled = entry.cue.radius <= 0.0
	distance.select(0)
	series.disabled = entry.cue.clips.size() < 2
	message.text = ""

func _option_changed(_choice: int) -> void:
	playback_changed.emit()
