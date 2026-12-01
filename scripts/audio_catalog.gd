class_name AsterAudioCatalog
extends RefCounted

const Mix = preload("res://scripts/audio_mix.gd")
const BANK := "res://assets/audio/bank/"
const TURRET_FIRE := [&"t1_fire", &"t2_fire", &"t3_fire", &"t4_fire", &"t5_fire"]
const TURRET_SERVOS := [&"servo_light", &"servo_heavy", &"servo_air", &"servo_heavy", &"servo_battery"]
const BUG_KINDS := ["ground", "climber", "flyer", "tank", "catapult", "kamikaze", "transporter", "ram", "shooter", "supertank"]
const BUG_ACTIONS := ["call", "hurt", "death", "attack"]
const WINGS := {2: &"wing_flyer", 5: &"wing_kamikaze", 6: &"wing_transporter"}
const PAYLOAD := [&"", &"incendiary_impact", &"piercing_impact", &"fragmentation_impact", &"cluster_impact"]
const STEPS := ["sand", "concrete", "deck"]
const RELOAD := ["catch", "mag_out", "mag_in", "action"]
const WEATHER := ["canyon_wind.ogg", "canyon_day.ogg", "canyon_night.ogg", "storm_wind.ogg", "storm_grit.ogg"]
const WEATHER_AMPLITUDE := [0.105, 0.074, 0.085, 0.27, 0.10]
const ALERTS := {
	&"contact": [3, 42.0], &"heavy": [4, 45.0], &"supertank": [8, 90.0],
	&"perimeter": [7, 45.0], &"gate": [10, 55.0], &"low_ammo": [5, 65.0],
	&"supply": [4, 24.0], &"upgrade": [2, 20.0], &"barrage": [9, 6.0],
	&"orbital": [10, 6.0], &"storm": [6, 55.0],
}

class Cue:
	var bus: StringName
	var clips: Array
	var middle: Array = []
	var far: Array = []
	var radius: float
	var gain_db: float
	var priority: float
	var limit: int
	var interval: float
	var spread: float
	var pitch := 1.0
	var near_distance := 0.0
	var attenuation := 1.0
	var layer_db := Vector3.ZERO
	var looped := false
	var directional := false

	func parameters() -> Dictionary:
		return {"gain_db": gain_db, "pitch": pitch, "spread": spread,
			"near_distance": near_distance, "radius": radius, "attenuation": attenuation,
			"near_db": layer_db.x, "mid_db": layer_db.y, "far_db": layer_db.z,
			"priority": priority, "limit": limit, "interval": interval}

	func with_parameters(values: Dictionary) -> Cue:
		var result := Cue.new()
		result.bus = bus
		result.clips = clips
		result.middle = middle
		result.far = far
		result.directional = directional
		result.looped = looped
		result.gain_db = values.get("gain_db", gain_db)
		result.pitch = values.get("pitch", pitch)
		result.spread = values.get("spread", spread)
		result.near_distance = values.get("near_distance", near_distance)
		result.radius = values.get("radius", radius)
		result.attenuation = values.get("attenuation", attenuation)
		result.layer_db = Vector3(values.get("near_db", layer_db.x), values.get("mid_db", layer_db.y), values.get("far_db", layer_db.z))
		result.priority = values.get("priority", priority)
		result.limit = values.get("limit", limit)
		result.interval = values.get("interval", interval)
		return result

