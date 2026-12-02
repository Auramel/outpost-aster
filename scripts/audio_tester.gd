extends Control

const Review = preload("res://scripts/audio_review_catalog.gd")
const Profile = preload("res://scripts/audio_review_profile.gd")
const UI = preload("res://scripts/audio_review_ui.gd")
const RangeScene = preload("res://scenes/audio_review_range.tscn")
const RangeLab = preload("res://scripts/audio_review_range.gd")
const Scenarios = preload("res://scripts/audio_review_scenarios.gd")
const LivePanel = preload("res://scripts/audio_live_panel.gd")
const Acceptance = preload("res://scripts/audio_acceptance_view.gd")
const MENU := "res://scenes/main_menu.tscn"
const BANDS := ["Ближний слой", "Средний слой", "Дальний слой"]

var profile: Profile
var entries: Dictionary
var selected := &""
var drafts := {}
var _advanced := false
var _advanced_center: VBoxContainer
var _simple: Acceptance
var _mode_simple: Button
var _mode_advanced: Button
var _export_settings: Button
var _technical_header: VBoxContainer
var _technical_form: VBoxContainer
var _technical_buttons: VBoxContainer
var _simple_progress: VBoxContainer
var _simple_actions: VBoxContainer
var _progress_title: Label
var _progress_bar: ProgressBar
var _progress_counts: Label
var _note_variant: OptionButton
var _note_layer: OptionButton
var _note_count: Label
var _scope_caption: Label
var _previous: Button
var _next: Button
var _next_pending: Button
var _accept_next: Button
var _category: OptionButton
var _status_filter: OptionButton
var _search: LineEdit
var _list: ItemList
var _count: Label
var _title: Label
var _resource_text: RichTextLabel
var _parameters: VBoxContainer
var _spins := {}
var _status: OptionButton
var _comment: TextEdit
var _play_mode: OptionButton
var _variant: OptionButton
var _layer: OptionButton
var _loop: CheckButton
var _play_button: Button
var _display: Label
var _feedback: Label
var _viewport: SubViewport
var _viewport_view: SubViewportContainer
var _range: RangeLab
var _scenario_runner: Scenarios
var _scenario_picker: OptionButton
var _scenario_family: OptionButton
var _scenario_feedback: Label
var _scenario_diagnostics: Button
var _diagnostics: LivePanel
var _tabs: TabContainer
var _distance: SpinBox
var _orbit: SpinBox
var _listener_yaw: SpinBox
var _source_yaw: SpinBox
var _source_x: SpinBox
var _source_z: SpinBox
var _cover: CheckButton
var _space: OptionButton
var _raw_players: Array[AudioStreamPlayer] = []
var _repeat: Timer
var _reapply: Timer
var _notes_timer: Timer
var _observation: Timer
var _dialog: FileDialog
var _export_report := false
var _editing := false
var _notes_dirty := false
var _playing := false
var _ids: Array[StringName] = []
var _dragging := false
var _active_variant := -1
var _repeated_variant := -1
var _sequence := -1

func _ready() -> void:
	if not Review.tester_enabled():
		get_tree().change_scene_to_file.call_deferred(MENU)
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = UI.make_theme()
	AsterAudioMix.ensure()
	entries = Review.build()
	var args := OS.get_cmdline_user_args()
	var profile_option := args.find("--audio-review-profile")
	var custom_path: String = args[profile_option + 1] if profile_option >= 0 and profile_option + 1 < args.size() else Profile.DEFAULT_PATH
	profile = Profile.new(entries, custom_path)
	var load_error := profile.load_profile()
	_ids.assign(entries.keys())
	_ids.sort_custom(func(a: StringName, b: StringName) -> bool: return entries[a].label.naturalnocasecmp_to(entries[b].label) < 0)
	_repeat = _timer(_repeat_elapsed)
	_reapply = _timer(_apply_playback_changes, 0.13)
	_notes_timer = _timer(_save_notes, 0.45)
	_observation = _timer(_observe, 0.20, false)
	for _index in 3:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_raw_players.append(player)
	_scenario_runner = Scenarios.new()
	add_child(_scenario_runner)
	_scenario_runner.status_changed.connect(func(message: String) -> void: _scenario_feedback.text = message)
	_make_ui()
	_open_range()
	_set_mode(false, false)
	if profile.last_event != &"":
		_select(profile.last_event)
	_refresh_list()
	_observation.start()
	if load_error != OK:
		_feedback.text = "Профиль приёмки не прочитан · %s" % error_string(load_error)

