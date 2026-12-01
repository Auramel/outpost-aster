class_name AsterAudioReviewCatalog
extends RefCounted

const Catalog = preload("res://scripts/audio_catalog.gd")
const Mix = preload("res://scripts/audio_mix.gd")
const Score = preload("res://scripts/audio_score.gd")

enum Kind { EFFECT, WEATHER, ANNOUNCEMENT, MUSIC }
const ALL := &""
const TURRETS := [&"t1", &"t2", &"t3", &"t4", &"t5"]
const BUGS := [&"ground", &"flyer", &"catapult", &"kamikaze", &"ram", &"shooter", &"tank", &"supertank", &"transporter"]
const CATEGORIES := {
	&"player": "Игрок",
	&"t1": "Т-1 «Молотилка»", &"t2": "Т-2 «Жало»", &"t3": "Т-3 «Стрекоза»",
	&"t4": "Т-4 «Бульба»", &"t5": "Т-5 «Дредноут»",
	&"ground": "Наземный жук", &"flyer": "Летающий жук", &"catapult": "Катапульта",
	&"kamikaze": "Камикадзе", &"ram": "Таран", &"shooter": "Стрелок",
	&"tank": "Танк", &"supertank": "Сверхтанк", &"transporter": "Транспортировщик",
	&"drone": "Дроны снабжения", &"engineer": "КСМ", &"walls": "Стены и сооружения",
	&"gate": "Ворота", &"base": "Инфраструктура", &"combat": "Боевые эффекты",
	&"orbital": "Орбитальная поддержка", &"environment": "Окружение",
	&"interface": "Интерфейс", &"voice": "Голосовые оповещения", &"music": "Музыка",
}
const LABELS := {
	&"player": {
		"rifle_local": "Выстрел карабина от первого лица", "rifle_remote": "Выстрел карабина другого игрока",
		"player_jump": "Прыжок", "player_fall": "Падение", "gear": "Движение экипировки",
		"breath": "Дыхание при нагрузке", "empty": "Щелчок пустого карабина",
		"player_hurt": "Получение урона", "player_death": "Гибель", "player_heal": "Лечение",
		"player_respawn": "Возрождение", "repair": "Ручной ремонт",
	},
	&"t1": {"t1_fire": "Очередь «Молотилки»", "servo_light": "Привод «Молотилки»"},
	&"t2": {"t2_fire": "Выстрел «Жала»", "servo_heavy": "Тяжёлый привод «Жала» и «Бульбы»"},
	&"t3": {"t3_fire": "Очередь «Стрекозы»", "servo_air": "Привод «Стрекозы»"},
	&"t4": {"t4_fire": "Пуск ракеты", "rocket_flight": "Полёт ракеты", "rocket_impact": "Разрыв ракеты"},
	&"t5": {"t5_fire": "Выстрел башни «Дредноут»", "t5_salvo": "Батарейный залп",
		"servo_battery": "Привод башни «Дредноут»", "pass_shell": "Пролёт тяжёлого снаряда",
		"shell_impact": "Разрыв тяжёлого снаряда", "barrage_alarm": "Сирена батареи"},
	&"ground": {
		"bug_step_sand": "Шаги по песку", "bug_step_hard": "Шаги по твёрдой поверхности",
		"bug_armor": "Попадание в панцирь", "bug_flesh": "Попадание в мягкие ткани",
		"bug_organ": "Повреждение органа", "bug_bite": "Удар по игроку", "bug_body": "Падение тела",
	},
	&"flyer": {"wing_flyer": "Работа крыльев", "wing_lift": "Взлёт", "wing_fall": "Падение на землю"},
	&"catapult": {"rock_pickup": "Захват камня", "rock_throw": "Бросок камня", "rock_flight": "Пролёт камня", "rock_impact": "Удар камня"},
	&"kamikaze": {"wing_kamikaze": "Приближение камикадзе", "kamikaze_blast": "Взрыв камикадзе"},
	&"ram": {"ram_hit": "Удар тараном"},
	&"shooter": {"quill_shot": "Выпуск иглы", "quill_pass": "Пролёт иглы", "quill_impact": "Попадание иглы"},
	&"tank": {"bug_step_heavy": "Тяжёлые шаги"},
	&"transporter": {"wing_transporter": "Работа тяжёлых крыльев", "carry_grab": "Захват жука", "carry_drop": "Сброс жука"},
	&"drone": {"drone_depart": "Взлёт", "drone_land": "Посадка", "drone_load": "Стыковка и груз", "drone_flight": "Двигатель дрона"},
	&"engineer": {"engineer_flight": "Двигатель КСМ", "engineer_tool": "Работа инструмента КСМ"},
	&"walls": {"structure_break": "Разрушение сооружения", "structure_crack": "Растрескивание", "work_done": "Завершение работ"},
	&"gate": {"gate_start": "Пуск привода ворот", "gate_stop": "Фиксация ворот", "gate_motor": "Движение ворот"},
	&"base": {"lift_start": "Пуск лифта", "lift_stop": "Остановка лифта", "lift_motor": "Движение лифта",
		"cargo_land": "Посадка грузового аппарата", "cargo_flight": "Пролёт грузового аппарата",
		"siren": "Тревога крепости", "vent": "Вентиляция"},
	&"combat": {"casing": "Падение гильзы", "impact_sand": "Попадание в песок",
		"impact_concrete": "Попадание в бетон", "impact_metal": "Попадание в металл",
		"pass_round": "Пролёт пули", "incendiary_impact": "Зажигательное попадание",
		"piercing_impact": "Бронебойное попадание", "fragmentation_impact": "Осколочное попадание",
		"cluster_impact": "Кассетное попадание", "servo_start": "Пуск турельного привода",
		"servo_stop": "Остановка турельного привода", "turret_seat": "Установка магазина турели",
		"turret_reload": "Перезарядка турели", "turret_empty": "Исчерпан боезапас турели",
		"machine_break": "Разрушение механизма"},
	&"orbital": {"orbital_pass": "Приближение удара", "orbital_impact": "Орбитальный удар"},
	&"interface": {"lock": "Кнопка", "terminal": "Открытие терминала", "purchase": "Покупка",
		"error": "Ошибка", "hit": "Подтверждение попадания", "upgrade_ui": "Завершение модернизации",
		"supply_radio": "Радиосигнал снабжения", "warning_ui": "Предупреждение"},
}
const WEATHER_LABELS := ["Ветер каньона", "Дневной фон", "Ночной фон", "Ветер песчаной бури", "Песок по металлу"]
const ALERT_LABELS := {
	"contact": "Обнаружен противник", "heavy": "Обнаружена тяжёлая цель", "supertank": "Обнаружен сверхтанк",
	"perimeter": "Критическое повреждение периметра", "gate": "Угроза воротам", "low_ammo": "Недостаток боеприпасов",
	"supply": "Прибытие орбитального снабжения", "upgrade": "Модернизация завершена", "barrage": "Предупреждение о залпе",
	"orbital": "Предупреждение об орбитальном ударе", "storm": "Приближение песчаной бури",
}
const SCORE_LABELS := ["Главное меню", "Затишье", "Начало осады", "Массовая атака", "Появление сверхтанка", "Критическое состояние", "Поражение"]
const BUG_ACTION_LABELS := ["Призыв", "Ранение", "Гибель", "Атака"]
const RELOAD_LABELS := ["Затворная защёлка", "Извлечение магазина", "Установка магазина", "Движение затвора"]
const SURFACES := ["песок", "бетон", "металл"]
const TURRET_SHARED := [&"servo_start", &"servo_stop", &"turret_reload", &"turret_seat", &"turret_empty", &"casing",
	&"machine_break", &"structure_crack", &"work_done"]
