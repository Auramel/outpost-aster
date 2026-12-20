## Visual state per cached weapon. The carbine still uses FX-01's Burst.Barrel.
extends RefCounted

enum Profile { SNIPER, LAUNCHER, LMG, SHOTGUN }
const KEYS := [&"sniper", &"launcher", &"lmg", &"shotgun"]
const LIFE := [.060, .084, .044, .062]
const AIM_LIFE := [.023, .034, .024, .029]
const DOSE := [.39, .58, .027, .31]
const HOLD := [.22, .18, .19, .16]
const COOL := [3.1, 1.65, 8.0, 2.45]
const THROTTLE := [.30, .30, .17, .265]
const SKINS := [[preload("masks/sniper.tres")], [preload("masks/launcher0.tres"), preload("masks/launcher1.tres"), preload("masks/launcher2.tres"), preload("masks/launcher3.tres")], [preload("masks/lmg.tres")], [preload("masks/shotgun.tres")]]
var profile: int
var active_bore := 0
var variant := 0
var aimed := false
var visible := false
var age := INF
var heat := PackedFloat64Array()
var idle := PackedFloat64Array()
var _skins: Array[RefCounted] = []
var _gas_lock := 0.0
var _pending := false
var _permitted := true
var _gain := 1.0

static func supports(id: StringName) -> bool:
	return id in KEYS

func _init(id: StringName) -> void:
	profile = KEYS.find(id)
	assert(profile >= 0, "FX-04 accepts four new firearms only")
	heat.resize(4 if profile == Profile.LAUNCHER else 1)
	idle.resize(heat.size())
	idle.fill(60.0)

## Attach once under the original Body. This follows the RG-4 tilt, not its sliding rear cassette.
func mount(heat_script: Script, body: MeshInstance3D) -> void:
	assert(_skins.is_empty() and body != null)
	heat_script.prepare()
	for i in heat.size():
		var skin: RefCounted = heat_script.new()
		skin.mount(body, SKINS[profile][i])
		skin.piece.name = "Fx04Tint%d" % i
		_skins.append(skin)
		_apply(i)

func lifetime() -> float:
	return AIM_LIFE[profile] if aimed else LIFE[profile]

## Call once after the game actually spends one round. Nine pellets share this event.
func fired(channel: int, sight: bool, show_flash: bool) -> void:
	assert(channel >= 0 and channel < heat.size())
	active_bore = channel
	variant = (variant + 1) & 3
	aimed = sight
	age = 0.0
	visible = show_flash and _permitted
	_pending = visible
	idle[channel] = 0.0
	heat[channel] = minf(1., heat[channel] + float(DOSE[profile]))
	_apply(channel)

## Gas uses the same protected quota as the carbine. A missed puff is never retried.
func request_gas(budget: RefCounted, clear: bool) -> bool:
	if not _pending:
		return false
	_pending = false
	if not clear or not visible or _gas_lock > .00001 or not budget.request(false, 0.0, true):
		return false
	_gas_lock = maxf(THROTTLE[profile], .26 if aimed else 0.)
	return true

func tick(delta: float) -> void:
	if delta <= 0.:
		return
	_pending = false
	age += delta
	if age >= lifetime():
		visible = false
	_gas_lock = maxf(0., _gas_lock - delta)
	for i in heat.size():
		if heat[i] > 0.:
			var before := idle[i]
			idle[i] += delta
			var elapsed := maxf(0., idle[i] - maxf(before, HOLD[profile]))
			heat[i] = maxf(0., heat[i] - elapsed / float(COOL[profile]))
			_apply(i)

func set_view(permitted: bool, moonlight: float) -> void:
	var gain := lerpf(.94, 1., clampf(moonlight, 0., 1.))
	if permitted == _permitted and is_equal_approx(gain, _gain):
		return
	_permitted = permitted
	_gain = gain
	if not permitted:
		cancel()
	for i in heat.size():
		_apply(i)

func _apply(i: int) -> void:
	if not _skins.is_empty():
		_skins[i].update(heat[i] * _gain, _permitted)

## Stow or obstruction cancels light and pending gas, never the metal temperature.
func cancel() -> void:
	_pending = false
	visible = false
	age = INF

func reset() -> void:
	cancel()
	active_bore = 0
	variant = 0
	_gas_lock = 0.
	heat.fill(0.)
	idle.fill(60.)
	for i in heat.size():
		_apply(i)