func _make_ui() -> void:
	var background := ColorRect.new()
	background.color = UI.BACK
	background.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	var content := UI.vbox(margin, 13)
	var header := UI.hbox(content, 12)
	UI.add_label(header, "Аудиотестер", 38).size_flags_horizontal = SIZE_EXPAND_FILL
	_mode_simple = UI.add_button(header, "Приёмка звуков", _set_mode.bind(false))
	_mode_simple.toggle_mode = true
	_mode_advanced = UI.add_button(header, "Расширенная диагностика", _set_mode.bind(true))
	_mode_advanced.toggle_mode = true
	_export_settings = UI.add_button(header, "Экспорт настроек", _choose_export.bind(false))
	UI.add_button(header, "Экспорт отчётов", _choose_export.bind(true))
	UI.add_button(header, "В главное меню", _back)
	var columns := UI.hbox(content, 12)
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	_make_browser(UI.card(columns, 340))
	var center := UI.card(columns, 600)
	center.get_parent().size_flags_horizontal = SIZE_EXPAND_FILL
	_simple = Acceptance.new()
	center.add_child(_simple)
	_simple.play_requested.connect(_play)
	_simple.replay_requested.connect(_replay)
	_simple.stop_requested.connect(_stop)
	_simple.series_requested.connect(_play_series)
	_simple.playback_changed.connect(_simple_playback_changed)
	_advanced_center = UI.vbox(center, 10)
	_advanced_center.size_flags_vertical = SIZE_EXPAND_FILL
	_make_workspace(_advanced_center)
	_make_details(UI.card(columns, 404))
	_feedback = UI.add_label(content, "", 17, UI.AMBER)
	_feedback.add_theme_constant_override(&"line_spacing", 3)
	_feedback.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_feedback.custom_minimum_size.y = 25.0
	_make_export_dialog()

func _make_browser(column: VBoxContainer) -> void:
	UI.add_label(column, "Звуковые события", 24)
	_category = UI.add_options(column)
	_category.add_item("Все категории")
	for group: StringName in Review.CATEGORIES:
		_category.add_item(Review.CATEGORIES[group])
		_category.set_item_metadata(_category.item_count - 1, group)
	_category.item_selected.connect(func(_index: int) -> void: _refresh_list())
	_search = LineEdit.new()
	_search.placeholder_text = "Название или идентификатор"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_value: String) -> void: _refresh_list())
	column.add_child(_search)
	_status_filter = UI.add_options(column)
	_status_filter.add_item("Все статусы")
	for status_name in Profile.STATUSES:
		_status_filter.add_item(status_name)
	_status_filter.item_selected.connect(func(_index: int) -> void: _refresh_list())
	_list = ItemList.new()
	_list.size_flags_vertical = SIZE_EXPAND_FILL
	_list.allow_reselect = false
	_list.item_selected.connect(_select_index)
	_list.item_activated.connect(func(_index: int) -> void: _play())
	column.add_child(_list)
	_count = UI.add_label(column, "", 17, UI.MUTED)

func _make_workspace(column: VBoxContainer) -> void:
	_tabs = TabContainer.new()
	_tabs.custom_minimum_size.y = 352.0
	column.add_child(_tabs)
	_make_playback(_tab("Прослушивание"))
	_make_scenarios(_tab("Сценарии"))
	_tabs.tab_changed.connect(_workspace_changed)
	_viewport_view = SubViewportContainer.new()
	_viewport_view.custom_minimum_size.y = 280.0
	_viewport_view.size_flags_vertical = SIZE_EXPAND_FILL
	_viewport_view.stretch = true
	_viewport_view.gui_input.connect(_camera_input)
	column.add_child(_viewport_view)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.audio_listener_enable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_viewport_view.add_child(_viewport)
	_display = UI.add_label(column, " ", 17, UI.CYAN)
	_display.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _tab(title: String) -> VBoxContainer:
	var outer := VBoxContainer.new()
	outer.name = title
	_tabs.add_child(outer)
	return UI.scroll(outer)

func _make_playback(column: VBoxContainer) -> void:
	var buttons := UI.hbox(column)
	_play_button = UI.add_button(buttons, "▶  Воспроизвести", _play)
	UI.add_button(buttons, "Стоп", _stop)
	UI.add_button(buttons, "Повторить", _replay)
	_loop = UI.add_check(buttons, "Зациклить", _set_loop)
	var choices := UI.hbox(column, 7)
	_play_mode = UI.add_options(choices)
	_play_mode.add_item("Игровой микшер")
	_play_mode.add_item("Исходный файл")
	_play_mode.item_selected.connect(_playback_changed)
	_variant = UI.add_options(choices)
	_variant.item_selected.connect(_playback_changed)
	_layer = UI.add_options(choices)
	_layer.item_selected.connect(_playback_changed)
	var ranges := UI.hbox(column, 5)
	UI.add_label(ranges, "Дистанция, м", 17, UI.MUTED)
	_distance = UI.number(ranges, 0.25, 500.0, 0.1, 5.0)
	_distance.value_changed.connect(_geometry_changed)
	for metres: int in RangeLab.DISTANCES:
		UI.add_button(ranges, str(metres), func() -> void: _distance.value = metres)
	var scene := UI.hbox(column)
	_space = UI.add_options(scene)
	for title in ["Открытая площадка", "Помещение", "Каньон"]:
		_space.add_item(title)
	_space.select(RangeLab.Space.CANYON)
	_space.item_selected.connect(_geometry_changed)
	_cover = UI.add_check(scene, "Препятствие", _cover_changed)
	var angles := UI.hbox(column, 5)
	_orbit = _angle(angles, "Обход", 0.0)
	_listener_yaw = _angle(angles, "Камера", 0.0)
	_source_yaw = _angle(angles, "Источник", 0.0)
	var position_controls := UI.hbox(column, 5)
	UI.add_label(position_controls, "Источник X, м", 16, UI.MUTED)
	_source_x = UI.number(position_controls, -50.0, 50.0, 0.25, 0.0)
	_source_x.value_changed.connect(_source_moved)
	UI.add_label(position_controls, "Z, м", 16, UI.MUTED)
	_source_z = UI.number(position_controls, -50.0, 50.0, 0.25, 0.0)
	_source_z.value_changed.connect(_source_moved)
	UI.add_label(column, "Мышь в полигоне · перетаскивание и колёсико", 16, UI.MUTED)

