extends RefCounted

const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const Ammo = preload("res://scripts/personal_ammo.gd")
const P = Catalog.P
const MASK := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.ENEMY

var primary := Kind.RIFLE
var tunings: Array[AsterTuning] = []
var grenades: Array[int] = [Catalog.STARTING_GRENADES, Catalog.STARTING_GRENADES]
var _return_slot := 1
var _stored := PackedInt32Array()
var _player: CharacterBody3D
var _game: Node
var throw_left := 0.0

func setup(player: CharacterBody3D, game: Node) -> void:
	_game = game
	_player = player
	_stored.resize(Kind.KNIFE)
	tunings.append(player.rifle_tuning)
	for id in range(1, Kind.size()):
		tunings.append(Catalog.new(game.balance, id))

func has_ammo_upgrade(id: int) -> bool:
	return id >= 0 and id < Kind.KNIFE and tunings[id].enhanced

func enhance(id: int) -> bool:
	if id < 0 or id >= Kind.KNIFE or has_ammo_upgrade(id):
		return false
	tunings[id].enhanced = true
	return true

func active() -> AsterTuning:
	return tunings[primary]

func ammo_kind() -> int:
	return Catalog.caliber(primary)

func fill_for_test() -> void:
	_player.reload_left = 0.0
	_player.magazine = _player.magazine_capacity()
	_player.reserve = _player.reserve_capacity()
	grenades.fill(Catalog.GRENADE_LIMIT)
	for id in _stored.size():
		if id != primary:
			_stored[id] = roundi(tunings[id].stat(P.MAGAZINE)) + roundi(tunings[id].stat(P.RESERVE))

func available(id: int) -> int:
	var on_hand: int = _player.magazine + _player.reserve if id == primary else _stored[id]
	return on_hand + _game.warehouse.stock(Catalog.caliber(id))

func unavailable(id: int) -> String:
	if id < 0 or id >= Kind.size():
		return "Нет такого оружия"
	if id == Kind.KNIFE:
		return "Всегда с собой"
	if id == primary:
		return "На вооружении"
	if id >= Kind.FRAG and grenades[id - Kind.FRAG] >= Catalog.GRENADE_LIMIT:
		return "Подсумок полон"
	if id > Kind.RIFLE and id < Kind.KNIFE and available(id) <= 0:
		return "Нет боеприпасов"
	var missing: int = Catalog.PRICES[id] - _game.combat_points
	return "Не хватает %s" % AsterUI.count(missing) if missing > 0 else ""

# Called only by the live, in-range rack transaction in game.gd.
func issue(id: int) -> void:
	if id >= Kind.FRAG:
		grenades[id - Kind.FRAG] += 1
		return
	if id == Kind.KNIFE:
		return
	# Stowed ammunition stays with its weapon, outside warehouse capacity and
	# inbound reservations. Draw only the difference on the next exchange.
	_stored[primary] = _player.magazine + _player.reserve
	primary = id as Kind
	var cap: int = _player.magazine_capacity()
	var need: int = cap + _player.reserve_capacity() - _stored[id]
	var total := _stored[id] + int(_game.warehouse.take(ammo_kind(), need))
	_stored[id] = 0
	_player.magazine = mini(total, cap)
	_player.reserve = total - _player.magazine
	_player.set_tool(1, true)

func item(slot: int) -> int:
	match slot:
		1: return primary
		3, 4: return Kind.FRAG + slot - 3
		6: return Kind.KNIFE
	return -1

func view_item(slot: int) -> StringName:
	var id := item(slot)
	return Catalog.IDS[id] if id > Kind.RIFLE else &""

func fire() -> void:
	var eye: Camera3D = _player.eye
	var lip: Vector3 = _player._weapon_slot.to_global(_player.weapon_view.muzzle())
	var origin: Vector3 = _player.firing_transform() * _player.weapon_view.muzzle()
	var obstruction := AsterArt.ray(_player.get_world_3d(), eye.global_position, origin, _player.WEAPON_COVER)
	var clear := obstruction.is_empty()
	var tuning := active()
	var aimed: float = _player.aim_amount
	var cone := Catalog.spread_cone(primary, tuning, aimed)
	var reach := tuning.stat(P.RANGE)
	var pellet_count := Catalog.PELLETS if primary == Kind.SHOTGUN else 1
	var port: Vector3 = _player.weapon_view.ejection_port()
	var sniper := primary == Kind.SNIPER
	var payload := AsterTurretTuning.Payload.PIERCING if sniper else AsterTurretTuning.Payload.STANDARD
	# Capture the muzzle axis before recoil moves the eye.
	var axis: Vector3 = -_player.weapon_view.global_basis.z.normalized()
	var show_flash: bool = clear and _player._fire_fx_visible and not _player.scoped() and _player.weapon_view.is_visible_in_tree()
	_player.weapon_view.set_fire_fx_visible(show_flash, _game.daylight.sky_brightness)
	_player.weapon_view.fire(show_flash)
	_game.effects.operator_gas(_player.weapon_view.salvo, lip, axis, show_flash)
	_player.weapon_audio.shot(Catalog.IDS[primary])
	# Automatic fire carries fractional ticks. A manual cycle starts at the shot.
	var interval := 1.0 / tuning.stat(P.RATE)
	_player._shot_timer = interval if sniper else _player._shot_timer + interval
	var phase := randf() * TAU
	for index in pellet_count:
		# Distribute a shell over the cone, rotating the pattern on each shot.
		var radius := sqrt((index + randf()) / pellet_count) * cone
		var disk := Vector2.from_angle(phase + index * 2.4) * radius
		var direction := (eye.global_basis * Vector3(disk.x, disk.y, -1)).normalized()
		var end := eye.global_position + direction * reach
		var hit := AsterBallistics.trace(_player.get_world_3d(), eye.global_position, end, MASK)
		if not hit.is_empty():
			end = hit.position
		var start := origin
		if not clear:
			direction = eye.global_position.direction_to(origin)
			start = obstruction.position - direction * .016
		elif eye.global_position.distance_squared_to(end) <= eye.global_position.distance_squared_to(origin):
			start = eye.global_position
		else:
			direction = origin.direction_to(end)
		_game.ballistics.fire(start, direction, reach, tuning.stat(P.DAMAGE), false, port, eye.global_basis.x,
			tuning.stat(Catalog.RADIUS), sniper, tuning.stat(P.PENETRATION), payload, _player, index == 0 and primary != Kind.LAUNCHER,
			false, lip if start == origin else Vector3.INF, Vector3.ZERO, Catalog.IDS[primary])