const BUG_SHARED := [&"bug_step_sand", &"bug_step_hard", &"bug_step_heavy", &"bug_armor", &"bug_flesh", &"bug_organ",
	&"bug_bite", &"bug_body", &"wing_lift", &"wing_fall", &"impact_metal", &"impact_concrete"]

class Entry:
	var id: StringName
	var category: StringName
	var related: Array = []
	var label: String
	var kind := Kind.EFFECT
	var cue: Catalog.Cue
	var index := -1

	func has_layers() -> bool:
		return not cue.middle.is_empty()

	func files() -> Array:
		return cue.clips + cue.middle + cue.far

	func parameters() -> Dictionary:
		var values := cue.parameters()
		if cue.radius <= 0.0:
			for key in ["near_distance", "radius", "attenuation"]:
				values.erase(key)
		if not has_layers():
			for key in ["near_db", "mid_db", "far_db"]:
				values.erase(key)
		if kind != Kind.EFFECT:
			values.erase("spread")
			values.erase("limit")
			if kind == Kind.MUSIC or kind == Kind.WEATHER:
				values.erase("priority")
			if kind == Kind.WEATHER:
				values.erase("interval")
		return values

static func enabled() -> bool:
	return OS.is_debug_build() or OS.get_cmdline_user_args().has("--audio-dev")