func _angle(row: HBoxContainer, title: String, degrees: float) -> SpinBox:
	UI.add_label(row, title + " °", 16, UI.MUTED)
	var spin := UI.number(row, -180.0, 180.0, 1.0, degrees)
	spin.value_changed.connect(_geometry_changed)
	return spin

func _make_scenarios(column: VBoxContainer) -> void:
	UI.add_label(column, "Сценарий", 22)
	var picker := UI.hbox(column)
	_scenario_picker = UI.add_options(picker)
	_scenario_family = UI.add_options(picker)
	for title: String in Scenarios.TITLES:
		_scenario_picker.add_item(title)
	_scenario_picker.item_selected.connect(_refresh_families)
	var actions := UI.hbox(column)
	UI.add_button(actions, "Запустить", _start_scenario)
	UI.add_button(actions, "Остановить", _stop_scenario)
	_scenario_diagnostics = UI.add_button(actions, "Диагностика сценария", _toggle_scenario_diagnostics)
	_scenario_diagnostics.disabled = true
	_scenario_feedback = UI.add_label(column, "Сценарии запускаются в отдельной копии форпоста.", 17, UI.MUTED)
	_scenario_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_refresh_families(Scenarios.Case.SHOT)

func _make_details(column: VBoxContainer) -> void:
	var settings := UI.scroll(column)
	_technical_header = UI.vbox(settings, 8)
	_title = UI.add_label(_technical_header, "", 24)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_resource_text = RichTextLabel.new()
	_resource_text.fit_content = true
	_resource_text.scroll_active = false
	_resource_text.selection_enabled = true
	_resource_text.context_menu_enabled = true
	_resource_text.add_theme_font_size_override(&"normal_font_size", 16)
	_technical_header.add_child(_resource_text)
	_make_progress(settings)
	UI.add_label(settings, "Приёмка", 21)
	_status = UI.add_options(settings)
	for value in Profile.STATUSES:
		_status.add_item(value)
	_status.item_selected.connect(_status_changed)
	_scope_caption = UI.add_label(settings, "К чему относится комментарий", 16, UI.MUTED)
	_note_variant = UI.add_options(settings)
	_note_variant.item_selected.connect(_comment_scope_changed)
	_note_layer = UI.add_options(settings)
	_note_layer.item_selected.connect(_comment_scope_changed)
	_comment = TextEdit.new()
	_comment.placeholder_text = "Комментарий разработчика"
	_comment.custom_minimum_size.y = 155.0
	_comment.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_comment.text_changed.connect(_note_changed)
	settings.add_child(_comment)
	_note_count = UI.add_label(settings, "", 16, UI.MUTED)
	_technical_form = UI.vbox(settings, 8)
	UI.add_label(_technical_form, "Параметры события", 21)
	_parameters = UI.vbox(_technical_form, 5)
	_technical_buttons = UI.vbox(column, 8)
	var actions := UI.hbox(_technical_buttons, 5)
	UI.add_button(actions, "Сохранить", _save_selected)
	UI.add_button(actions, "Отмена", _cancel_selected)
	UI.add_button(actions, "Исходные", _restore_selected)
	UI.add_button(_technical_buttons, "Сбросить все настройки событий", _confirm_reset)
	_simple_actions = UI.vbox(settings, 8)
	var movement := UI.hbox(_simple_actions, 6)
	_previous = UI.add_button(movement, "← Предыдущий", _go.bind(-1))
	_next = UI.add_button(movement, "Следующий →", _go.bind(1))
	for button in [_previous, _next]:
		button.size_flags_horizontal = SIZE_EXPAND_FILL
	_next_pending = UI.add_button(_simple_actions, "Следующий непроверенный", _go_pending)
	_accept_next = UI.add_button(_simple_actions, "Принять и перейти к следующему", _accept_and_go)
	_accept_next.custom_minimum_size.y = 48.0
	_accept_next.add_theme_color_override(&"font_color", UI.AMBER)

func _make_progress(parent: Control) -> void:
	_simple_progress = UI.vbox(parent, 6)
	_progress_title = UI.add_label(_simple_progress, "", 23)
	_progress_bar = ProgressBar.new()
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size.y = 9.0
	_progress_bar.add_theme_stylebox_override(&"background", UI.box(UI.BACK, UI.LINE, 1, 0))
	_progress_bar.add_theme_stylebox_override(&"fill", UI.box(UI.CYAN, UI.CYAN, 0, 0))
	_simple_progress.add_child(_progress_bar)
	_progress_counts = UI.add_label(_simple_progress, "", 16, UI.MUTED)
	_progress_counts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var separator := HSeparator.new()
	_simple_progress.add_child(separator)