func strike(stab: bool) -> void:
	var tuning := tunings[Kind.KNIFE]
	var eye: Camera3D = _player.eye
	_player._shot_timer = 1.0 / tuning.stat(P.RATE)
	_player.weapon_view.strike(stab)
	_player.weapon_audio.swing(stab)
	var end := eye.global_position - eye.global_basis.z * tuning.stat(P.RANGE)
	var hit := AsterBallistics.trace(_player.get_world_3d(), eye.global_position, end, MASK)
	if hit.is_empty():
		return
	if hit.has("swarm_id"):
		_player.hit_armored = _game.assault.battle_trial.bullet(hit, tuning.stat(P.DAMAGE), tuning.stat(P.PENETRATION), _player)
	else:
		var bug := hit.collider as AsterBug if hit.collider is AsterBug else AsterArt.hit_target(hit.collider) as AsterBug
		if bug == null:
			return
		_player.hit_armored = bug.damage(tuning.stat(P.DAMAGE), hit.position, hit.normal, tuning.stat(P.PENETRATION),
			int(hit.get("organ", -1)), false, _player, hit.get("surface"))
	_player.hit_flash = .16
	_player.weapon_audio.blade_hit(stab, hit.position)
	if _player.gear_visible():
		_game.effects.gear.blade(hit.position, hit.normal, eye.global_basis.x, stab, _player.hit_armored)

func select_grenade() -> void:
	if throw_left > 0.0 or not _player.alive:
		return
	if _player.tool in [3, 4]:
		var other := 1 if _player.tool == 3 else 0
		if grenades[other] > 0:
			_player.set_tool(3 + other)
		return
	if grenades[0] <= 0 and grenades[1] <= 0:
		_game.notify("Нет гранат · Пополните запас у стойки на складе")
		return
	_return_slot = _player.tool
	_player.set_tool(3 if grenades[0] > 0 else 4)

func throw_grenade() -> void:
	if throw_left > 0.0 or not _player.alive or _player.tool not in [3, 4] or grenades[_player.tool - 3] <= 0:
		return
	throw_left = Catalog.THROW_TIME
	_player.weapon_view.fire(false)

func advance_throw(delta: float) -> void:
	var before := throw_left
	throw_left = maxf(0.0, throw_left - delta)
	var release := Catalog.THROW_TIME - Catalog.RELEASE_TIME
	if before > release and throw_left <= release:
		var id := item(_player.tool)
		grenades[id - Kind.FRAG] -= 1
		_player.weapon_audio.throw_grenade()
		var grenade := Grenade.new()
		_game.add_child(grenade)
		grenade.launch(_game, _player.eye, id, tunings[id])
	if throw_left <= 0.0:
		_player.set_tool(_return_slot)

class Grenade extends Node3D:
	var game: Node
	var velocity: Vector3
	var lifetime := Catalog.GRENADE_LIFE
	var power: float
	var radius: float
	var penetration: float
	var pulse: bool
	var model: Node3D

	func launch(owner_game: Node, eye: Camera3D, id: int, tuning: AsterTuning) -> void:
		game = owner_game
		power = tuning.stat(P.DAMAGE)
		radius = tuning.stat(Catalog.RADIUS)
		penetration = tuning.stat(P.PENETRATION)
		pulse = id == Kind.PULSE
		global_position = eye.global_position
		velocity = -eye.global_basis.z * Catalog.THROW_SPEED + Vector3.UP * Catalog.THROW_LIFT
		model = (load("res://assets/art/models/arsenal/%s.glb" % Catalog.IDS[id]) as PackedScene).instantiate()
		add_child(model)
		preload("res://scripts/factory_marks.gd").weapon(model, Catalog.IDS[id])
		model.find_child("Pin", true, false).hide()
		model.find_child("Lever", true, false).hide()
		model.hide()

	func _physics_process(delta: float) -> void:
		if game.lost:
			queue_free()
			return
		lifetime -= delta
		var end := global_position + velocity * delta - Vector3.UP * (.5 * Catalog.THROW_GRAVITY * delta * delta)
		var hit := AsterBallistics.trace(get_world_3d(), global_position, end, MASK, false)
		if not hit.is_empty() or lifetime <= 0.0:
			var point: Vector3 = hit.get("position", end)
			var normal: Vector3 = hit.get("normal", -velocity.normalized())
			game.artillery_impact(point, normal, power, radius, true, penetration, AsterTurretTuning.Payload.STANDARD, game.player)
			game.impact_audio.detonation(&"P8" if pulse else &"F3", point)
			if pulse:
				game.effects.piercing_impact(point, normal)
			else:
				game.effects.fragmentation_impact(point, normal)
			if game.player.gear_visible():
				game.effects.gear.grenade(point, normal, pulse, radius)
			queue_free()
			return
		global_position = end
		velocity.y -= Catalog.THROW_GRAVITY * delta
		model.show()
		model.rotate_x(delta * 12.0)
