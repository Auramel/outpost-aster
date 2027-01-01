extends Node

# Shared bridge for the production director and the isolated combat trials.
# Units are generation-tagged handles. Only scene services live on this node.
const VIEW := preload("res://scripts/swarm_march_view.gd")
var full_native := true
var count := 0
var maintained := false
var ground := preload("res://scripts/swarm_ground.gd").new()
var mixed := false
var role_us := PackedInt64Array([0, 0, 0, 0, 0, 0])
var native := true
var routes := preload("res://scripts/swarm_routes.gd").new()
var damage := preload("res://scripts/swarm_damage.gd").new()
var bodies := 0
var areas := 0
var actors := 0
var native_kills := 0
var native_hits := 0
var game: Node
var assault: AsterAssault
var pool := AsterSwarmMarch.new()
var view: VIEW
var offsets := PackedVector2Array()
var goals := PackedVector3Array()
var phases := PackedFloat32Array()
var active := false
var pending := 0
var clock := 0
var frame_clock := 0
var query_cost := 0
var measured := false
var step := 0
var orbital_falls := 0
var space: World3D
var dirty := false

func _bind_pool(starts: PackedVector3Array, rates: PackedFloat32Array) -> bool:
	var sand: AsterRedCanyon.SandStep = game.get_meta(AsterRedCanyon.SAND_STEP)
	var spacing := Vector3(AsterAssault.CELL_SIZE, AsterAssault.SPACING, AsterAssault.TANK_SPACING)
	if not pool.setup(sand.faces, starts, goals, phases, game.balance.ground_speed, spacing):
		return false
	if not pool.battle(space, sand._clearance, rates, AsterRedCanyon.CAVE_THROAT_DEPTH, AsterBalance.MARCH_COMBAT_RADIUS):
		return false
	pending = count
	assault.battle_trial = self
	space.set_meta(&"swarm_battle", self)
	view = VIEW.new()
	add_child(view)
	return true

func install_native(starts: PackedVector3Array, rates: PackedFloat32Array) -> bool:
	if not _bind_pool(starts, rates):
		return false
	if mixed:
		if not ground.prepare(game, pool, view, damage, maintained):
			return false
		ground.start(game, pool)
		pending -= ground.reserve_slots
	elif not view.setup(game, count + (count if maintained else 0), true, pool):
		return false
	routes.setup(game, pool, offsets)
	damage.setup(game, pool)
	damage.died.connect(_award)
	if ground.air.active:
		weather(game.daylight.storm_active())
		if not ground.air.deploy(pool):
			return false
		sync_passengers()
	pool.reindex()
	view.render_parts(null)
	return pool.population()[0] == pending

func weather(storm: bool) -> void:
	if not ground.air.active:
		return
	var lit: bool = game.player.flashlight.visible or game.player._firing_visual > 0.
	pool.air_weather(storm, game.daylight.visual_range(game.balance.air_sight_range, false, lit))
	if storm != ground.air.storm:
		ground.air.storm = storm
		for event: Dictionary in pool.role_events():
			role_event(event)
		sync_passengers()

func sync_passengers() -> void:
	var current := pool.passenger_revision()
	if current != ground.air.last_revision:
		ground.air.last_revision = current
		game.passenger_changed.emit()

func role_event(event: Dictionary) -> void:
	if event.type == "air_loss":
		_casualty(event.id, null, event.from, event.value != 0.)
	else:
		ground.dispatch(game, pool, event)

func _audit(node: Node) -> void:
	if node is AsterBug:
		actors += 1
	if node is Area3D or node is CharacterBody3D:
		var parent := node
		var enemy: bool = (node.collision_layer & (AsterArt.ENEMY | AsterArt.BUG_ORGAN)) != 0
		while parent != null and parent != game:
			if enemy or parent is AsterBug:
				areas += int(node is Area3D)
				bodies += int(node is CharacterBody3D)
				break
			parent = parent.get_parent()

func _award(id: int, source: Node3D, _area: bool, at: Vector3) -> void:
	_casualty(id, source, at, true)

func _casualty(id: int, source: Node3D, at: Vector3, award: bool) -> void:
	_record_loss(id)
	pending -= 1
	if source is AsterTurret:
		native_kills += 1
	var k := AsterBug.Kind.GROUND
	if mixed:
		k = pool.slot_kind(int(id & 0xffffffff) - 1)
		ground.defeated(game, id, k, maintained)
	if award:
		assault.bug_defeated.emit(at, k, source)
	else:
		ground.air.casualties += 1
	if k == AsterBug.Kind.KAMIKAZE and not game.lost:
		var point := at + Vector3.UP * .64
		ground.events["detonations"] = ground.events.get("detonations", 0) + 1
		game.effects.kamikaze_impact(point, game.balance.kamikaze_radius)
		# The original blast only hurts the garrison. Friendly rock and
		# egg impacts can still trigger any number of separate detonations.
		game.bug_blast(point, game.balance.kamikaze_damage, game.balance.kamikaze_radius,
			false, game.balance.kamikaze_penetration)

func bullet(hit: Dictionary, amount: float, penetration: float, source: Node3D) -> bool:
	var before := Time.get_ticks_usec()
	if source is AsterTurret and pool.resolve(hit.swarm_id) >= 0:
		native_hits += 1
	var glanced := damage.hit(hit.swarm_id, hit.part, amount, hit.position, hit.normal, penetration, source)
	query_cost += Time.get_ticks_usec() - before
	return glanced