func _set_mode(value: bool, refresh := true) -> void:
	if _advanced != value:
		_stop()
		if not value and is_instance_valid(_scenario_runner.game):
			_stop_scenario()
	_advanced = value
	_mode_simple.set_pressed_no_signal(not value)
	_mode_advanced.set_pressed_no_signal(value)
	_simple.visible = not value
	_advanced_center.visible = value
	_export_settings.visible = value
	_technical_header.visible = value
	_technical_form.visible = value
	_technical_buttons.visible = value
	_simple_progress.visible = not value
	_simple_actions.visible = not value
	_comment.custom_minimum_size.y = 104.0 if value else 155.0
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if value else SubViewport.UPDATE_DISABLED
	_search.placeholder_text = "Название или идентификатор" if value else "Поиск по названию"
	if not value and selected != &"" and not entries[selected].label.containsn(_search.text.strip_edges()):
		_search.text = ""
	if value:
		_geometry_changed(0.0)
		_update_resources()
	if refresh:
		_refresh_list()

func _refresh_list() -> void:
	var category := _selected_category()
	var query := _search.text.strip_edges()
	var filter := _status_filter.selected - 1
	_list.clear()
	var match_index := -1
	for id in _ids:
		var row: Review.Entry = entries[id]
		if not _matches(row, category, query):
			continue
		var status := profile.status(id)
		if filter >= 0 and filter != status:
			continue
		var title := row.label if _advanced else ("%s  %s" % ["○" if status == 0 else "●", row.label])
		var index := _list.add_item(title)
		_list.set_item_metadata(index, id)
		var context: String = Review.CATEGORIES[row.category]
		if _advanced:
			context += " · " + str(id)
		_list.set_item_tooltip(index, "%s\n%s" % [context, Profile.STATUSES[status]])
		if status != 0:
			_list.set_item_custom_fg_color(index, UI.CYAN if status == 1 else UI.AMBER)
		if id == selected:
			match_index = index
	_count.text = "Показано %d из %d" % [_list.item_count, _ids.size()]
	if match_index >= 0:
		_list.select(match_index)
	elif _list.item_count > 0:
		_list.select(0)
		_select_index(0)
	else:
		_select(&"")
	_refresh_progress()
	_update_navigation()

func _selected_category() -> StringName:
	return &"" if _category.selected == 0 else StringName(_category.get_item_metadata(_category.selected))

func _matches(entry: Review.Entry, category: StringName, query: String) -> bool:
	if category != &"" and entry.category != category and category not in entry.related:
		return false
	return query.is_empty() or entry.label.containsn(query) or (_advanced and str(entry.id).containsn(query))

func _refresh_progress() -> void:
	var total_by_category := {}
	var done_by_category := {}
	var counts := PackedInt32Array([0, 0, 0, 0])
	for id in _ids:
		var entry: Review.Entry = entries[id]
		var state := profile.status(id)
		counts[state] += 1
		var categories := [entry.category]
		for related: StringName in entry.related:
			if related not in categories:
				categories.append(related)
		for category: StringName in categories:
			total_by_category[category] = int(total_by_category.get(category, 0)) + 1
			done_by_category[category] = int(done_by_category.get(category, 0)) + int(state != 0)
	var reviewed := _ids.size() - counts[0]
	_progress_title.text = "Проверено %d из %d" % [reviewed, _ids.size()]
	_progress_bar.max_value = maxi(_ids.size(), 1)
	_progress_bar.value = reviewed
	_progress_counts.text = "Всё устраивает   %d\nТребуется настройка   %d\nТребуется замена   %d" % [counts[1], counts[2], counts[3]]
	_next_pending.disabled = counts[0] == 0
	_category.set_item_text(0, "Все категории  ·  %d/%d" % [reviewed, _ids.size()])
	for index in range(1, _category.item_count):
		var group: StringName = _category.get_item_metadata(index)
		var label: String = Review.CATEGORIES[group]
		_category.set_item_text(index, "%s  ·  %d/%d" % [label, done_by_category.get(group, 0), total_by_category.get(group, 0)])
	var category := _selected_category()
	if category != &"" and not _advanced:
		_count.text = "В категории проверено %d из %d  ·  В списке %d" % [
			done_by_category.get(category, 0), total_by_category.get(category, 0), _list.item_count]

func _select_index(index: int) -> void:
	_select(_list.get_item_metadata(index))
	_update_navigation()

