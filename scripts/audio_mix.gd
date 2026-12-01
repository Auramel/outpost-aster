class_name AsterAudioMix
extends RefCounted

const MASTER := &"Master"
const WEAPONS := &"Weapons"
const CREATURES := &"Creatures"
const MACHINES := &"Machines"
const AMBIENCE := &"Ambience"
const MUSIC := &"Music"
const VOICE := &"Command Voice"
const INTERFACE := &"Interface"
const BARRAGE := &"Dreadnought"
const CATEGORIES := [WEAPONS, CREATURES, MACHINES, AMBIENCE, MUSIC, VOICE, INTERFACE]
const KEYS := [&"weapons", &"creatures", &"machines", &"ambience", &"music", &"voice", &"interface"]
const TITLES := ["Оружие и турели", "Противники", "Техника и механизмы", "Окружение", "Музыка", "Голосовые оповещения", "Интерфейс"]
const DEFAULTS := [0.85, 0.88, 0.77, 0.74, 0.60, 0.90, 0.85]
const CANYON := {WEAPONS: &"Weapons Canyon", BARRAGE: &"Dreadnought Canyon"}
const ROOMS := {WEAPONS: &"Weapons Interior", MACHINES: &"Machines Interior", CREATURES: &"Creatures Interior"}

static func ensure() -> void:
	if AudioServer.get_bus_index(BARRAGE) >= 0:
		return
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	limiter.release = 0.12
	AudioServer.add_bus_effect(0, limiter)
	for category in CATEGORIES:
		_add_bus(category, MASTER)
	for category: StringName in ROOMS:
		var room := _add_bus(ROOMS[category], category)
		var reverb := AudioEffectReverb.new()
		reverb.predelay_msec = 16.0
		reverb.room_size = 0.47
		reverb.damping = 0.67
		reverb.dry = 0.91
		reverb.wet = 0.16
		AudioServer.add_bus_effect(room, reverb)
	_add_bus(BARRAGE, WEAPONS)
	for category: StringName in CANYON:
		var canyon_bus := _add_bus(CANYON[category], category)
		var reverb := AudioEffectReverb.new()
		reverb.predelay_msec = 79.0
		reverb.room_size = 0.72
		reverb.damping = 0.72
		reverb.dry = 1.0
		reverb.wet = 0.065 if category != BARRAGE else 0.10
		AudioServer.add_bus_effect(canyon_bus, reverb)

static func _add_bus(bus: StringName, parent: StringName) -> int:
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus)
	AudioServer.set_bus_send(index, parent)
	return index

static func route(category: StringName, interior: bool) -> StringName:
	return ROOMS.get(category, category) if interior else CANYON.get(category, category)

static func set_level(bus: StringName, value: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_mute(index, value <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))

static func audible(bus: StringName) -> bool:
	var index := AudioServer.get_bus_index(bus)
	return not AudioServer.is_bus_mute(0) and not AudioServer.is_bus_mute(index) and (
		bus != BARRAGE or not AudioServer.is_bus_mute(AudioServer.get_bus_index(WEAPONS)))
