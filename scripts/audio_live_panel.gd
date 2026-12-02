class_name AsterAudioLivePanel
extends Control

signal close_requested

const Review = preload("res://scripts/audio_review_catalog.gd")
const UI = preload("res://scripts/audio_review_ui.gd")
const Data = preload("res://scripts/audio_diagnostics.gd")

var sound: AsterSound
var model: Data
var last_snapshot := {}
var _category: OptionButton
var _event: OptionButton
var _search: LineEdit
var _category_mute: CheckButton
var _category_solo: CheckButton
var _event_mute: CheckButton
var _summary: Label
var _status: Label
var _voices: RichTextLabel
var _levels: RichTextLabel
var _ids: Array[StringName] = []
var _timer: Timer

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UI.make_theme()
	model = Data.new(Review.build(sound.catalog))
	sound.attach_diagnostics(model)
	var card := PanelContainer.new()
	add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	card.anchor_left = 0.46
	card.offset_left = 8.0
	card.offset_right = -24.0
	card.offset_top = 24.0
	card.offset_bottom = -24.0
	card.add_theme_stylebox_override(&"panel", UI.box(AsterUI.BACKGROUND, UI.LINE, 1, 16))
	var content := UI.vbox(card, 13)
	var header := UI.hbox(content)
	UI.add_label(header, "Аудиодиагностика", 30).size_flags_horizontal = SIZE_EXPAND_FILL
	UI.add_button(header, "Закрыть", func() -> void: close_requested.emit())
	_summary = UI.add_label(content, "", 23, UI.CYAN)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(tabs)
	_voices = _readout(tabs, "Источники")
	_levels = _readout(tabs, "Шины и отсев")
	var menu := UI.hbox(content)
	_category = UI.add_options(menu)
	_category.add_item("Выберите категорию")
	for key: StringName in Review.CATEGORIES:
		_category.add_item(Review.CATEGORIES[key])
		_category.set_item_metadata(_category.item_count - 1, key)
	_category.item_selected.connect(func(_index: int) -> void: _sync_toggles())
	_category_mute = UI.add_check(menu, "Отключить", _set_category_mute)
	_category_solo = UI.add_check(menu, "Solo", _set_solo)
	var filter := UI.hbox(content)
	_search = LineEdit.new()
	_search.placeholder_text = "Поиск события"
	_search.custom_minimum_size.x = 155
	_search.text_changed.connect(_refresh_events)
	filter.add_child(_search)
	_event = UI.add_options(filter)
	_event.item_selected.connect(func(_index: int) -> void: _sync_toggles())
	_event_mute = UI.add_check(filter, "Отключить событие", _set_event_mute)
	var footer := UI.hbox(content)
	_status = UI.add_label(footer, "", 17, UI.AMBER)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.add_button(footer, "Снять отключения", _clear_filters)
	UI.add_button(footer, "Сбросить счётчики", model.reset_counters)
	_ids.assign(model.entries.keys())
	_ids.sort()
	_refresh_events("")
	_timer = Timer.new()
	_timer.wait_time = 0.20
	_timer.timeout.connect(refresh)
	add_child(_timer)
	_timer.start()
	refresh()

func _exit_tree() -> void:
	if is_instance_valid(sound) and sound.diagnostics == model:
		sound.attach_diagnostics(null)