func _select(id: StringName) -> void:
	if id != selected:
		_stop()
	selected = id
	_active_variant = -1
	_editing = true
	_variant.clear()
	_variant.add_item("Случайный вариант")
	_layer.clear()
	_layer.add_item("Слои по расстоянию")
	var entry: Review.Entry = entries.get(id)
	_simple.set_entry(entry)
	_play_button.disabled = entry == null
	_comment.editable = entry != null
	_status.disabled = entry == null
	_note_variant.clear()
	_note_layer.clear()
	_note_variant.add_item("Все варианты")
	_note_layer.add_item("Все расстояния")
	if entry != null:
		_title.text = entry.label
		for index in entry.cue.clips.size():
			_variant.add_item("Вариант %d" % (index + 1))
			_note_variant.add_item("Только вариант %d" % (index + 1))
		if entry.has_layers():
			for label in BANDS:
				_layer.add_item(label)
			_layer.add_item("Все слои вместе")
			for label in Profile.DISTANCES:
				_note_layer.add_item(label)
		_variant.select(0 if entry.cue.clips.size() > 1 else 1)
		_status.select(profile.status(id))
		_comment.text = profile.comment(id)
		if profile.last_event != id:
			profile.last_event = id
			_schedule_save()
	else:
		_title.text = "События не найдены"
		_comment.text = ""
		_status.select(0)
	_layer.disabled = entry == null or not entry.has_layers()
	_note_variant.disabled = entry == null or entry.cue.clips.size() < 2
	_note_layer.disabled = entry == null or not entry.has_layers()
	_note_variant.visible = not _note_variant.disabled
	_note_layer.visible = not _note_layer.disabled
	_scope_caption.visible = _note_variant.visible or _note_layer.visible
	_note_variant.select(0)
	_note_layer.select(0)
	_refresh_note_count()
	_build_parameters()
	_update_resources()
	_editing = false

func _update_navigation() -> void:
	var position := _visible_index()
	_previous.disabled = position <= 0
	_next.disabled = position < 0 or position + 1 >= _list.item_count
	_accept_next.disabled = selected == &""

func _visible_index() -> int:
	for index in _list.item_count:
		if _list.get_item_metadata(index) == selected:
			return index
	return -1

func _go(step: int) -> void:
	var index := _visible_index() + step
	if index >= 0 and index < _list.item_count:
		_open_index(index)

func _open_index(index: int) -> void:
	_list.select(index)
	_select_index(index)
	_list.ensure_current_is_visible()

func _go_pending() -> void:
	var id := _pending_in(_selected_category(), _search.text.strip_edges())
	if id == &"":
		id = _pending_in(&"", "")
		if id == &"":
			return
		_category.select(0)
		_search.clear()
	if _status_filter.selected > 1:
		_status_filter.select(1)
	_refresh_list()
	_open_id(id)

func _pending_in(category: StringName, query: String) -> StringName:
	var anchor := _ids.find(selected)
	for counter in range(1, _ids.size() + 1):
		var id := _ids[posmod(anchor + counter, _ids.size())]
		var entry: Review.Entry = entries[id]
		if profile.status(id) == 0 and _matches(entry, category, query):
			return id
	return &""

func _open_id(id: StringName) -> void:
	for index in _list.item_count:
		if _list.get_item_metadata(index) == id:
			_open_index(index)
			return

func _accept_and_go() -> void:
	if selected == &"":
		return
	var index := _visible_index() + 1
	var next: StringName = _list.get_item_metadata(index) if index < _list.item_count else &""
	_status_changed(1)
	if next != &"":
		_open_id(next)
	else:
		_go_pending()

func _build_parameters() -> void:
	for child in _parameters.get_children():
		_parameters.remove_child(child)
		child.queue_free()
	_spins.clear()
	if selected == &"":
		return
	var values := _values()
	for key: String in Profile.PARAMETERS:
		if not values.has(key):
			continue
		var limits: Array = Profile.PARAMETERS[key]
		var factor: float = limits[4] if limits.size() > 4 else 1.0
		var line := UI.hbox(_parameters)
		var caption := UI.add_label(line, limits[0], 16, UI.MUTED)
		caption.size_flags_horizontal = SIZE_EXPAND_FILL
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var spin := UI.number(line, limits[1], limits[2], limits[3], values[key] * factor)
		_spins[key] = spin
		spin.value_changed.connect(_parameter_changed.bind(key, factor))

func _values() -> Dictionary:
	return drafts.get(selected, profile.values(selected))

func _parameter_changed(value: float, key: String, factor: float) -> void:
	if _editing or selected == &"":
		return
	var proposed := _values().duplicate()
	proposed[key] = value / factor
	if key == "near_distance" and value >= proposed.radius:
		proposed.radius = minf(500.0, value + 0.1)
	var tuned := profile.sanitize(selected, proposed)
	drafts[selected] = tuned
	for field: String in [key, "near_distance", "radius"]:
		if _spins.has(field):
			_spins[field].set_value_no_signal(tuned[field] * factor if field == key else tuned[field])
	_update_resources()
	if _playing:
		_reapply.start()

func _playback_changed(_value: int) -> void:
	if _editing:
		return
	_update_resources()
	if _playing:
		_reapply.start()

func _note_changed() -> void:
	if _editing or selected == &"":
		return
	var variant := _note_variant.selected
	var band := _note_layer.selected - 1
	if variant == 0 and band < 0:
		profile.set_note(selected, profile.status(selected), _comment.text)
	else:
		profile.set_detail(selected, variant, band, _comment.text)
	_refresh_note_count()
	_schedule_save()

func _status_changed(value: int) -> void:
	if _editing or selected == &"":
		return
	profile.set_note(selected, value, profile.comment(selected))
	_status.select(value)
	_schedule_save()
	_refresh_list()

func _comment_scope_changed(_value: int) -> void:
	if selected == &"":
		return
	var variant := _note_variant.selected
	var band := _note_layer.selected - 1
	_editing = true
	_comment.text = profile.comment(selected) if variant == 0 and band < 0 else profile.detail(selected, variant, band)
	_editing = false

