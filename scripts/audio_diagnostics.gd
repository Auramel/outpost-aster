class_name AsterAudioDiagnostics
extends RefCounted

const Review = preload("res://scripts/audio_review_catalog.gd")
const Mix = preload("res://scripts/audio_mix.gd")
const REASONS := {
	&"distance": "За пределами слышимости", &"aggregation": "Объединение дальних событий",
	&"interval": "Интервал повторения", &"limit": "Лимит экземпляров", &"priority": "Приоритет / заполнение пула",
	&"replaced": "Источник вытеснен", &"filter": "Отладочное отключение", &"bus": "Шина отключена",
	&"resource": "Отсутствует ресурс", &"inactive": "Партия приостановлена или завершена",
	&"announcement": "Очередь оповещений", &"loop_limit": "Лимит подвижных источников",
}
const BANDS := ["Ближний", "Средний", "Дальний"]

var entries: Dictionary
var muted_categories := {}
var muted_events := {}
var solo := &""
var reasons := {}
var last_rejected := {}
var peaks := {}
var discarded := 0

func _init(registry: Dictionary) -> void:
	entries = registry

func allowed(id: StringName, origin: Object = null) -> bool:
	if muted_events.has(id):
		return false
	if solo == &"" and muted_categories.is_empty():
		return true
	var category := category_for(id, origin)
	return category == solo if solo != &"" else not muted_categories.has(category)

func category_for(id: StringName, origin: Object = null) -> StringName:
	var entry: Review.Entry = entries.get(id)
	if entry == null:
		return &"combat"
	if not is_instance_valid(origin):
		return entry.category
	var family := &""
	if id in Review.TURRET_SHARED or id in [&"servo_heavy", &"pass_round", &"pass_shell"]:
		if origin is AsterTurret:
			family = Review.TURRETS[origin.tuning.type]
		elif origin is AsterDreadnought:
			family = &"t5"
		elif origin is AsterPlayer:
			family = &"player"
	if id in Review.BUG_SHARED and origin is AsterBug:
		family = StringName(Review.Catalog.BUG_KINDS[origin.kind])
		if family == &"climber":
			family = &"ground"
	if id in [&"drone_depart", &"drone_land", &"machine_break", &"work_done"] and origin is AsterEngineer:
		family = &"engineer"
	if id == &"machine_break" and origin is AsterAmmoDrone:
		family = &"drone"
	if id in [&"structure_break", &"structure_crack"] and origin is AsterStructure and (origin.is_gate or origin.is_core):
		family = &"gate"
	return family if family != &"" else entry.category

func reject(id: StringName, reason: StringName) -> void:
	discarded += 1
	reasons[reason] = int(reasons.get(reason, 0)) + 1
	last_rejected[reason] = id

func reset_counters() -> void:
	discarded = 0
	reasons.clear()
	last_rejected.clear()
	peaks.clear()

func snapshot(sound: Node) -> Dictionary:
	var active: Array[Dictionary] = []
	var totals := {}
	var listener: Vector3 = sound.listener_position()
	for pool: Array in [sound._world, sound._local, sound._loops]:
		for slot in pool:
			var voice: Node = slot.world if slot.world != null else slot.local
			if not voice.playing:
				continue
			var origin := _origin(slot.origin_id if slot.emitter == 0 else slot.emitter >> 3)
			var point: Vector3 = slot.point if slot.world != null else Vector3.INF
			_add(active, totals, slot.id, voice, listener, point, origin, slot.band, slot.cue.priority, slot.occlusion)
	for index in sound._weather.size():
		var voice: AudioStreamPlayer = sound._weather[index]
		if voice.playing:
			_add(active, totals, Review.weather_id(index), voice, listener)
	if sound._command.playing and sound._command_current != null:
		_add(active, totals, Review.announcement_id(sound._command_current.id), sound._command, listener,
			Vector3.INF, null, -1, sound._command_current.priority)
	for index in sound.score._deck.size():
		var voice: AudioStreamPlayer = sound.score._deck[index]
		if voice.playing:
			_add(active, totals, sound.score.deck_events[index], voice, listener)
	var meters: Array[Dictionary] = []
	for index in AudioServer.bus_count:
		var bus := AudioServer.get_bus_name(index)
		var left := AudioServer.get_bus_peak_volume_left_db(index, 0)
		var right := AudioServer.get_bus_peak_volume_right_db(index, 0)
		var peak := maxf(maxf(left, right), peaks.get(bus, -200.0))
		peaks[bus] = peak
		meters.append({"bus": bus, "left": left, "right": right, "peak": peak, "clip": peak >= 0.0})
	return {"active": active, "categories": totals, "meters": meters, "discarded": discarded,
		"reasons": reasons.duplicate(), "last_rejected": last_rejected.duplicate()}

func _add(active: Array[Dictionary], totals: Dictionary, id: StringName, voice: Node, listener: Vector3,
		point := Vector3.INF, origin: Object = null, band := -1, priority := -1.0, occlusion := 0.0) -> void:
	var category := category_for(id, origin)
	var entry: Review.Entry = entries.get(id)
	var source: String = Review.CATEGORIES[category]
	if origin != null:
		source += " #%d" % origin.get_instance_id()
	var distance := -1.0
	if point.is_finite() and listener.is_finite():
		distance = listener.distance_to(point)
		source += " · %.1f / %.1f / %.1f" % [point.x, point.y, point.z]
	var routed: StringName = voice.bus
	var gain := float(voice.volume_db) + _bus_gain(routed)
	active.append({"id": id, "title": entry.label if entry != null else str(id), "category": category, "source": source,
		"distance": distance, "gain_db": gain, "band": band, "priority": priority if priority >= 0.0 else (entry.cue.priority if entry != null else 0.0),
		"bus": routed, "occlusion": occlusion})
	totals[category] = int(totals.get(category, 0)) + 1

static func _bus_gain(bus: StringName) -> float:
	var gain := 0.0
	for _hop in AudioServer.bus_count:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			return gain
		if AudioServer.is_bus_mute(index):
			return -INF
		gain += AudioServer.get_bus_volume_db(index)
		if index == 0:
			return gain
		bus = AudioServer.get_bus_send(index)
	return gain

static func _origin(id: int) -> Object:
	return instance_from_id(id) if id > 0 and is_instance_id_valid(id) else null
