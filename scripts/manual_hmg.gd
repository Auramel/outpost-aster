extends Node3D
## One emplacement and feed train for either the player or a guard. The 'tuning' property is only an ammunition
## identifier for the shared fleet. No T-1 upgrade changes this weapon.
const Products := preload("res://scripts/products.gd")
const Config := preload("res://scripts/operator_config.gd")
const MODEL := preload("res://assets/art/models/canyon23/operator/hmg.glb")
const Burst := preload("res://assets/fx01/kit/burst.gd")
const AMMO := AsterTurretTuning.Type.THRESHER
const RETURN_TIME := .096
const FLASH_TIME := .048
const BARREL_TRAVEL := .108
const RECEIVER_TRAVEL := .023
const PIVOT := Vector3(0, .98, .03)
const STANCE := Vector3(0, -PIVOT.y, 1.24)
const MUZZLE := Vector3(0, 1.06, -1.52)
const PORT := Vector3(.144, 1.009, .415)
const BORE := Vector3(0, 1.06, -.134)
const MASK := AsterArt.SOLID | AsterArt.ACCESS
const BODY_MASK := MASK | AsterArt.OPERATOR_BARRIER | AsterArt.TANK | AsterArt.ENEMY

var tuning := {"type": AMMO}
var delivery_drone: Node3D
# Issued with the emplacement. Only subsequent deliveries draw from T-1 stock.
var fault := preload("res://scripts/sand_fault.gd").new()
var rounds := Config.HMG_CAPACITY
var reserve := Config.HMG_RESERVE
var reload_left := 0.
# occupied is reserved for the player, camera and HUD. The crew lease
# is the director's generation handle, never an additional ammo owner.
var occupied := false
var assigned := false
var crew := 0
var claim_left := 0.
var rebuilding := false
var hp := 0.
var max_hp := 0.
var supported := true
var camera := Camera3D.new()
var fork := Node3D.new()
var cradle := Node3D.new()
var gun := Node3D.new()
var belt: MeshInstance3D
var _game: Node
var _player: CharacterBody3D
var _collider: CollisionObject3D
var _cassette: MeshInstance3D
var _sleeve: MeshInstance3D
var _heat: StandardMaterial3D
var _flash: MeshInstance3D
var _light := OmniLight3D.new()
var _barrel := Burst.Barrel.new()
var _timer := 0.
var _flash_left := 0.
var _stroke := 1.
var _dust_left := 0.
var _guard_fire := false
var _start_offset := 0.
var _support_left := 0.
var _pending := 0
var _empty_click := false
var _check := PhysicsShapeQueryParameters3D.new()


func setup(game: Node, player: CharacterBody3D, socket: Vector3) -> void:
	_game = game
	_player = player
	position = socket
	max_hp = AsterTurret.base_health(game.balance, AMMO)
	hp = max_hp
	rotation.y = PI
	var mesh := MODEL.instantiate() as Node3D
	add_child(mesh)
	add_child(fork)
	fork.position = PIVOT
	fork.add_child(cradle)
	cradle.add_child(gun)
	gun.position = -PIVOT
	for part: MeshInstance3D in mesh.get_children():
		part.lod_bias = .58
		match part.name:
			&"Pedestal": continue
			&"Fork": part.reparent(fork)
			_: part.reparent(gun)
	var slot := Config.HMG_SOCKETS.find(socket) + 1
	preload("res://scripts/battery_marks.gd").mount(gun, "hmg", slot)
	belt = gun.get_node("Belt")
	_cassette = gun.get_node("Cassette")
	_sleeve = gun.get_node("Sleeve")
	belt.show()
	for i in _sleeve.mesh.get_surface_count():
		var mat := _sleeve.mesh.surface_get_material(i) as StandardMaterial3D
		if mat and mat.resource_name == "steel":
			_heat = mat.duplicate()
			_heat.emission_enabled = true
			_heat.emission = Color("#d35219")
			_heat.emission_energy_multiplier = 0.
			_sleeve.set_surface_override_material(i, _heat)
			break
	camera.name = "Collimator"
	camera.cull_mask &= ~Config.BODY_LAYER
	camera.position = Vector3(0, 1.30, .783) - PIVOT
	camera.near = .035
	camera.fov = rad_to_deg(2. * atan(tan(deg_to_rad(game.balance.hip_fov * .5)) / Config.HMG_MAGNIFICATION))
	cradle.add_child(camera)
	_collider = AsterArt.collider(self, Vector3(.52, 1.10, .50), Vector3(0, .55, .03), AsterArt.SOLID, self)
	_collider.set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")
	var shape := CapsuleShape3D.new()
	shape.radius = player.BODY_RADIUS
	shape.height = player.STAND_HEIGHT
	_check.shape = shape
	_check.collision_mask = BODY_MASK
	_check.exclude = [player.get_rid()]
	_flash = AsterEffects.rifle_flash(gun, MUZZLE)
	_flash.hide()
	_light.position = MUZZLE + Vector3.FORWARD * .1
	_light.light_color = Color("#ffc18a")
	_light.omni_range = 3.6
	_light.light_specular = .08
	_light.hide()
	gun.add_child(_light)