func _refresh_note_count() -> void:
	var count := profile.detail_count(selected)
	_note_count.text = "Замечаний по вариантам и расстояниям: %d" % count
	_note_count.visible = count > 0

func _schedule_save() -> void:
	_notes_dirty = true
	_notes_timer.start()

func _save_notes() -> void:
	if not _notes_dirty:
		return
	var err := profile.save()
	if err == OK:
		_notes_dirty = false
	else:
		_feedback.text = "Не удалось записать профиль · %s" % error_string(err)

func _save_selected() -> void:
	if selected == &"":
		return
	var previous := profile.overrides.duplicate(true)
	profile.set_parameters(selected, _values())
	var err := profile.save()
	if err != OK:
		profile.overrides = previous
		_feedback.text = "Не удалось сохранить параметры · %s" % error_string(err)
		return
	drafts.erase(selected)
	_notes_dirty = false
	_feedback.text = "Параметры сохранены в профиле приёмки."

func _cancel_selected() -> void:
	if selected != &"":
		drafts.erase(selected)
		_build_parameters()
		_update_resources()
		_apply_playback_changes()

func _restore_selected() -> void:
	if selected != &"":
		drafts[selected] = entries[selected].parameters()
		_build_parameters()
		_update_resources()
		_apply_playback_changes()
		_feedback.text = "Восстановлены исходные параметры предпрослушивания. Нажмите «Сохранить», чтобы записать их."

func _confirm_reset() -> void:
	var confirmation := ConfirmationDialog.new()
	confirmation.title = "Сбросить настройки событий?"
	confirmation.dialog_text = "Удалить все сохранённые и черновые параметры. Статусы и комментарии сохранятся."
	add_child(confirmation)
	confirmation.confirmed.connect(_reset_all)
	confirmation.confirmed.connect(confirmation.queue_free)
	confirmation.canceled.connect(confirmation.queue_free)
	confirmation.popup_centered()

func _reset_all() -> void:
	var previous := profile.overrides.duplicate(true)
	profile.overrides.clear()
	var err := profile.save()
	if err != OK:
		profile.overrides = previous
		_feedback.text = "Сброс не сохранён · %s" % error_string(err)
		return
	drafts.clear()
	_build_parameters()
	_update_resources()
	_apply_playback_changes()
	_feedback.text = "Все настройки событий сброшены."

func _update_resources() -> void:
	if not _advanced:
		return
	var entry: Review.Entry = entries.get(selected)
	if entry == null:
		_resource_text.clear()
		return
	var values := _values()
	var index := _variant.selected - 1
	if index < 0:
		index = maxi(0, _active_variant)
	var lines := PackedStringArray([str(entry.id), "Шина %s  ·  вариантов %d" % [entry.cue.bus, entry.cue.clips.size()],
		"Громкость %+.1f дБ  ·  тон ×%.2f" % [values.gain_db, values.pitch]])
	if values.has("priority"):
		lines.append("Приоритет %.1f" % values.priority)
	else:
		lines.append("Отдельный фоновый источник")
	var banks := [entry.cue.clips, entry.cue.middle, entry.cue.far]
	for band in banks.size():
		if banks[band].is_empty() or (_layer.selected in [1, 2, 3] and band != _layer.selected - 1):
			continue
		var file: String = banks[band][index]
		var stream := Review.Catalog.load_sample(file)
		var duration := "%.2f с" % stream.get_length() if stream != null else "ресурс отсутствует"
		lines.append("%s · %s" % [BANDS[band], duration] if entry.has_layers() else duration)
		lines.append(Review.Catalog.path(file))
	_resource_text.text = "\n".join(lines)

func _play() -> void:
	if selected == &"" or _range == null:
		return
	_stop()
	_playing = true
	_cycle()

func _replay() -> void:
	if selected == &"" or _range == null:
		return
	var latest := _active_variant
	_stop()
	_playing = true
	_repeated_variant = latest
	_cycle()

func _play_series() -> void:
	if _advanced or selected == &"" or _range == null:
		return
	_stop()
	_playing = true
	_sequence = 0
	_cycle()

func _cycle() -> void:
	if not _playing or _range == null:
		return
	var entry: Review.Entry = entries[selected]
	var parameters := _values()
	var raw := _play_mode.selected == 1 if _advanced else _simple.source.selected == 1
	var band := _layer.selected - 1 if _layer.selected < 4 else -2
	if _advanced:
		_active_variant = _variant.selected - 1
	else:
		_prepare_simple_distance(entry, parameters)
		_active_variant = _sequence if _sequence >= 0 else _simple.variant.selected
		if _active_variant >= entry.cue.clips.size():
			_active_variant = -1
		if _sequence >= 0:
			_simple.variant.select(_active_variant)
		band = _simple.distance.selected if raw and entry.has_layers() else -1
	if _repeated_variant >= 0:
		_active_variant = _repeated_variant
	elif _active_variant < 0:
		_active_variant = _range.sound._variant(entry.id, entry.cue.clips.size())
	var duration := 0.0
	if raw:
		duration = _raw(entry, _active_variant, band)
	else:
		duration = _range.sound.audition(entry, parameters, _active_variant, band, _range.source_position, _range.facing())
	_update_resources()
	if duration <= 0.0:
		if _advanced:
			_display.text = "Сигнал недоступен на этой дистанции, при текущей громкости или из-за ресурса."
		else:
			_simple.message.text = "Звук не слышен. Проверьте расстояние и громкость в игре."
		if not _loop_enabled():
			_sequence = -1
			_playing = false
			return
	elif not _advanced:
		_simple.message.text = "Звучит вариант %d из %d" % [_active_variant + 1, entry.cue.clips.size()]
	var interval := 0.0 if raw else float(parameters.get("interval", 0.0))
	var next := maxf(maxf(duration, interval), 0.30) if _loop_enabled() or _sequence >= 0 else duration
	_repeat.start(next)

