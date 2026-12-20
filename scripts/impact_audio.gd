class_name AsterImpactAudio
extends AsterSpatialReports

# Bus, gain, unit distance and max 50 ms RMS. Only explicit projectile tags enter here.
const PROFILES := {
	&"F3": [&"Weapon", -13., 7., -14.54],
	&"P8": [&"Weapon", -13., 7., -13.81],
	&"RG4_Hit": [&"Weapon", -14., 10., -14.28],
	&"Grad_Hit": [&"Turrets", -16., 16., -13.14],
	&"Grad_Cluster": [&"Turrets", -16., 16., -13.91],
}
const VOICE_LIMIT := 12
var events: Dictionary[StringName, int] = {}

func _ready() -> void:
	_allocate(VOICE_LIMIT, 2, 4)

func detonation(id: StringName, at: Vector3) -> void:
	events[id] = events.get(id, 0) + 1
	metrics.count(&"events")
	if not can_process():
		metrics.count(&"inactive")
		return
	metrics.count(&"requests")
	if not PROFILES.has(id):
		metrics.count(&"missing")
		return
	var listener := _listener()
	if not listener:
		metrics.count(&"distance")
		return
	var p: Array = PROFILES[id]
	_report(id, id, null, at, listener.global_position, p[0], p[1], p[2], .12, p[3])
