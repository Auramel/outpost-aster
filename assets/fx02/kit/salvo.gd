## One per live T2/T3. It listens to confirmed shots and cannot fire.
## Inject the game's FX01 Burst and Heat scripts. No dependencies on game paths.
extends RefCounted

const T2_MASK := preload("masks/t2.tres")
const T3_MASKS := [
	preload("masks/t3_left_lower.tres"), preload("masks/t3_left_upper.tres"),
	preload("masks/t3_right_lower.tres"), preload("masks/t3_right_upper.tres")
]
const HEAT_RANGE := 24.0
const GAS_RANGE_SQ := 19.0 * 19.0

var gauss: bool
var last_bore := -1
var variant := 0
var heat := PackedFloat64Array()
var idle := PackedFloat64Array()
var _pending := false
var _probe: RefCounted
var _skins: Array[RefCounted] = []
var _permitted := true
var _gain := 1.0

func _init(is_gauss: bool, burst: Script, phase := 1) -> void:
	gauss = is_gauss
	heat.resize(1 if gauss else 4)
	idle.resize(heat.size())
	idle.fill(60.0)
	# Shares the game's local variant sequence and per-mount gas throttling.
	# The probe is NOT the heat model. Each physical tube has its own value.
	_probe = burst.Barrel.new(true, phase)

## Use the exact MeshInstance3D returned by AsterTurretMeshes.attach.
func mount(heat_script: Script, left_or_carriage: MeshInstance3D, right: MeshInstance3D = null) -> void:
	assert(_skins.is_empty() and left_or_carriage != null and (gauss or right != null))
	heat_script.prepare()
	for i in heat.size():
		var skin: RefCounted = heat_script.new()
		skin.mount(left_or_carriage if i < 2 else right, T2_MASK if gauss else T3_MASKS[i])
		skin.piece.name = "Fx02Tint%d" % i
		skin.piece.visibility_range_end = HEAT_RANGE
		_skins.append(skin)
		_apply(i)

static func bore_index(is_gauss: bool, final_side: float, shots_before: int) -> int:
	# Same order as AsterDragonflyKit.muzzle. Never read the ballistic row (%3).
	if is_gauss:
		return 0
	return (0 if final_side < 0.0 else 2) + ((shots_before >> 1) & 1)

## Call once after clearance selects final_side, BEFORE shots_fired increments.
func fired(final_side: float, shots_before: int) -> int:
	last_bore = bore_index(gauss, final_side, shots_before)
	_probe.fired()
	variant = _probe.variant
	idle[last_bore] = 0.0
	heat[last_bore] = minf(1.0, heat[last_bore] + (.23 if gauss else .052))
	_pending = true
	_apply(last_bore)
	return last_bore

## Call in turret.tick, before any early return. Never defer a denied gas request.
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	_pending = false
	if last_bore == -1:
		return
	_probe.tick(delta)
	for i in heat.size():
		if heat[i] <= 0.0:
			continue
		var previous := idle[i]
		idle[i] += delta
		var elapsed := maxf(0.0, idle[i] - maxf(previous, .70 if gauss else .34))
		if elapsed <= 0.0:
			continue
		heat[i] = maxf(0.0, heat[i] - elapsed / (11.0 if gauss else 8.0))
		_apply(i)

## Pass the EXISTING wall budget in AsterEffects. Never tick it again here.
func request_gas(budget: RefCounted, distance_sq: float, visible: bool) -> bool:
	if not _pending:
		return false
	_pending = false
	if not visible or not _permitted or distance_sq > GAS_RANGE_SQ:
		return false
	if gauss:
		return budget.request(true, distance_sq, true)
	return budget.offer(_probe, distance_sq, true)

func set_view(permitted: bool, moonlight: float) -> void:
	var gain := lerpf(.90, 1.0, clampf(moonlight, 0.0, 1.0))
	if _permitted == permitted and is_equal_approx(gain, _gain):
		return
	_gain = gain
	_permitted = permitted
	for i in _skins.size():
		_apply(i)

func _apply(i: int) -> void:
	if not _skins.is_empty():
		_skins[i].update(heat[i] * _gain, _permitted)

## Destruction and match reset only. Reload and upgrade preserve temperature.
func reset() -> void:
	last_bore = -1
	_pending = false
	_probe.reset()
	idle.fill(60.0)
	heat.fill(0.0)
	for i in _skins.size():
		_apply(i)
