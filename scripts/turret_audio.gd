class_name AsterTurretAudio
extends AsterSpatialReports

const VOICE_LIMIT := 48
const HORDE_EXTRAS := 4
const LAST_PLAYED := &"aster_turret_last_played"
const BUS := &"Turrets"
const REMOTE_REPEAT_DISTANCE := 26.0
const FAMILY := [&"T1", &"T2", &"T3", &"Grad", &"T5"]
const LEVEL_DB := [-17., -18., -16., -16., -16.]
const UNIT_DISTANCE := [18., 27., 21., 24., 33.]
const MAX_DISTANCE := [110., 160., 135., 170., 230.]
const REMOTE_INTERVAL_MS := [120, 0, 90, 0, 0]
# Loudest near 50 ms RMS, 1 ms stride. Used for priority, never as a gain.
const REPORT_RMS_DB := [-16.92, -10.68, -20.41, -11.86, -10.29]
const ATTACK_SECONDS := [.045, .11, .034, .11, .21]
const CUES := [&"t1_shot", &"t2_shot", &"t3_shot", &"t4_launch", &"t5_salvo"]
const STINGER_TAIL_DB := 3.
const DREADNOUGHT_TAIL_DB := 5.
const CASE_DISTANCE := 11.
const CASE_GAP_MS := 130
var _last_case := -CASE_GAP_MS

func _spare() -> Voice:
	# Leave already playing layers intact when the horde crosses the threshold.
	if acoustics and acoustics.dense_horde and _extras >= HORDE_EXTRAS:
		return null
	return super._spare()

func _ready() -> void:
	_allocate(VOICE_LIMIT, 5, 12)

func play_shot(type: int, source: Node3D, at: Vector3) -> void:
	metrics.count(&"events")
	if not can_process():
		return
	metrics.count(&"requests")
	if not is_instance_valid(source) or type < 0 or type >= FAMILY.size():
		metrics.count(&"missing")
		return
	var listener := _listener()
	if not listener or listener.global_position.distance_squared_to(at) >= MAX_DISTANCE[type] ** 2:
		metrics.count(&"distance")
		return
	var ear := listener.global_position
	var now := Time.get_ticks_msec()
	var interval: int = REMOTE_INTERVAL_MS[type]
	if interval > 0 and ear.distance_squared_to(at) > REMOTE_REPEAT_DISTANCE ** 2 \
			and now - int(source.get_meta(LAST_PLAYED, -interval)) < interval:
		metrics.count(&"rate")
		return
	if _report(FAMILY[type], CUES[type], source, at, ear, BUS, LEVEL_DB[type], UNIT_DISTANCE[type],
			ATTACK_SECONDS[type], REPORT_RMS_DB[type], _tail_reduction(type)):
		source.set_meta(LAST_PLAYED, now)

static func _tail_reduction(type: int) -> float:
	match type:
		AsterTurretTuning.Type.STINGER: return STINGER_TAIL_DB
		AsterTurretTuning.Type.DREADNOUGHT: return DREADNOUGHT_TAIL_DB
	return 0.

func case_hit(id: StringName, at: Vector3, hard: bool) -> void:
	metrics.count(&"case_events")
	if not hard or not can_process():
		metrics.count(&"case_surface" if not hard else &"case_inactive")
		return
	var listener := _listener()
	if not listener or listener.global_position.distance_squared_to(at) >= CASE_DISTANCE ** 2:
		metrics.count(&"case_distance")
		return
	var now := Time.get_ticks_msec()
	if now - _last_case < CASE_GAP_MS:
		metrics.count(&"case_rate")
		return
	# A case can touch the deck long after the last report released its voices.
	var slot := _spare()
	if not slot:
		metrics.count(&"case_pool")
		return
	var clips: Array = Bank.ACTIONS[id][&"case"]
	var index := _index(id, clips.size(), null)
	_start(slot, &"case_started", clips[index], id, null, at, BUS, -14., 3., CASE_DISTANCE)
	_last_case = now
