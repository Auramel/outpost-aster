extends RefCounted

signal died(id: int, source: Node3D, area: bool, point: Vector3)

var _game: Node
var _pool: AsterSwarmMarch

func describe(game: Node, model: AsterBug) -> Dictionary:
	var zones := PackedInt32Array()
	var strength := PackedFloat64Array()
	for organ in model._organs:
		zones.append(organ.zone)
		strength.append(organ.max_hp)
	var shell := 0
	for i in model._parts.size():
		if model._parts[i].visual == model._shell:
			shell = i
			break
	return {"dmg_armor":game.balance.bug_armor(model.kind), "dmg_zones":zones, "dmg_strength":strength,
		"dmg_shell":shell, "dmg_bounds":model._shell.get_aabb(), "dmg_legs":model._legs.size(),
		"dmg_articulated":model.rig != null, "dmg_capsule":model._sand_capsule, "dmg_heavy":model.is_heavy()}

func setup(game: Node, pool: AsterSwarmMarch) -> void:
	_game = game
	_pool = pool
	var balance: AsterBalance = game.balance
	var shell: Mesh = AsterFaunaModels.parts(AsterBug.Kind.GROUND)[&"Body"]
	pool.damage_setup(balance.bug_armor(AsterBug.Kind.GROUND), balance.ground_hp, balance.tail_hp,
		balance.leg_hp, balance.leg_speed_loss, AsterDamage.MIN_FRACTION, balance.incendiary_tick_period,
		balance.incendiary_duration, balance.incendiary_tick_damage, shell.get_aabb())

func hit(id: int, part: int, amount: float, point: Vector3, normal: Vector3, penetration: float,
		source: Node3D = null, area := false) -> bool:
	var result := _pool.damage_hit(id, part, amount, point, normal, penetration, area)
	if result == 0:
		return false
	var glanced := (result & 1) != 0
	var fatal := (result & 4) != 0
	var location := _pool.death_point() if fatal else Vector3.ZERO
	if point.is_finite():
		if glanced:
			_game.effects.ricochet(point, normal)
		else:
			_game.bug_fx.spray(point + normal * .036, normal, fatal)
	if fatal:
		died.emit(id, source, area, location)
	return glanced

func ignite(id: int, point: Vector3, normal: Vector3, source: Node3D = null) -> void:
	var target := _pool.damage_ignite(id, source.get_instance_id() if is_instance_valid(source) else 0, point, normal)
	if not target.is_empty():
		_game.effects.payload_fx.ignite_swarm(_pool, id)
		_game.effects.burning_chitin(point + normal * .06, target[1])

func advance(delta: float) -> void:
	var events := _pool.damage_tick(delta)
	if events.is_empty():
		return
	var drops: PackedVector3Array = events[0]
	var flames: PackedVector3Array = events[1]
	var deaths: PackedInt64Array = events[2]
	var positions: PackedVector3Array = events[3]
	for i in range(0, drops.size(), 2):
		_game.bug_fx.drip(drops[i], drops[i + 1])
	for i in range(0, flames.size(), 2):
		_game.effects.burning_chitin(flames[i], flames[i + 1])
	for i in range(0, deaths.size(), 2):
		var source: Node3D
		if is_instance_id_valid(deaths[i + 1]):
			source = instance_from_id(deaths[i + 1]) as Node3D
		died.emit(deaths[i], source, false, positions[i / 2])