static func build() -> Dictionary:
	var events := {}
	_register(events, &"rifle_local", Mix.WEAPONS, variants("rifle_near", 4), 0.0, -9.0, 9.0, 4, 0.03, 0.025)
	_weapon(events, &"rifle_remote", "rifle", 4, 120.0, -10.0, 7.0, 3, 0.025)
	_weapon(events, &"t1_fire", "t1", 4, 140.0, -12.0, 6.0, 5, 0.045)
	_weapon(events, &"t2_fire", "t2", 3, 190.0, -7.0, 8.0, 4, 0.06)
	_weapon(events, &"t3_fire", "t3", 4, 155.0, -12.0, 6.0, 5, 0.035)
	_weapon(events, &"t4_fire", "t4", 3, 157.0, -9.0, 7.0, 3, 0.06)
	_weapon(events, &"t5_fire", "t5", 3, 260.0, -6.0, 10.0, 3, 0.11, Mix.BARRAGE)
	_weapon(events, &"t5_salvo", "battery", 2, 290.0, -5.0, 12.0, 2, 0.40, Mix.BARRAGE)
	_weapon(events, &"rocket_impact", "blast", 3, 180.0, -8.0, 8.0, 4, 0.12)
	_weapon(events, &"shell_impact", "shell_blast", 3, 255.0, -8.0, 10.0, 4, 0.19, Mix.BARRAGE)
	_weapon(events, &"orbital_impact", "orbital_blast", 2, 310.0, -6.0, 12.0, 2, 0.50)
	for index in range(1, PAYLOAD.size()):
		_register(events, PAYLOAD[index], Mix.WEAPONS, variants(str(PAYLOAD[index]), 2), 90.0, -14.0, 5.0, 3, 0.13)
	for row in [
		[&"casing", "casing", 4, 11., -27., 2., 2, 0.12],
		[&"impact_sand", "impact_sand", 3, 30., -16., 3., 3, 0.09],
		[&"impact_concrete", "impact_concrete", 3, 34., -15., 4., 3, 0.08],
		[&"impact_metal", "impact_metal", 3, 39., -14., 4., 3, 0.08],
		[&"pass_round", "pass_round", 2, 14., -13., 7., 2, 0.32],
		[&"pass_shell", "pass_shell", 2, 42., -12., 8., 2, 0.30],
	]:
		_simple(events, Mix.WEAPONS, row)
	_loop(events, &"rocket_flight", Mix.WEAPONS, "rocket_flight", 100.0, -13.0, 6.5)
	for row in [
		[&"servo_start", "servo_start", 2, 29., -18., 3., 3, 0.12],
		[&"servo_stop", "servo_stop", 2, 30., -17., 3., 3, 0.12],
		[&"turret_seat", "turret_seat", 2, 37., -12., 5., 3, 0.10],
		[&"turret_reload", "turret_reload", 2, 34., -13., 4., 3, 0.15],
		[&"turret_empty", "turret_empty", 2, 30., -14., 5., 3, 0.20],
		[&"machine_break", "machine_break", 3, 76., -10., 7., 3, 0.15],
		[&"structure_break", "structure_break", 2, 85., -9., 8., 3, 0.13],
		[&"structure_crack", "structure_crack", 3, 43., -12., 6., 3, 0.15],
		[&"work_done", "work_done", 2, 43., -13., 5., 3, 0.18],
		[&"drone_depart", "drone_depart", 2, 38., -16., 4., 3, 0.15],
		[&"drone_land", "drone_land", 2, 37., -13., 4., 3, 0.15],
		[&"drone_load", "drone_load", 2, 34., -15., 4., 3, 0.14],
		[&"gate_start", "gate_start", 2, 73., -11., 6., 2, 0.20],
		[&"gate_stop", "gate_stop", 2, 73., -11., 6., 2, 0.20],
		[&"lift_start", "servo_start", 2, 40., -14., 4., 2, 0.15],
		[&"lift_stop", "servo_stop", 2, 40., -13., 4., 2, 0.15],
		[&"cargo_land", "cargo_land", 2, 125., -10., 7., 3, 0.35],
		[&"siren", "siren", 1, 150., -13., 9., 2, 1.50],
		[&"orbital_pass", "orbital_pass", 1, 195., -11., 9., 2, 0.50],
	]:
		_simple(events, Mix.MACHINES, row)
	for row in [
		[&"servo_light", "servo_light", 25., -23., 2.8], [&"servo_heavy", "servo_heavy", 38., -19., 3.2],
		[&"servo_air", "servo_air", 28., -22., 3.], [&"servo_battery", "servo_battery", 90., -15., 5.5],
		[&"drone_flight", "drone_flight", 45., -17., 4.5], [&"engineer_flight", "engineer_flight", 43., -16., 4.5],
		[&"gate_motor", "gate_motor", 65., -13., 5.8], [&"lift_motor", "lift_motor", 35., -17., 4.2],
		[&"engineer_tool", "engineer_tool", 22., -19., 3.8], [&"cargo_flight", "cargo_flight", 145., -13., 5.5],
		[&"vent", "vent", 19., -23., 2.5],
	]:
		_loop(events, row[0], Mix.MACHINES, row[1], row[2], row[3], row[4])
	for row in [
		[&"wing_flyer", "wing_flyer", 35., -17., 4.2], [&"wing_kamikaze", "wing_kamikaze", 52., -14., 7.5],
		[&"wing_transporter", "wing_transporter", 53., -14., 5.6], [&"rock_flight", "rock_flight", 32., -15., 5.5],
	]:
		_loop(events, row[0], Mix.CREATURES, row[1], row[2], row[3], row[4])
	for i in range(BUG_KINDS.size()):
		var kind: String = BUG_KINDS[i]
		var heavy := i == 3 or i == 7 or i == 9
		for action in range(BUG_ACTIONS.size()):
			var name := "bug_%s_%s" % [kind, BUG_ACTIONS[action]]
			_register(events, StringName(name), Mix.CREATURES, variants(name, 2), 57.0 if heavy else 39.0,
				[-16.0, -16.0, -15.0, -13.0][action] + (2.0 if heavy else 0.0),
				[4.0, 5.0, 5.6, 7.0][action], 2 if heavy else 3, [0.65, 0.12, 0.20, 0.21][action], 0.035)
	for row in [
		[&"bug_step_sand", "bug_step_sand", 4, 20., -23., 2., 4, 0.07],
		[&"bug_step_hard", "bug_step_hard", 4, 21., -23., 2., 4, 0.07],
		[&"bug_step_heavy", "bug_step_heavy", 4, 39., -13., 4., 4, 0.10],
		[&"bug_armor", "bug_armor", 3, 43., -12., 6., 4, 0.09],
		[&"bug_flesh", "bug_flesh", 3, 35., -13., 5., 4, 0.09],
		[&"bug_organ", "bug_organ", 3, 46., -10., 7., 3, 0.13],
		[&"bug_bite", "bug_bite", 3, 32., -13., 8., 3, 0.15],
		[&"wing_lift", "wing_lift", 2, 38., -16., 4., 3, 0.18],
		[&"wing_fall", "wing_fall", 2, 41., -13., 6., 3, 0.18],
		[&"rock_pickup", "rock_pickup", 2, 49., -15., 5., 2, 0.23],
		[&"rock_throw", "rock_throw", 2, 59., -13., 6., 2, 0.18],
		[&"rock_impact", "rock_impact", 3, 71., -10., 7., 3, 0.14],
		[&"bug_body", "bug_body", 3, 46., -16., 5., 3, 0.13],
		[&"quill_pass", "quill_pass", 2, 22., -14., 7., 2, 0.16],
		[&"quill_shot", "quill_shot", 3, 55., -13., 6., 3, 0.11],
		[&"quill_impact", "quill_impact", 3, 39., -13., 6., 3, 0.09],
		[&"carry_grab", "carry_grab", 2, 46., -12., 6., 3, 0.19],
		[&"carry_drop", "carry_drop", 2, 49., -12., 6., 3, 0.19],
		[&"ram_hit", "ram_hit", 3, 77., -8., 8., 3, 0.14],
		[&"kamikaze_blast", "kamikaze_blast", 3, 110., -8., 9., 3, 0.18],
	]:
		_simple(events, Mix.CREATURES, row)
	for row in [
		[&"player_jump", "player_jump", 2, -17., 5., 0.12], [&"player_fall", "player_fall", 2, -19., 5., 0.20],
		[&"gear", "gear", 3, -23., 3., 0.19], [&"breath", "breath", 4, -19., 5., 0.66],
		[&"empty", "empty", 2, -13., 8., 0.09], [&"player_hurt", "player_hurt", 3, -10., 10., 0.16],
		[&"player_death", "player_death", 2, -7., 10., 0.35], [&"player_heal", "player_heal", 2, -17., 6., 1.0],
		[&"player_respawn", "player_respawn", 1, -12., 9., 1.0], [&"repair", "repair", 2, -19., 5., 0.24],
	]:
		_register(events, row[0], Mix.WEAPONS if row[0] == &"empty" else Mix.MACHINES,
			variants(row[1], row[2]), 0.0, row[3], row[4], 2, row[5])
	for row in [
		[&"lock", "ui_button", 3], [&"terminal", "ui_terminal", 2], [&"purchase", "ui_purchase", 2],
		[&"error", "ui_error", 2], [&"hit", "ui_hit", 2], [&"upgrade_ui", "ui_upgrade", 2],
		[&"supply_radio", "ui_radio", 2], [&"warning_ui", "ui_warning", 2], [&"barrage_alarm", "siren", 1],
	]:
		_register(events, row[0], Mix.INTERFACE, variants(row[1], row[2]), 0.0, -17.0, 6.0, 2, 0.10)
	for step in STEPS:
		var clips := variants("concrete_step", 6)
		if step != "concrete":
			clips = []
			for index in range(1, 7):
				clips.append("res://assets/audio/steps/%s_%02d.wav" % [step, index])
		_register(events, StringName("remote_step_" + step), Mix.MACHINES, clips, 24.0, -16.0, 4.0, 4, 0.07)
		for action in ["step", "land"]:
			_register(events, StringName("%s_%s" % [action, step]), Mix.MACHINES, clips, 0.0,
				-15.0 if action == "step" else -10.0, 5.0, 2, 0.035)
	for phase in RELOAD:
		_register(events, StringName("reload_" + phase), Mix.WEAPONS, ["res://assets/audio/reload/" + phase + ".wav"],
			0.0, -11.0, 9.0, 2, 0.0, 0.015)
		_register(events, StringName("remote_reload_" + phase), Mix.WEAPONS, ["res://assets/audio/reload/" + phase + ".wav"],
			26.0, -15.0, 5.0, 3, 0.08, 0.035)
	return events