func _prepare_simple_distance(entry: Review.Entry, parameters: Dictionary) -> void:
	var radius: float = parameters.get("radius", 0.0)
	var distance := 5.0
	if radius > 0.0:
		match _simple.distance.selected:
			0: distance = minf(5.0, radius * 0.20)
			1: distance = minf(radius * 0.55, maxf(10.0, radius * 0.24))
			2: distance = radius * 0.79
	_range.source_position = RangeLab.SOURCE
	_range.distance = distance
	_range.orbit = 0.0
	_range.listener_yaw = 0.0
	_range.emitter_yaw = 0.0
	_range.space = RangeLab.Space.CANYON
	_range.cover = false
	_range.update_view()
	if not entry.has_layers():
		_simple.distance.tooltip_text = "Здесь расстояние влияет на слышимость одного звука."
	else:
		_simple.distance.tooltip_text = ""

func _raw(entry: Review.Entry, variant: int, selected_band: int) -> float:
	var bands := [0]
	if entry.has_layers():
		if selected_band == -2:
			bands = [0, 1, 2]
		elif selected_band >= 0:
			bands = [selected_band]
		else:
			var weights := _range.sound._band_weights(entry.cue, _range.distance)
			bands = [weights.max_axis_index()]
	var banks := [entry.cue.clips, entry.cue.middle, entry.cue.far]
	var total := 0.0
	for player in _raw_players:
		player.stop()
	for band: int in bands:
		var clip := Review.Catalog.load_sample(banks[band][variant])
		if clip == null:
			continue
		var player := _raw_players[band]
		player.stream = AsterSound.one_pass(clip)
		player.play()
		total = maxf(total, clip.get_length())
	return total

func _repeat_elapsed() -> void:
	if _sequence >= 0:
		_sequence += 1
		if _sequence < entries[selected].cue.clips.size():
			_cycle()
			return
		if _loop_enabled():
			_sequence = 0
			_cycle()
			return
		_sequence = -1
		_simple.message.text = "Все варианты прослушаны."
		_playing = false
	elif _loop_enabled():
		_cycle()
	else:
		_playing = false
		if not _advanced:
			_simple.message.text = ""

func _loop_enabled() -> bool:
	return _loop.button_pressed if _advanced else _simple.repeat.button_pressed

func _simple_playback_changed() -> void:
	if not _advanced and _playing:
		_reapply.start()

func _set_loop(_active: bool) -> void:
	if _playing:
		_reapply.start()

func _apply_playback_changes() -> void:
	if _playing:
		_play()

func _stop() -> void:
	_playing = false
	_sequence = -1
	_repeated_variant = -1
	_repeat.stop()
	_reapply.stop()
	if _simple != null:
		_simple.message.text = ""
	for player in _raw_players:
		player.stop()
	if is_instance_valid(_range):
		_range.sound.stop_audition()

func _open_range() -> void:
	if is_instance_valid(_range):
		return
	_range = RangeScene.instantiate() as RangeLab
	_viewport.add_child(_range)
	_range.source_position = Vector3(_source_x.value, RangeLab.SOURCE.y, _source_z.value)
	_geometry_changed(0.0)

func _source_moved(_value: float) -> void:
	if not is_instance_valid(_range):
		return
	var point := Vector3(_source_x.value, RangeLab.SOURCE.y, _source_z.value)
	var relative := _range.camera.position - point
	_range.source_position = point
	_distance.set_value_no_signal(clampf(relative.length(), _distance.min_value, _distance.max_value))
	_orbit.set_value_no_signal(rad_to_deg(atan2(relative.x, relative.z)))
	_geometry_changed(0.0)

func _geometry_changed(_value: float) -> void:
	if not is_instance_valid(_range):
		return
	_range.distance = _distance.value
	_range.source_position = Vector3(_source_x.value, RangeLab.SOURCE.y, _source_z.value)
	_range.orbit = _orbit.value
	_range.listener_yaw = _listener_yaw.value
	_range.emitter_yaw = _source_yaw.value
	_range.space = _space.selected
	_range.cover = _cover.button_pressed
	_range.update_view()
	if _playing and _loop.button_pressed:
		_reapply.start()

func _cover_changed(_enabled: bool) -> void:
	_geometry_changed(0.0)

func _camera_input(event: InputEvent) -> void:
	if not is_instance_valid(_range):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_distance.value *= 0.89 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.12
	elif event is InputEventMouseMotion and _dragging:
		_orbit.value = wrapf(_orbit.value + event.relative.x * 0.35, -180.0, 180.0)
		_listener_yaw.value = wrapf(_listener_yaw.value + event.relative.y * 0.3, -180.0, 180.0)

