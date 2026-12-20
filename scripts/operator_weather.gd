extends RefCounted

const Config := preload("res://scripts/operator_config.gd")
const DIRECTIONS := [Vector3.ZERO, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]
var label := ""
var sheltered := false
var _sample := 0.
var _confirm := 0.
var _elapsed := 0.
var _active := false


func reset() -> void:
	label = ""
	_active = false
	sheltered = false
	_sample = 0.
	_confirm = 0.
	_elapsed = 0.


func roof(player: CharacterBody3D) -> bool:
	# Use the actual head and shoulder footprint, including in an observation
	# session. A single cable crossing the head covers at most three probes.
	var head: Vector3 = player.global_position + Vector3.UP * player.eye.position.y
	var covered := 0
	for direction: Vector3 in DIRECTIONS:
		var at := head + direction * Config.SHELTER_RADIUS
		var hit := AsterArt.ray(player.get_world_3d(), at, at + Vector3.UP * Config.SHELTER_CEILING,
			AsterArt.SOLID | AsterArt.ACCESS)
		if not hit.is_empty() and absf(hit.normal.y) > .4:
			covered += 1
	return covered >= 4


func tick(player: CharacterBody3D, delta: float, storm: bool) -> void:
	if not storm or not player.alive:
		if _active:
			reset()
		return
	if player.operator_tuning.upgrade_level(AsterPlayerTuning.Path.STORM) > 0:
		_active = true
		_elapsed = 0.
		label = "БУРЯ · ГЕРМОКОМПЛЕКТ"
		return
	_sample -= delta
	if _sample <= 0.:
		var inside := roof(player)
		_confirm = _confirm + Config.SHELTER_PROBE if inside != sheltered else 0.
		if not _active or _confirm >= Config.SHELTER_CONFIRM:
			sheltered = inside
			_confirm = 0.
		_sample = Config.SHELTER_PROBE
		_active = true
	if sheltered:
		label = "БУРЯ · УКРЫТИЕ"
		_elapsed = 0.
		return
	label = "БУРЯ · −%d ОЗ/С" % roundi(Config.STORM_DAMAGE / Config.STORM_TICK)
	_elapsed += delta
	if _elapsed >= Config.STORM_TICK:
		_elapsed -= Config.STORM_TICK
		player.damage(Config.STORM_DAMAGE, INF)