static func announcement_id(id: StringName) -> StringName:
	return StringName("announcement/" + str(id))

static func weather_id(index: int) -> StringName:
	return StringName("weather/" + Catalog.WEATHER[index].get_basename())

static func build(catalog := Catalog.build()) -> Dictionary:
	var entries := {}
	var metadata := {}
	for category: StringName in LABELS:
		for id: String in LABELS[category]:
			metadata[StringName(id)] = [category, LABELS[category][id]]
	for index in Catalog.BUG_KINDS.size():
		var species: StringName = Catalog.BUG_KINDS[index]
		var category := &"ground" if species == &"climber" else species
		var title: String = "Лазающий жук" if species == &"climber" else CATEGORIES[category]
		for action in Catalog.BUG_ACTIONS.size():
			metadata[StringName("bug_%s_%s" % [species, Catalog.BUG_ACTIONS[action]])] = [category, "%s · %s" % [title, BUG_ACTION_LABELS[action].to_lower()]]
	for index in Catalog.STEPS.size():
		for action: String in ["step", "land", "remote_step"]:
			var title: String = {"step": "Шаги", "land": "Приземление", "remote_step": "Шаги другого игрока"}[action]
			metadata[StringName("%s_%s" % [action, Catalog.STEPS[index]])] = [&"player", "%s · %s" % [title, SURFACES[index]]]
	for index in Catalog.RELOAD.size():
		for prefix: String in ["reload_", "remote_reload_"]:
			var title := "Перезарядка" if prefix == "reload_" else "Чужая перезарядка"
			metadata[StringName(prefix + Catalog.RELOAD[index])] = [&"player", "%s · %s" % [title, RELOAD_LABELS[index].to_lower()]]
	for id: StringName in catalog:
		var info: Array = metadata.get(id, [&"combat", "Звуковое событие"])
		var entry := _entry(id, info[0], info[1], catalog[id])
		if id in TURRET_SHARED:
			entry.related.assign(TURRETS)
		if id in BUG_SHARED:
			entry.related.append_array(BUGS)
		match id:
			&"servo_heavy": entry.related.append(&"t4")
			&"machine_break": entry.related.append_array([&"drone", &"engineer"])
			&"drone_depart", &"drone_land": entry.related.append(&"engineer")
			&"work_done": entry.related.append(&"engineer")
		entries[id] = entry
	for alert: StringName in Catalog.ALERTS:
		var id := announcement_id(alert)
		var cue := _aux_cue(Mix.VOICE, ["voice_%s.wav" % alert], -6.0)
		cue.priority = Catalog.ALERTS[alert][0]
		cue.interval = Catalog.ALERTS[alert][1]
		entries[id] = _entry(id, &"voice", ALERT_LABELS.get(str(alert), "Голосовое оповещение"), cue, Kind.ANNOUNCEMENT)
	for index in Catalog.WEATHER.size():
		var id := weather_id(index)
		var cue := _aux_cue(Mix.AMBIENCE, [Catalog.WEATHER[index]], linear_to_db(Catalog.WEATHER_AMPLITUDE[index]))
		cue.looped = true
		entries[id] = _entry(id, &"environment", WEATHER_LABELS[index], cue, Kind.WEATHER, index)
	for index in Score.CUES.size():
		var id := Score.event_id(index)
		var cue := _aux_cue(Mix.MUSIC, [Score.file_for(index, 0), Score.file_for(index, 1)], Score.LEVELS[index])
		cue.interval = Score.PAUSES[index] if is_finite(Score.PAUSES[index]) else 0.0
		entries[id] = _entry(id, &"music", SCORE_LABELS[index], cue, Kind.MUSIC, index)
	return entries

static func _entry(id: StringName, category: StringName, label: String, cue: Catalog.Cue, kind := Kind.EFFECT, index := -1) -> Entry:
	var entry := Entry.new()
	entry.id = id
	entry.category = category
	entry.label = label
	entry.cue = cue
	entry.kind = kind
	entry.index = index
	return entry

static func _aux_cue(bus: StringName, files: Array, gain: float) -> Catalog.Cue:
	var cue := Catalog.Cue.new()
	cue.bus = bus
	cue.clips = files
	cue.gain_db = gain
	cue.limit = 1
	return cue