static func variants(stem: String, count: int) -> Array:
	var files := []
	for index in range(1, count + 1):
		files.append("%s_%02d.wav" % [stem, index])
	return files

static func path(file: String) -> String:
	return file if file.begins_with("res://") else BANK + file

static func load_sample(file: String) -> AudioStream:
	if file.is_empty():
		return null
	var resource_path := path(file)
	return load(resource_path) if ResourceLoader.exists(resource_path) else null

static func _register(events: Dictionary, id: StringName, bus: StringName, clips: Array, radius: float,
		gain: float, priority: float, limit: int, interval: float, spread := 0.06) -> Cue:
	var cue := Cue.new()
	cue.bus = bus
	cue.clips = clips
	cue.radius = radius
	cue.gain_db = gain
	cue.priority = priority
	cue.limit = limit
	cue.interval = interval
	cue.spread = spread
	events[id] = cue
	return cue

static func _simple(events: Dictionary, bus: StringName, row: Array) -> void:
	_register(events, row[0], bus, variants(row[1], row[2]), row[3], row[4], row[5], row[6], row[7])

static func _loop(events: Dictionary, id: StringName, bus: StringName, stem: String, radius: float, gain: float, priority: float) -> void:
	var cue := _register(events, id, bus, [stem + ".ogg"], radius, gain, priority, 5, 0.0, 0.0)
	cue.looped = true

static func _weapon(events: Dictionary, id: StringName, stem: String, count: int, radius: float, gain: float,
		priority: float, limit: int, interval: float, bus := Mix.WEAPONS) -> void:
	var cue := _register(events, id, bus, variants(stem + "_near", count), radius, gain, priority, limit, interval, 0.035)
	cue.middle = variants(stem + "_mid", count)
	cue.far = variants(stem + "_far", count)
	cue.directional = true
