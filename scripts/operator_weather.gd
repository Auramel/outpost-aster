extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const DIRECTIONS := [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
# Exterior deposits survive the weather event. Moisture forms inside.
var deposits := Vector3.ZERO
var residual := Vector3.ZERO
var condensation := 0.0
var wipe := 0.0
var stroke := preload("res://scripts/visor_stroke.gd").new()
var _exposed := false
var label := ""
var sheltered := false
var _sample := 0.
var _confirm := 0.
var _active := false


func reset_lens() -> void:
	stroke.reset()
	deposits = Vector3.ZERO
	residual = Vector3.ZERO
	condensation = 0.0
	wipe = 0.0
	_sample = 0.
	_exposed = false


func soil(load_delta: Vector3) -> void:
	var total := deposits + load_delta
	deposits = total.min(Vector3.ONE)
	# If the untouched rim has saturated, a newly swept column can still
	# collect dust or droplets. Carry that excess without another texture.
	if stroke.image != null:
		stroke.overflow += total - deposits


func wipe_lens(progress: float) -> void:
	var next := clampf(progress, 0.0, 1.0)
	stroke.advance(wipe, next, deposits)
	wipe = next
	if wipe == 1.0:
		stroke.finish(deposits)
		residual = (residual + deposits).min(Vector3.ONE) * .78
		deposits = Vector3.ZERO
		wipe = 0.0


func _exposure(player: CharacterBody3D, delta: float, storm: bool) -> void:
	var breath: float = player.effort.breath
	condensation = move_toward(condensation, breath, delta * (.20 if breath > condensation else .13))
	if not storm:
		return
	_sample -= delta
	if _sample <= 0.:
		# One probe feeds the lens immediately. Confirm a change of cover
		# before switching the HUD and damage together at the roof edge.
		var inside := roof(player)
		_exposed = not inside
		_confirm = _confirm + Config.SHELTER_PROBE if inside != sheltered else 0.
		if not _active or _confirm >= Config.SHELTER_CONFIRM:
			sheltered = inside
			label = "БУРЯ · УКРЫТИЕ" if sheltered else "БУРЯ · −%d ОЗ/МИН" % roundi(Config.STORM_DPS * 60.)
			_confirm = 0.
		_sample = Config.SHELTER_PROBE
		_active = true
	if _exposed:
		var facing: float = maxf(0.0, player.eye.global_basis.z.dot(AsterBattleDust.STORM_WIND.normalized()))
		soil(Vector3(delta * player._game.daylight.storm_strength * (.035 + .07 * facing),0.,0.))


func reset() -> void:
	label = ""
	_active = false
	sheltered = false
	_sample = 0.
	_confirm = 0.
	_exposed = false


func roof(player: CharacterBody3D) -> bool:
	# Use the actual head and shoulder footprint, including in an observation
	# session. A single cable crossing the head covers at most three probes.
	return roof_at(player, player.eye.position.y)


static func roof_at(player: CharacterBody3D, height: float) -> bool:
	var head: Vector3 = player.global_position + Vector3.UP * height
	var covered := 0
	for direction: Vector3 in DIRECTIONS:
		var at := head + direction * Config.SHELTER_RADIUS
		var hit := AsterArt.ray(player.get_world_3d(), at, at + Vector3.UP * Config.SHELTER_CEILING,
			AsterArt.SOLID | AsterArt.ACCESS)
		if not hit.is_empty() and absf(hit.normal.y) > .4:
			covered += 1
	return covered >= 4


func tick(player: CharacterBody3D, delta: float, storm: bool) -> void:
	if player.alive:
		stroke.time += delta
		_exposure(player, delta, storm)
	if not storm or not player.alive:
		if _active:
			reset()
		return
	if sheltered:
		return
	# Keep fractions across short exposures. Remove numerical dust at whole
	# HP boundaries so ceil(HP) and death agree at 30, 60 and 120 Hz.
	var loss := Config.STORM_DPS * delta
	var remaining: float = player.hp - loss
	var whole := roundf(remaining)
	if absf(remaining - whole) < 1.e-9:
		loss = player.hp - whole
	player.damage(loss, INF, false)
