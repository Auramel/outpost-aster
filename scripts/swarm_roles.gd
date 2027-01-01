extends RefCounted

# The scene exports templates and live targets in world order. Only native
# generation handles, never scene objects, are used for individual fighters.
const K = AsterBug.Kind
const Legacy := preload("res://scripts/legacy_roles.gd")
const Special := preload("res://scripts/special_bug.gd")
enum Target { PLAYER, CORE, WALL, GUN, SITE, ROBOT, CREW, POST }
var _game: Node
var _pool: AsterSwarmMarch
var _ids := PackedInt64Array()
var _snapshot := PackedVector3Array()
var _static := PackedVector3Array()
var _clouds: MultiMeshInstance3D
var _lights: MultiMeshInstance3D
var _core_mesh: Mesh
var _core_material: Material

func describe(game: Node, model: AsterBug) -> Dictionary:
	var b: AsterBalance = game.balance
	if model.kind == K.STARBREAKER:
		var pulse: MeshInstance3D = model._lamp
		_core_mesh = pulse.mesh
		_core_material = pulse.material_override
	var shape := Vector4.ZERO
	for child in model.get_children():
		if child is CollisionShape3D and child.shape is CapsuleShape3D:
			shape = Vector4(child.shape.radius, child.shape.height, child.position.y, child.position.z)
			break
	var disabled := 0
	var left := 0
	var right := 0
	for i in model._organs.size():
		var part := model._organs[i]
		var bit := 1 << i
		var key: String = model.rig.organ_key(part) if model.rig != null else ""
		match model.kind:
			K.REAPER:
				if key == "armL":
					left |= bit
				if key == "armR":
					right |= bit
			K.STARBREAKER:
				if key.begins_with("charge") or key == "weapon":
					disabled |= bit
			K.STORMCALLER:
				if key.begins_with("Fan"):
					disabled |= bit
			K.SUPER_TANK:
				if part.zone == AsterDamage.Zone.LEG and part.visuals.size() > 1:
					disabled |= bit
			K.SHOOTER:
				if part.zone == AsterDamage.Zone.QUILL:
					disabled |= bit
			K.CATAPULT:
				if part.zone == AsterDamage.Zone.TAIL:
					disabled |= bit
	var data := {
		"capsule":shape, "reach":model._melee_reach(), "stand":model._wall_standoff(),
		"power":model._power, "disable_mask":disabled, "left_mask":left, "right_mask":right,
		"pass_z":AsterTerrain.FLANK_PASS_Z, "pass_x":AsterTerrain.FLANK_PASS_X,
		"landing":AsterTerrain.LANDING_EDGE, "gate_depth":AsterStructure.GATE_PANEL_DEPTH,
		"wall_depth":AsterStructure.WALL_DEPTH, "face":AsterStructure.OUTER_FACE,
	}
	match model.kind:
		K.SHOOTER:
			data.merge({"sight":b.shooter_sight, "range":b.shooter_range, "period":b.shooter_period,
				"burst":b.shooter_burst, "gap":b.shooter_burst_gap, "windup":Special.SHOOT_WINDUP,
				"quill_speed":AsterBugProjectile.QUILL_SPEED})
		K.RAM:
			data.merge({"length":b.ram_burrow_length, "dig":b.ram_dig_time, "factor":b.ram_burrow_factor,
				"charge":b.ram_charge_speed, "penetration":b.ram_penetration, "windup":Special.RAM_WINDUP,
				"backup":Special.RAM_BACKUP})
		K.TANK:
			data.merge({"guard":Legacy.GUARD_RANGE, "offset":Legacy.GUARD_OFFSET,
				"cave":Vector4(Special.TANK_CAVE_RADIUS, Special.TANK_CAVE_LENGTH,
					Special.TANK_CAVE_RADIUS + .02, shape.w), "throat":Special.TANK_CAVE_CLEARANCE})
		K.SUPER_TANK:
			data.merge({"push_radius":Legacy.PUSH_RADIUS, "push_speed":Legacy.PUSH_SPEED,
				"push_period":Legacy.PUSH_PERIOD, "rage_hp":Legacy.RAGE_HP,
				"rage_speed":Legacy.RAGE_SPEED, "rage_power":Legacy.RAGE_POWER,
				"min_throw":Legacy.THROW_MIN, "range":Legacy.THROW_MAX, "windup":Legacy.THROW_WINDUP})
		K.CATAPULT:
			data.merge({"dig":Special.DIG_TIME, "windup":Special.THROW_TIME,
				"range":b.catapult_range, "duel":Legacy.DUEL_RANGE})
		K.REAPER, K.STARBREAKER:
			if model.kind == K.REAPER:
				data["period"] = b.reaper_attack_period
			data.merge({"notice":b.hive_notice, "charge":b.jammer_charge,
				"duration":b.jammer_duration, "pause":b.jammer_pause})
		K.STORMCALLER:
			data.merge({"radius":b.veil_radius, "core":b.veil_core_fraction})
	if model.kind == K.CATAPULT or model.kind == K.SUPER_TANK:
		var base := AsterBugProjectile.flight_time(Vector3.ZERO, Vector3.ZERO)
		var unit := AsterBugProjectile.flight_time(Vector3.ZERO, Vector3.RIGHT) - base
		data.merge({"period":b.catapult_period, "flight":Vector3(base, unit, AsterBugProjectile.GRAVITY)})
	return data