func capacity() -> int:
	return Config.HMG_CAPACITY


func ammo_point() -> Vector3:
	return to_global(Vector3(-.84, 1.35, .29))


func drone_stock() -> Vector2i:
	# Couriers replenish the reserve. Only the gunner changes the belt.
	return Vector2i(reserve, Config.HMG_RESERVE)


func needs_drone_ammo(available: int) -> bool:
	return (occupied or crew != 0) and supported and not rebuilding and available > 0 and reserve * 3 <= Config.HMG_RESERVE


func fill_for_test() -> void:
	reload_left = 0.
	_pending = 0
	rounds = capacity()
	reserve = Config.HMG_RESERVE
	_animate()


func start_drone_reload(amount: int) -> int:
	if not supported or amount <= 0:
		return 0
	var received := mini(Config.HMG_RESERVE - reserve, amount)
	reserve += received
	if received > 0:
		_reload_empty()
	return received


func _reload_empty() -> void:
	if rounds == 0 and reserve > 0 and supported and not rebuilding and (crew != 0 or
			(occupied and _player.mounted == self and _player.alive)):
		_load(false)


func load_from_stock() -> int:
	# Only an explicit R may draw emergency ammunition from the depot.
	return _load(true)


func _load(emergency: bool) -> int:
	if fault.severity:
		if occupied and supported and emergency:
			fault.begin(true)
		return 0
	if (not occupied and (crew == 0 or emergency)) or not supported or rebuilding or reload_left > 0. or rounds == capacity():
		return 0
	var missing := capacity() - rounds
	if reserve > 0:
		_pending = mini(reserve, missing)
		reserve -= _pending
	elif not emergency:
		return 0
	elif is_instance_valid(delivery_drone):
		_game.notify("%s · Курьер в пути" % Products.code(&"hmg"))
		return 0
	else:
		# Keep manual supply available when the fleet is down or busy.
		_pending = _game.warehouse.take(AMMO, missing)
		if _pending == 0:
			_game.notify("%s · На складе нет БК %s" % [Products.code(&"hmg"), Products.code(Products.TURRETS[AMMO])])
			return 0
	reload_left = Config.HMG_RELOAD
	_empty_click = false
	return _pending


func standing_spot(offset: Vector3) -> Vector3:
	var at := to_global(offset)
	var floor_hit := AsterArt.ray(get_world_3d(), at + Vector3.UP * .32, at + Vector3.DOWN * .34, MASK | AsterArt.OPERATOR_BARRIER)
	if floor_hit.is_empty() or floor_hit.normal.y < .8:
		return Vector3.INF
	at.y = floor_hit.position.y + .012
	_check.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (_player.STAND_HEIGHT * .5))
	return at if get_world_3d().direct_space_state.intersect_shape(_check, 1).is_empty() else Vector3.INF


func support_present() -> bool:
	var hit := AsterArt.ray(get_world_3d(), global_position + Vector3.UP * .115,
		global_position + Vector3.DOWN * .136, MASK, false, [_collider.get_rid()])
	return not hit.is_empty() and hit.normal.y > .83 and hit.collider.is_visible_in_tree()


func closest_point(point: Vector3) -> Vector3:
	return to_global(to_local(point).clamp(Vector3(-.26, 0, -.22), Vector3(.26, 1.10, .28)))


func attack_position() -> Vector3:
	return to_global(Vector3(0, .97, .03))


func damage(amount: float, penetration := 0.) -> void:
	if not assigned or not supported or hp <= 0. or amount <= 0.:
		return
	hp = maxf(0., hp - AsterDamage.after_armor(amount, _game.balance.turret_armor, penetration))
	if hp == 0.:
		destroy()


