class_name AsterOrbitalStrike
extends Node3D

const FLIGHT_TIME := 2.6
const SHOT_INTERVAL := 0.075
const BOLT_LENGTH := 21.0
const SPREAD := [Vector2.ZERO, Vector2(-.16, -.12), Vector2(.19, .15), Vector2(.02, -.35),
	Vector2(-.34, .19), Vector2(.39, -.21), Vector2(-.13, .54), Vector2(.36, .48), Vector2(-.42, -.36)]

var game: Node
var cooldown := 0.0
var point := Vector2.INF
var _elapsed := 0.0
var _impacts := PackedVector3Array()
var _bolts: Array[MeshInstance3D] = []
var _next_impact := 0

static func in_map(at: Vector2) -> bool:
	return at.is_finite() and absf(at.x) <= AsterTerrain.ARENA_EDGE 		and at.y >= -AsterTerrain.ARENA_EDGE and at.y <= AsterTerrain.FAR_EDGE

func start(at: Vector2) -> bool:
	if game.daylight.storm_active() or cooldown > 0.0 or point.is_finite() or not in_map(at):
		return false
	point = at
	cooldown = game.balance.orbital_cooldown
	_elapsed = 0.0
	_next_impact = 0
	_impacts.clear()
	for spread: Vector2 in SPREAD:
		var offset: Vector2 = spread * game.balance.orbital_radius
		var x := clampf(at.x + offset.x, -AsterTerrain.ARENA_EDGE, AsterTerrain.ARENA_EDGE)
		var z := clampf(at.y + offset.y, -AsterTerrain.ARENA_EDGE, AsterTerrain.FAR_EDGE)
		_impacts.append(Vector3(x, AsterTerrain.surface_height(x, z) + 0.12, z))
		if _bolts.size() < _impacts.size():
			var bolt := AsterArt.box(self, Vector3(.31, .31, BOLT_LENGTH), Vector3.ZERO, Color("#ffe6b5"), true)
			bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bolt.hide()
			_bolts.append(bolt)
		var index := _impacts.size() - 1
		var origin: Vector3 = game.cargo_drops.orbital_origin(index)
		_bolts[index].global_basis = Basis.looking_at(origin.direction_to(_impacts[index]))
	game.sound.announce(&"orbital")
	return true

func tick(delta: float) -> void:
	if point.is_finite() and game.daylight.storm_active():
		for bolt in _bolts:
			bolt.hide()
		return
	cooldown = maxf(0.0, cooldown - delta)
	if not point.is_finite():
		return
	var before := _elapsed
	_elapsed += delta
	if before < FLIGHT_TIME - 1.05 and _elapsed >= FLIGHT_TIME - 1.05:
		game.sound.emit_event(&"orbital_pass", _impacts[0] + Vector3.UP * 36.0, 1.0, 1.0, Vector3.DOWN)
	for index in range(_next_impact, _impacts.size()):
		var phase := (_elapsed - index * SHOT_INTERVAL) / FLIGHT_TIME
		var bolt := _bolts[index]
		bolt.visible = phase > 0.0 and phase < 1.0
		if bolt.visible:
			var target := _impacts[index]
			var origin: Vector3 = game.cargo_drops.orbital_origin(index)
			bolt.global_position = origin.lerp(target, phase * phase) + bolt.global_basis.z * BOLT_LENGTH * 0.5
	while _next_impact < _impacts.size() and _elapsed >= FLIGHT_TIME + _next_impact * SHOT_INTERVAL:
		_impact(_next_impact)
		_next_impact += 1
	if _next_impact == _impacts.size():
		point = Vector2.INF

func _impact(index: int) -> void:
	var target := _impacts[index]
	game.effects.barrage_impact(target, Vector3.UP, 24.0 if index == 0 else 13.0)
	if index in [0, 3, 6]:
		game.sound.emit_event(&"orbital_impact", target + Vector3.UP * 0.5, 1.0 if index == 0 else 0.72)
		game.player.barrage_jolt(1.0 - smoothstep(12.0, 128.0, game.player.global_position.distance_to(target)))
	if index != 0:
		return
	var radius_squared: float = game.balance.orbital_radius ** 2
	for enemy: AsterBug in game.assault.enemies.duplicate():
		if not is_instance_valid(enemy) or enemy.hp <= 0.0:
			continue
		var at := enemy.global_position
		if point.distance_squared_to(Vector2(at.x, at.z)) <= radius_squared:
			enemy.damage(enemy.hp + 1.0, Vector3.INF, Vector3.UP, INF, -1, true, self)