func setup(game: Node, pool: AsterSwarmMarch) -> void:
	_game = game
	_pool = pool
	_static.clear()
	for wall: AsterStructure in [game.core] + game.walls:
		var bounds := wall.authored_bounds
		if wall.authored_section.is_empty():
			var width := AsterStructure.CORE_HALF.x if wall.is_core else (wall._gate_leaf_width if wall.is_gate else AsterStructure.WALL_LENGTH * .5)
			var depth := AsterStructure.CORE_HALF.z if wall.is_core else (wall._gate_leaf_depth if wall.is_gate else AsterStructure.WALL_DEPTH) * .5
			var z := 0. if wall.is_gate or wall.is_core else AsterStructure.WALL_CENTER
			bounds = AABB(Vector3(-width, 0, z - depth), Vector3(width * 2., wall.ceiling, depth * 2.))
		_static.append(bounds.position)
		_static.append(bounds.end)
		_static.append(Vector3(wall.global_rotation.y, float(not wall.authored_section.is_empty()), float(wall.is_gate)))
	_pool.role_bounds(_static)

# Five rows per target. IDs remain integral, including when a robot despawns
# between shots. Walls keep their layout indices while destroyed or repaired.
func _target(node: Node3D, kind: int, aim: Vector3, motion: Vector3, flags: Vector3, extra := Vector3.ZERO) -> void:
	_ids.append(node.get_instance_id())
	_snapshot.append(node.global_position)
	_snapshot.append(aim)
	_snapshot.append(motion)
	_snapshot.append(Vector3(kind, flags.x, flags.y))
	_snapshot.append(Vector3(flags.z, extra.x, extra.y))

func before_step() -> void:
	if _game.lost:
		return
	var battle: Node = _game.assault.battle_trial
	if battle != null and battle.ground.air.active:
		battle.weather(_game.daylight.storm_active())
	_ids.clear()
	_snapshot.clear()
	var player: AsterPlayer = _game.player
	_target(player, Target.PLAYER, player.global_position + Vector3.UP * .86, player.velocity, Vector3(float(player.alive), 0, 0))
	for wall: AsterStructure in [_game.core] + _game.walls:
		_target(wall, Target.CORE if wall.is_core else Target.WALL, wall.global_position + Vector3.UP * .9,
			Vector3.ZERO, Vector3(float(wall.hp > 0.), float(wall.blocking), float(wall.gate_open)))
	for gun: AsterTurret in _game.turrets:
		if gun.hp > 0. and not gun.rebuilding:
			_target(gun, Target.GUN, gun.attack_position(), Vector3.ZERO,
				Vector3(1., gun.tuning.type, gun.detection_range()), Vector3(gun.global_rotation.y,
					_game.walls.find(gun.wall) if gun.direct_ramp and is_instance_valid(gun.wall) else -1, 0))
	for site: AsterTurretSite in _game.active_sites:
		if site.hp > 0.:
			_target(site, Target.SITE, site.attack_position(), Vector3.ZERO, Vector3(1, 0, 0), Vector3(site.global_rotation.y, 0, 0))
	for robot: Node3D in _game.engineering.robots + _game.ammo_fleet.drones:
		if robot.hp > 0.:
			_target(robot, Target.ROBOT, robot.attack_position(), robot.velocity if robot is AsterEngineer else Vector3.ZERO, Vector3(1, float(robot is AsterAmmoDrone), 0))
	if is_instance_valid(_game.garrison):
		for person: CharacterBody3D in _game.garrison.combat.people:
			if is_instance_valid(person) and person.alive:
				_target(person, Target.CREW, person.global_position + Vector3.UP * .86, person.velocity, Vector3.RIGHT)
		for post: Node3D in _game.garrison.combat.guns:
			if is_instance_valid(post) and post.supported and not post.rebuilding:
				_target(post, Target.POST, post.attack_position(), Vector3.ZERO, Vector3.RIGHT)
	_pool.role_world(_ids, _snapshot)

func after_step() -> void:
	var battle: Node = _game.get_world_3d().get_meta(&"swarm_battle")
	# Melee or an earlier event can end the match in this step. The pool
	# has already removed dead flyers and released their passengers.
	for event: Dictionary in _pool.role_events():
		if event.type == "air_loss" or not _game.lost:
			battle.role_event(event)
	if battle.ground.air.active:
		battle.sync_passengers()
	if _game.lost:
		return
	var dust := _pool.role_effects(false)
	var lamps := _pool.role_effects(true)
	if not dust.is_empty() and _clouds == null:
		_clouds = _batch(false)
	if not lamps.is_empty() and _lights == null:
		_lights = _batch(true)
	if _clouds != null:
		_upload(_clouds, dust)
	if _lights != null:
		_upload(_lights, lamps)

func _batch(lamp: bool) -> MultiMeshInstance3D:
	var batch := MultiMeshInstance3D.new()
	batch.name = "HiveCharge" if lamp else "SwarmDust"
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	if lamp:
		mm.mesh = _core_mesh
		batch.material_override = _core_material
	else:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		mm.mesh = quad
		var sand := StandardMaterial3D.new()
		sand.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sand.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sand.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		sand.billboard_keep_scale = true
		sand.albedo_texture = AsterBattleDust.puff_texture()
		sand.albedo_color = Color(.87, .62, .39, .50)
		batch.material_override = sand
	batch.multimesh = mm
	_game.add_child(batch)
	return batch

func _upload(batch: MultiMeshInstance3D, rows: PackedFloat32Array) -> void:
	var mm := batch.multimesh
	batch.visible = not rows.is_empty()
	if rows.is_empty():
		return
	var count := rows.size() / 12
	if mm.instance_count != count:
		mm.instance_count = count
	mm.buffer = rows

func close() -> void:
	for batch in [_clouds, _lights]:
		if is_instance_valid(batch):
			batch.queue_free()
	_clouds = null
	_lights = null
	_core_mesh = null
	_core_material = null
	_game = null
	_pool = null