func destroy() -> void:
	if not assigned:
		return
	hp = 0.
	rebuilding = true
	claim_left = 0.
	release_crew()
	if occupied:
		leave()
	_flash_left = 0.
	cradle.rotation.x = -deg_to_rad(Config.HMG_DOWN)
	_animate()


func repair(amount: float) -> bool:
	if not assigned or not supported or hp >= max_hp or amount <= 0.:
		return false
	hp = minf(max_hp, hp + amount)
	if rebuilding and hp == max_hp:
		rebuilding = false
		cradle.rotation.x = 0.
	return true


func release_crew() -> void:
	if crew:
		crew = 0
		fault.cancel()


func claim_for_player() -> void:
	if assigned and not rebuilding:
		release_crew()
		claim_left = _game.balance.terminal_access_time + .20


func take_crew(id: int) -> bool:
	if not assigned or id <= 0 or (crew and crew != id) or occupied or rebuilding or not supported or claim_left > 0.:
		return false
	if not crew:
		crew = id
		_reload_empty()
	if fault.severity and fault.remaining <= 0.:
		fault.begin(true)
	return true


func crew_muzzle() -> Vector3:
	return _sleeve.to_global(MUZZLE)


func crew_spot() -> Vector3:
	return fork.to_global(STANCE)


func _step_crew(source: CharacterBody3D) -> bool:
	# The body follows the fork, not barrel elevation or receiver recoil.
	# Sweep the real capsule so a player between the handles and the wall
	# blocks the turn instead of being pushed or intersected by the guard.
	var at := crew_spot()
	var travel := AsterArt.horizontal(at - source.global_position)
	if travel.length_squared() > .000001:
		var pose := source.global_transform
		pose.origin.y += .018
		if source.test_move(pose, travel):
			return false
		var floor_hit := AsterArt.ray(get_world_3d(), at + Vector3.UP*.15, at - Vector3.UP*.15, MASK | AsterArt.OPERATOR_BARRIER)
		if floor_hit.is_empty() or floor_hit.normal.y < .8:
			return false
		at.y = floor_hit.position.y + source.safe_margin
		source.global_position = at
	source.global_basis = fork.global_basis
	return true


func crew_aim(world_direction: Vector3, source: CharacterBody3D = null) -> bool:
	if not crew or occupied or rebuilding:
		return false
	var local := global_basis.inverse() * world_direction
	var yaw := atan2(-local.x, -local.z)
	var pitch := asin(clampf(local.y, -1., 1.))
	if absf(yaw) > deg_to_rad(Config.HMG_YAW) or pitch < -deg_to_rad(Config.HMG_DOWN) or pitch > deg_to_rad(Config.HMG_UP):
		return false
	var previous_yaw := fork.rotation.y
	var previous_pitch := cradle.rotation.x
	fork.rotation.y = yaw
	cradle.rotation.x = pitch
	if not clear_bore() or (source and not _step_crew(source)):
		fork.rotation.y = previous_yaw
		cradle.rotation.x = previous_pitch
		return false
	return true


func crew_trigger(id: int, source: CharacterBody3D, direction: Vector3) -> bool:
	if crew != id or not crew or occupied or not source.alive or not assigned or not supported or rebuilding or _game.lost or _game.paused:
		return false
	if rounds == 0 or reload_left > 0. or _timer > 0. or not support_present() or not clear_bore():
		return false
	if not fault.attempt(_game.daylight.storm_strength, fault.STATION):
		fault.begin(true)
		return false
	_discharge(crew_muzzle(), direction, source)
	return true


func board() -> bool:
	if not supported or rebuilding or not support_present() or occupied or _player.mounted != null:
		return false
	var spot := standing_spot(Vector3(0, 0, 1.27))
	if not spot.is_finite():
		_game.notify("%s · Недостаточно места" % Products.code(&"hmg"))
		return false
	release_crew()
	claim_left = 0.
	occupied = true
	_empty_click = false
	_player.mount(self, spot)
	fork.rotation.y = 0.
	cradle.rotation.x = 0.
	camera.make_current()
	_reload_empty()
	return true