func _refresh_families(kind: int) -> void:
	_scenario_family.clear()
	if kind in [Scenarios.Case.SHOT, Scenarios.Case.BURST, Scenarios.Case.RELOAD, Scenarios.Case.AIM]:
		for family: StringName in Review.TURRETS:
			if kind != Scenarios.Case.RELOAD or family != &"t5":
				_scenario_family.add_item(Review.CATEGORIES[family])
	elif kind == Scenarios.Case.BUG:
		for family: StringName in Review.BUGS:
			_scenario_family.add_item(Review.CATEGORIES[family])
	_scenario_family.visible = _scenario_family.item_count > 0

func _workspace_changed(tab: int) -> void:
	_stop()
	if tab == 0:
		_stop_scenario()
	else:
		_display.text = "Выберите и запустите сценарий."

func _start_scenario() -> void:
	var scene_id := _scenario_picker.selected
	var family := _scenario_family.selected
	_stop()
	_close_scenario_diagnostics()
	if is_instance_valid(_range):
		_viewport.remove_child(_range)
		_range.queue_free()
		_range = null
	_scenario_runner.start(_viewport, scene_id, maxi(0, family), _draft_snapshot().overrides)
	_scenario_diagnostics.disabled = false

func _stop_scenario() -> void:
	_close_scenario_diagnostics()
	_scenario_runner.stop()
	_scenario_diagnostics.disabled = true
	_scenario_feedback.text = "Сценарий остановлен."
	_open_range()

func _toggle_scenario_diagnostics() -> void:
	if is_instance_valid(_diagnostics):
		_close_scenario_diagnostics()
	elif is_instance_valid(_scenario_runner.game):
		_diagnostics = LivePanel.new()
		_diagnostics.sound = _scenario_runner.game.sound
		_diagnostics.close_requested.connect(_close_scenario_diagnostics)
		add_child(_diagnostics)

func _close_scenario_diagnostics() -> void:
	if is_instance_valid(_diagnostics):
		remove_child(_diagnostics)
		_diagnostics.queue_free()
		_diagnostics = null

func _observe() -> void:
	if is_instance_valid(_scenario_runner.game):
		_display.text = _scenario_runner.summary()
		return
	if not _advanced or _range == null or _tabs.current_tab != 0:
		return
	var space_text := _space.get_item_text(_space.selected)
	var stage := "%s  ·  %.1f м  ·  %s" % [space_text, _range.distance, "с преградой" if _range.cover else "прямая видимость"]
	if _playing:
		var mixing := PackedStringArray()
		if _play_mode.selected == 1:
			stage += "  ·  исходный файл"
		else:
			for pool in [_range.sound._world, _range.sound._local]:
				for slot in pool:
					var player: Node = slot.world if slot.world != null else slot.local
					if player.playing:
						var band: String = ["ближ.", "сред.", "дальн."][slot.band] if slot.band >= 0 else "слой"
						mixing.append("%s %+.1f дБ ×%.2f" % [band, player.volume_db, player.pitch_scale])
			if not mixing.is_empty():
				stage += "  ·  " + " / ".join(mixing)
			elif selected != &"" and entries[selected].cue.radius > 0.0 and _range.distance >= float(_values().get("radius", 0.0)):
				stage += "  ·  вне слышимости"
	_display.text = stage

func _timer(action: Callable, time := 0.1, once := true) -> Timer:
	var timer := Timer.new()
	timer.wait_time = time
	timer.one_shot = once
	timer.timeout.connect(action)
	add_child(timer)
	return timer

func _make_export_dialog() -> void:
	_dialog = FileDialog.new()
	_dialog.title = "Куда сохранить результаты?"
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_dialog.dir_selected.connect(_save_export)
	add_child(_dialog)

func _choose_export(report: bool) -> void:
	_export_report = report
	var target := ProjectSettings.globalize_path("user://audio-review")
	DirAccess.make_dir_recursive_absolute(target)
	_dialog.current_dir = target
	_dialog.popup_centered(Vector2i(850, 600))

func _save_export(directory: String) -> void:
	var utc := Time.get_datetime_string_from_system(true).replace(":", "-")
	var stem := directory.path_join(("aster-audio-review-" if _export_report else "aster-audio-parameters-") + utc)
	var snapshot := _draft_snapshot()
	var err := snapshot.export_report(stem) if _export_report else snapshot.export_parameters(stem + ".json")
	var files := stem + (".md и .json" if _export_report else ".json")
	_feedback.text = "Сохранено · " + files if err == OK else "Ошибка экспорта · " + error_string(err)
	_feedback.tooltip_text = _feedback.text

func _draft_snapshot() -> Profile:
	var snapshot := Profile.new(entries)
	snapshot.overrides = profile.overrides.duplicate(true)
	snapshot.notes = profile.notes.duplicate(true)
	for id: StringName in drafts:
		snapshot.set_parameters(id, drafts[id])
	return snapshot

func _back() -> void:
	_save_notes()
	get_tree().change_scene_to_file(MENU)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if is_instance_valid(_diagnostics):
			_close_scenario_diagnostics()
		else:
			_back()
		get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	if _notes_dirty:
		profile.save()