func splash(point: Vector3, normal: Vector3, amount: float, radius: float, penetration: float, source: Node3D, blast := false, fragments := false, direct := 0) -> void:
	var before := Time.get_ticks_usec()
	var batch := pool.area_hits(point, normal, amount, radius, penetration, blast, AsterArt.SOLID, source == game.support, fragments, direct)
	var contacts: PackedVector3Array = batch[0]
	var kills: PackedInt64Array = batch[1]
	for i in kills.size():
		var outward := point.direction_to(contacts[i]) if blast or fragments else contacts[i].direction_to(point)
		if fragments:
			game.effects.payload_fx.spray(contacts[i], outward, 4, 3.2, .085, Color("#ffdea2"))
		else:
			game.bug_fx.spray(contacts[i] + outward * .036, outward, kills[i] != 0)
		if kills[i]:
			_award(kills[i], source, true, batch[2][i])
	if not contacts.is_empty() and source == game.player and game.player.alive:
		game.player.hit_armored = false
		game.player.hit_flash = .16
	query_cost += Time.get_ticks_usec() - before

func select_target(gun: AsterTurret, pivot: Vector3, reach: float) -> int:
	if not pending:
		return 0
	var before := Time.get_ticks_usec()
	var indirect := gun.tuning.type == AsterTurretTuning.Type.BULBA
	var radius := gun.tuning.rocket_radius() if indirect else 0.
	var impacts: PackedVector3Array = game.ballistics.rocket_impacts() if indirect else PackedVector3Array()
	var ids := pool.rank_gun(pivot, reach, radius, AsterTerrain.FRONT_APPROACH_Z, game.balance.bulba_group_minimum,
		game.balance.bulba_overlap_penalty, impacts, gun.tuning.type)
	# The carriage cannot move during this scan. Resolve the second
	# bore lazily, only when the first shot path is obstructed.
	var side := gun._launch_side()
	var muzzle := gun._muzzle(side) if not indirect and not ids.is_empty() else Vector3.ZERO
	var alternate := Vector3.INF
	var result := 0
	for id in ids:
		var pair := pool.track(id)
		var point := gun._intercept(pivot, pair[0], pair[1], muzzle.z)
		if indirect:
			if game.daylight.storm_strength > 0. and pivot.distance_squared_to(point) > reach * reach:
				continue
			if gun._clear_bulba(space, pivot, point, side):
				result = id
				break
		else:
			var direction := pivot.direction_to(point)
			var aim := Basis(Vector3.UP, atan2(-direction.x, -direction.z)) * Basis(Vector3.RIGHT, asin(direction.y))
			var tip := pivot + aim * muzzle
			if gun._clear_shot_path(space, pivot, tip, gun._intercept(tip, pair[0], pair[1], 0.)):
				result = id
				break
			if gun.tuning.type != AsterTurretTuning.Type.STINGER:
				if alternate == Vector3.INF:
					alternate = gun._muzzle(-side)
				tip = pivot + aim * alternate
				if gun._clear_shot_path(space, pivot, tip, gun._intercept(tip, pair[0], pair[1], 0.)):
					result = id
					break
	query_cost += Time.get_ticks_usec() - before
	return result

func _record_loss(_id: int) -> void:
	pass

func orbital(center: Vector3, radius: float, source: Node3D) -> void:
	if not pending:
		return
	var before := Time.get_ticks_usec()
	var points := pool.positions()
	var victims := pool.along(center, center, radius, true)
	var handles := PackedInt64Array()
	for slot in victims:
		handles.append(pool.handle(slot))
	var index := 0
	for i in pool.orbital(center, radius, AsterBug.FALL_TIME):
		orbital_falls += 1
		_orbital_loss(handles[index], i, source, points[i])
		index += 1
	query_cost += Time.get_ticks_usec() - before

func _orbital_loss(id: int, _slot: int, source: Node3D, at: Vector3) -> void:
	_award(id, source, true, at)

func trace(from: Vector3, to: Vector3) -> Dictionary:
	if not pending:
		return {}
	var before := Time.get_ticks_usec()
	var result := pool.trace(from, to)
	query_cost += Time.get_ticks_usec() - before
	return result

func _advance(delta: float) -> void:
	pool.decay(delta)
	damage.advance(delta)
	if maintained and pending < count:
		_replenish()
	if mixed:
		var previous := _mark(0, clock)
		ground.roles.before_step()
		previous = _mark(1, previous)
		routes.advance(delta)
		previous = _mark(2, previous)
		ground.roles.after_step()
		if maintained and pending < count:
			_replenish()
		previous = _mark(3, previous)
		pool.reindex()
		_mark(4, previous)
	else:
		routes.advance(delta)
		pool.reindex()

func _replenish() -> void:
	# Overridden only by the measured reserve scenario.
	pass

func _mark(index: int, start: int) -> int:
	var now := Time.get_ticks_usec()
	if measured:
		role_us[index] += now - start
	return now

func _render() -> void:
	frame_clock = Time.get_ticks_usec()
	if pending > 0 or dirty:
		var camera := get_viewport().get_camera_3d()
		if full_native:
			# A station preview draws the same world from another angle.
			# Leave frustum and LOD selection to each viewport on that frame.
			for preview in game.recon.station.previews:
				if preview.render_target_update_mode != SubViewport.UPDATE_DISABLED:
					camera = null
					break
			view.render_parts(camera)
		else:
			view.update_instances(pool.instances())
		dirty = false
		if pending == 0 and pool.falling_count() == 0:
			view.hide()

func _exit_tree() -> void:
	if full_native and space and space.has_meta(&"swarm_routes"):
		space.remove_meta(&"swarm_routes")
	if space and space.has_meta(&"swarm_battle") and space.get_meta(&"swarm_battle") == self:
		space.remove_meta(&"swarm_battle")