func leave() -> void:
	if not occupied:
		return
	occupied = false
	fault.cancel()
	_player.view.body.jam_progress = 0.
	_animate()
	camera.h_offset = 0.
	camera.v_offset = 0.
	var spot := Vector3.INF
	for offset: Vector3 in [Vector3(0, 0, 1.48), Vector3(.78, 0, 1.16), Vector3(-.78, 0, 1.16),
			Vector3(0, 0, 1.27), Vector3(.96, 0, .59), Vector3(-.96, 0, .59)]:
		spot = standing_spot(offset)
		if spot.is_finite():
			break
	_player.dismount(spot)


func look(relative: Vector2, sensitivity: float) -> void:
	var angle := deg_to_rad(Config.HMG_YAW)
	var motion := relative * sensitivity / Config.HMG_MAGNIFICATION
	var yaw := clampf(fork.rotation.y - motion.x, -angle, angle)
	var pitch := clampf(cradle.rotation.x - motion.y, -deg_to_rad(Config.HMG_DOWN), deg_to_rad(Config.HMG_UP))
	# Barrel at the crest, including its radius. Raising the gun always
	# permits traversing away from a blocked corner or a railing.
	var previous := fork.rotation.y
	fork.rotation.y = yaw
	var old_pitch := cradle.rotation.x
	cradle.rotation.x = pitch
	if not clear_bore():
		cradle.rotation.x = old_pitch
		if not clear_bore():
			fork.rotation.y = previous
	if occupied and not is_equal_approx(previous, fork.rotation.y):
		var spot := standing_spot(fork.transform * STANCE)
		if spot.is_finite():
			_player.global_position = spot
			_player.rotation.y = fork.global_rotation.y
		else:
			fork.rotation.y = previous


func clear_bore() -> bool:
	var start := gun.to_global(BORE + Vector3.DOWN * .058)
	var end := gun.to_global(MUZZLE + Vector3.DOWN * .058)
	return AsterArt.ray(get_world_3d(), start, end, MASK, false, [_collider.get_rid()]).is_empty()


func trigger(down: bool) -> bool:
	if not down:
		_empty_click = false
		_player.weapon_audio.release_trigger()
		return false
	if not occupied or not supported or _player.mounted != self or not _player.alive or _game.lost or _game.paused:
		return false
	if reload_left > 0. or _timer > 0. or not support_present() or not clear_bore():
		return false
	if rounds == 0:
		if not _empty_click:
			_player.weapon_audio.empty()
			_empty_click = true
		return false
	var origin := _sleeve.to_global(MUZZLE)
	var direction := -camera.global_basis.z
	var end := camera.global_position + direction * Config.HMG_RANGE
	var hit := AsterBallistics.trace(get_world_3d(), camera.global_position, end, MASK | AsterArt.ENEMY)
	if not hit.is_empty():
		end = hit.position
	if (end - origin).dot(direction) <= 0.:
		return false
	if not fault.attempt(_game.daylight.storm_strength, fault.STATION):
		return false
	var disk := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * Config.HMG_SPREAD
	direction = (origin.direction_to(end) + camera.global_basis.x * disk.x + camera.global_basis.y * disk.y).normalized()
	_discharge(origin, direction, _player)
	return true


func _discharge(origin: Vector3, direction: Vector3, source: CharacterBody3D) -> void:
	_guard_fire = source != _player
	rounds -= 1
	_timer += 1. / Config.HMG_RATE
	_game.ballistics.fire(origin, direction, Config.HMG_RANGE, Config.HMG_DAMAGE, false, gun.to_global(PORT),
		gun.global_basis.x, 0., false, Config.HMG_PENETRATION, AsterTurretTuning.Payload.STANDARD, source,
		true, false, origin, Vector3.ZERO, &"hmg", source != _player)
	if source == _player:
		_player.weapon_audio.shot(&"lmg", true)
	_barrel.fired()
	_flash_left = FLASH_TIME
	_start_offset = _sleeve.position.z
	_stroke = 0.
	if _dust_left <= 0. and _player._fire_fx_visible:
		var foot := global_position - fork.global_basis.z * .57
		var ground := AsterArt.ray(get_world_3d(), foot + Vector3.UP * .22, foot + Vector3.DOWN * .25, MASK)
		if not ground.is_empty() and ground.normal.y > .65:
			_game.dust.belt_blast(ground.position)
		_dust_left = .18
	_flash.mesh = Burst.select(_barrel.variant, true)
	if _player._fire_fx_visible:
		if _guard_fire:
			_game.effects.garrison_station_gas(_barrel, origin, -gun.global_basis.z, false)
		else:
			_game.effects.rifle_gas(_barrel, origin, -gun.global_basis.z, true, false, true)
	_reload_empty()
	_animate()