func refresh() -> void:
	if not is_instance_valid(sound):
		return
	last_snapshot = model.snapshot(sound)
	var active: Array = last_snapshot.active
	_summary.text = "%d активных источников    ·    %d подавленных / вытесненных" % [active.size(), last_snapshot.discarded]
	var categories := PackedStringArray()
	for category: StringName in Review.CATEGORIES:
		if last_snapshot.categories.has(category):
			categories.append("%s — %d" % [Review.CATEGORIES[category], last_snapshot.categories[category]])
	var lines := PackedStringArray([",  ".join(categories), ""])
	for row: Dictionary in active:
		var distance := "локальный" if row.distance < 0.0 else "%.1f м" % row.distance
		var layer: String = Data.BANDS[row.band] if row.band >= 0 else "один слой"
		lines.append("%s · %s" % [row.title, row.id])
		lines.append("  %s  |  %s  |  %s дБ  |  %s  |  приоритет %.1f  |  %s%s" % [
			row.source, distance, _db(row.gain_db), layer, row.priority, row.bus,
			"  |  укрытие %.0f%%" % (row.occlusion * 100.0) if row.occlusion > 0.02 else ""])
	if active.is_empty():
		lines.append("Активных источников нет.")
	_set_text(_voices, "\n".join(lines))
	lines = PackedStringArray(["Уровни L / R и максимумы с открытия", ""])
	for meter: Dictionary in last_snapshot.meters:
		lines.append("%s    %s / %s dBFS    •    пик %s dBFS%s" % [meter.bus,
			_db(meter.left), _db(meter.right), _db(meter.peak), "  ·  ПЕРЕГРУЗ" if meter.clip else ""])
	lines.append("")
	lines.append("Причины ограничения · количество · последнее событие")
	for reason: StringName in Data.REASONS:
		if last_snapshot.reasons.has(reason):
			lines.append("%s    %d    %s" % [Data.REASONS[reason], last_snapshot.reasons[reason], last_snapshot.last_rejected[reason]])
	_set_text(_levels, "\n".join(lines))

func _refresh_events(query: String) -> void:
	var before := _selected(_event)
	_event.clear()
	_event.add_item("Выберите событие")
	var match_text := query.strip_edges().to_lower()
	for id in _ids:
		var entry: Review.Entry = model.entries[id]
		if not match_text.is_empty() and not (str(id).containsn(match_text) or entry.label.containsn(match_text)):
			continue
		_event.add_item(("%s  ·  %s" % [entry.label, id]) + ("  [откл.]" if model.muted_events.has(id) else ""))
		_event.set_item_metadata(_event.item_count - 1, id)
		if id == before:
			_event.select(_event.item_count - 1)
	_sync_toggles()

func _sync_toggles() -> void:
	var category := _selected(_category)
	var event := _selected(_event)
	_category_mute.disabled = category == &""
	_category_solo.disabled = category == &""
	_event_mute.disabled = event == &""
	_category_mute.set_pressed_no_signal(model.muted_categories.has(category))
	_category_solo.set_pressed_no_signal(model.solo != &"" and model.solo == category)
	_event_mute.set_pressed_no_signal(model.muted_events.has(event))
	var description := "Отключено категорий: %d · событий: %d" % [model.muted_categories.size(), model.muted_events.size()]
	_status.text = description if model.solo == &"" else "Solo · %s   ·   %s" % [Review.CATEGORIES[model.solo], description]

func _set_category_mute(value: bool) -> void:
	_set_membership(model.muted_categories, _selected(_category), value)
	_apply()

func _set_solo(value: bool) -> void:
	model.solo = _selected(_category) if value else &""
	_apply()

func _set_event_mute(value: bool) -> void:
	_set_membership(model.muted_events, _selected(_event), value)
	_refresh_events(_search.text)
	_apply()

func _clear_filters() -> void:
	model.muted_events.clear()
	model.muted_categories.clear()
	model.solo = &""
	_refresh_events(_search.text)
	_apply()

func _apply() -> void:
	sound.apply_diagnostic_filters()
	_sync_toggles()
	refresh()

static func _set_membership(group: Dictionary, key: StringName, add: bool) -> void:
	if key == &"":
		return
	if add:
		group[key] = true
	else:
		group.erase(key)

static func _selected(button: OptionButton) -> StringName:
	if button.selected <= 0:
		return &""
	return button.get_item_metadata(button.selected)

static func _readout(parent: Node, title: String) -> RichTextLabel:
	var readout := RichTextLabel.new()
	readout.name = title
	readout.add_theme_color_override(&"default_color", UI.INK)
	readout.add_theme_font_size_override(&"normal_font_size", 17)
	readout.selection_enabled = true
	readout.context_menu_enabled = true
	readout.scroll_active = true
	parent.add_child(readout)
	return readout

static func _set_text(readout: RichTextLabel, text: String) -> void:
	var bar := readout.get_v_scroll_bar()
	var previous := bar.value
	readout.text = text
	bar.set_value_no_signal(previous)

static func _db(value: float) -> String:
	return "—" if value <= -100.0 else "%+.1f" % value