func _animate() -> void:
	var phase := clampf(_flash_left / FLASH_TIME, 0., 1.)
	_flash.visible = phase > 0. and _player._fire_fx_visible
	_light.visible = _flash.visible
	_light.light_energy = phase * phase * 5.8
	_flash.scale = Vector3(2.15, 1.62, 1.83) * (.60 + phase * .40)
	_flash.transparency = 1. - sqrt(phase)

	# The barrel unlocks first. The cradle catches the receiver, then the belt indexes.
	var pull := smoothstep(0., .17, _stroke)
	var recover := 1. - smoothstep(.22, 1., _stroke)
	_sleeve.position.z = lerpf(_start_offset, BARREL_TRAVEL, pull) * recover
	var kick := smoothstep(.03, .23, _stroke) * (1. - smoothstep(.25, .68, _stroke))
	var settle := smoothstep(.34, .51, _stroke) * (1. - smoothstep(.51, .68, _stroke))
	var recoil := kick - .17 * settle
	gun.rotation.x = .009 * recoil
	gun.position = -(gun.basis * PIVOT) + Vector3.BACK * RECEIVER_TRAVEL * recoil
	_flash.position.z = MUZZLE.z + _sleeve.position.z
	_light.position.z = _flash.position.z - .1
	var shake := AsterSettings.barrage_shake if occupied else 0.
	var side := -1. if _barrel.variant & 1 else 1.
	camera.rotation = Vector3(.0062 * recoil, 0., side * .0024 * kick) * shake
	camera.h_offset = side * .0032 * kick * shake
	camera.v_offset = (.006 * kick - .0025 * settle) * shake
	belt.visible = rounds > 0 or _pending > 0 and reload_left < .66
	var feed := smoothstep(.12, .36, _stroke) * (1. - smoothstep(.44, .78, _stroke))
	belt.position = Vector3(.038 * feed, .016 * feed - .009 * settle, .008 * kick)
	_cassette.position.y = -.21 * sin(PI * reload_left / Config.HMG_RELOAD)
	if occupied and fault.remaining > 0.:
		var action: Vector3 = _player.view.jam_motion()
		_sleeve.position.z += action.y * .098
		_cassette.position.y -= action.x * (.036 + .024 * fault.severity)
		belt.position += Vector3(.055 * action.z, action.y * .024, 0)
	if _heat:
		_heat.emission_energy_multiplier = pow(_barrel.heat, 2.) * 1.62


func _physics_process(delta: float) -> void:
	if _game.lost:
		release_crew()
		if occupied:
			leave()
		_flash.hide()
		_light.hide()
		return
	claim_left = maxf(0., claim_left - delta)
	_support_left -= delta
	if _support_left <= 0. or occupied:
		_support_left = .31
		supported = support_present()
		if not supported:
			release_crew()
			if occupied:
				leave()
		if visible != supported:
			visible = supported
			_collider.set_deferred(&"collision_layer", AsterArt.SOLID if supported else 0)
	_timer = maxf(-minf(delta, .5 / Config.HMG_RATE), _timer - delta)
	_dust_left = maxf(0., _dust_left - delta)
	if crew and fault.remaining > 0.:
		fault.advance(delta)
	if occupied and fault.remaining > 0.:
		fault.advance(delta)
		_player.view.body.jam_progress = fault.progress()
		_player.view.body.jam_severity = fault.severity
		_animate()
	if _stroke >= 1. and _flash_left <= 0. and _barrel.heat <= 0. and reload_left <= 0.:
		return
	_stroke = minf(1., _stroke + delta / RETURN_TIME)
	_flash_left = maxf(0., _flash_left - delta)
	if _barrel.tick(delta) and supported and _player._fire_fx_visible:
		if _guard_fire:
			_game.effects.garrison_station_gas(_barrel, crew_muzzle(), -gun.global_basis.z, true)
		else:
			_game.effects.rifle_gas(_barrel, crew_muzzle(), -gun.global_basis.z, true, true)
	if reload_left > 0.:
		var previous := 1. - reload_left / Config.HMG_RELOAD
		reload_left = maxf(0., reload_left - delta)
		if occupied:
			_player.weapon_audio.mounted_reload(previous, 1. - reload_left / Config.HMG_RELOAD)
		if reload_left <= .00001:
			reload_left = 0.
			rounds += _pending
			_pending = 0
	_animate()
