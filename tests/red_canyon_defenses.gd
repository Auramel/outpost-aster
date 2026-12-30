extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const SECOND_TIER := ["THRESHER_09", "STINGER_02", "THRESHER_07", "STINGER_01", "STINGER_04",
	"THRESHER_08", "STINGER_03", "THRESHER_10"]

var game: Node
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(passed: bool, label: String) -> void:
	checks += 1
	if not passed:
		printerr("FAIL ", label)
		failures += 1

func _run() -> void:
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-defenses-%d.cfg" % OS.get_process_id())
	await _start()
	await _check_garrison()
	if game.turrets.size() == 28:
		await _resupply()
		await _operator_repairs()
		await _gate_pair()
		await _breach()
	await _start()
	_independent_guns()
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("R5 defenses checks=", checks, " failures=", failures)
	quit(int(failures != 0))

func _start() -> void:
	if is_instance_valid(game):
		current_scene = null
		game.free()
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.first_storm_delay = Vector2(10000, 10000)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	await physics_frame
	await physics_frame
	_check(game.turrets.size() == 28 and game.dreadnoughts.size() == 2 and game.turret_sites.size() == 30, "starting roster")
	_check(game.combat_points == 0 and game.active_sites.is_empty(), "no orders or starting credits")
	for kind in AsterTurretTuning.Type.values():
		_check(game.warehouse.stock(kind) == game.warehouse.capacity(kind), "stock intact %d" % kind)
		var tuning: AsterTurretTuning = game.turret_tunings[kind]
		for path in tuning.path_count():
			_check(tuning.upgrade_level(path) == 0, "base rank %d.%d" % [kind, path])
	_check(game.engineering.population() == 1 and game.ammo_fleet.population() == 2, "initial fleets")
	_check(game.find_child("FullOccupancy_Preview", true, false) == null, "preview excluded")
	var lower := [[], []]
	var counts := [0, 0, 0, 0, 0]
	var seen := {}
	for record: Dictionary in AsterOutpost.DEFENSE_POSITIONS.data:
		var id: String = record.id
		var point: Array = record.godot_m
		var at := Vector3(point[0], point[1], point[2])
		var node := game.get_node_or_null(NodePath(id)) as AsterTurretSite
		_check(node != null and not seen.has(id), id + " unique")
		if node == null:
			continue
		seen[id] = true
		var artillery := node.type == AsterTurretTuning.Type.DREADNOUGHT
		var live := is_instance_valid(node.dreadnought) if artillery else is_instance_valid(node.turret)
		var tier: int = node.type + 1
		counts[tier - 1] += 1
		_check(tier == record.tier and node.global_position.distance_to(at) < .001, id + " placement")
		_check(live and not node.building and not node.can_order() and not node._frame, id + " initial state")
		if node.type == AsterTurretTuning.Type.THRESHER and node.wall.is_outwork:
			lower[0 if at.x < 0 else 1].append(at)
		if record.has("foundation_m"):
			var post := game.get_node("RedCanyonFortress/" + id) as MeshInstance3D
			_check(post.global_position.is_equal_approx(at), id + " tower alignment")
		if node.type == AsterTurretTuning.Type.THRESHER:
			_check(live and not node.can_order() and node.turret in node.wall.mounted_turrets
				and node.turret.hp == node.turret.max_hp and node.turret.rounds == node.turret.capacity(),
				id + " ready on wall with full health and ammunition")
		var deck := AsterArt.ray(node.get_world_3d(), at + Vector3.UP * .1, at + Vector3.DOWN * .1, AsterArt.SOLID)
		_check(not deck.is_empty() and absf(deck.position.y - at.y) < .002, id + " socket level")
	_check(lower[0].size() == 4 and lower[1].size() == 5 and game.walls.size() == 14, "lower wall distribution")
	var shortest := INF
	var longest := 0.
	for wing: Array in lower:
		wing.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x)
		var flight: Array = AsterCanyonFortress.FORTRESS_STAIR_FLIGHTS[0 if wing[0].x < 0. else 1]
		var foot := AsterRedCanyon.authored(flight[0])
		var landing := Transform3D(Basis.IDENTITY, Vector3(foot.x, foot.y + .05, foot.z + .85))
		for side: float in [-1., 1.]:
			_check(not game.player.test_move(landing, Vector3.RIGHT * side * 1.86), "operator clears stair on side " + str(side))
		for point: Vector3 in wing:
			_check(absf(point.x - foot.x) > 3.3, "bearing clear of stair landing " + str(point))
		for index in range(1, wing.size()):
			var gap: float = wing[index].distance_to(wing[index - 1])
			shortest = minf(shortest, gap)
			longest = maxf(longest, gap)
	_check(shortest > 6.5 and longest - shortest < .1, "uniform spacing along both wings")
	print("Lower wall spacing ", shortest, "–", longest)
	_check(counts == [13, 4, 7, 4, 2], "site totals")
	var left := -INF
	for index in SECOND_TIER.size():
		var site := game.get_node(SECOND_TIER[index]) as AsterTurretSite
		_check(site.wall == game.walls[[0, 1, 2, 3, 3, 4, 5, 6][index]] and site.position.x > left, "second tier " + site.name)
		left = site.position.x
	print("R5 start ", counts, " installed ", game.turrets.size() + game.dreadnoughts.size())

func _check_garrison() -> void:
	game.set_test_funds()
	var station: Node3D = game.terminals[AsterTuningPanel.Page.BASE]
	game.player.global_position = station.global_position + station.global_basis.z * 1.85
	game.player.position.y = AsterCommandLift.FLOOR_Y + .06
	game.set_tuning(true, AsterTuningPanel.Page.BASE)
	_check(game.tuning_open, "base terminal opens")
	_check(game.hud._tuning.base_tab == AsterTuningPanel.BaseTab.ECONOMY and not game.has_method("purchase_site"), "base opens on upgrades only")
	game.set_tuning(false)
	for index in range(5):
		_check(game.engineering.enqueue(game.combat_points), "engineer order")
	for index in range(8):
		_check(game.ammo_fleet.enqueue(game.combat_points), "loader order")
	_check(not game.engineering.enqueue(game.combat_points) and not game.ammo_fleet.enqueue(game.combat_points), "fleet limits")
	for frame in range(360 * 60):
		if game.engineering.robots.size() == 6 and game.ammo_fleet.drones.size() == 10:
			break
		await physics_frame
	_check(game.engineering.robots.size() == 6 and game.ammo_fleet.drones.size() == 10, "fleet capacity")
	for site: AsterTurretSite in game.turret_sites:
		var mount: Node3D = site.dreadnought if site.type == AsterTurretTuning.Type.DREADNOUGHT else site.turret
		_check(is_instance_valid(mount) and mount.tuning.type == site.type and mount.rounds == mount.capacity()
			and mount.global_position.distance_to(site.global_position) < .001
			and game.get_node_or_null(String(site.name) + "_Installed") == mount
			and not site.can_order(), site.name + " fully constructed")
	_check(game.turrets.size() == 28 and game.dreadnoughts.size() == 2, "full roster")
	print("R5 built ", game.turrets.size() + game.dreadnoughts.size(), " pending ", game.active_sites.size())

func _resupply() -> void:
	var mounts: Array[Node3D] = []
	mounts.append_array(game.turrets)
	mounts.append_array(game.dreadnoughts)
	for turret in mounts:
		turret.rounds = 0
	for frame in range(180 * 60):
		if mounts.all(func(turret: Node3D) -> bool: return turret.rounds > 0):
			break
		await physics_frame
	for turret in mounts:
		_check(turret.rounds > 0, turret.name + " resupplied")
	print("R5 resupplied ", mounts.filter(func(turret: Node3D) -> bool: return turret.rounds > 0).size())

func _operator_repairs() -> void:
	var player: AsterPlayer = game.player
	player.set_tool(2)
	for site: AsterTurretSite in game.turret_sites:
		if site.type == AsterTurretTuning.Type.DREADNOUGHT:
			continue
		var remote := site.service_point.is_finite()
		var base := site.service_point if remote else site.position
		if not remote and site.wall.is_outwork:
			base.y = site.wall.ceiling
		var point := base + Vector3.UP * .26 if remote else site.turret.attack_position()
		var repaired := false
		for side: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.RIGHT, Vector3.LEFT]:
			var approach := base + side * 1.65 + Vector3.UP * .08
			player.position = approach
			player.velocity = Vector3.ZERO
			for tick in range(10):
				await physics_frame
			if not player.is_on_floor() or player.position.distance_to(approach) > .3:
				continue
			var direction := player.eye.global_position.direction_to(point)
			player.rotation.y = atan2(-direction.x, -direction.z)
			player.eye.rotation.x = asin(direction.y)
			player.interaction.refresh()
			if player.interaction.aimed not in [site, site.turret]:
				continue
			site.turret.damage(8.0, INF)
			var before := site.turret.hp
			player.repair_target(1.0 / 60.0)
			repaired = site.turret.hp > before
			site.turret.repair(site.turret.max_hp)
			break
		_check(repaired, site.name + " accessible from a standing repair position")
	player.position = game.SPAWN
	player.velocity = Vector3.ZERO
	player.set_tool(1)

func _breach() -> void:
	for site: AsterTurretSite in game.turret_sites:
		if not is_instance_valid(site.wall) or site.wall.is_gate:
			continue
		var mount := site.turret
		site.wall.damage(site.wall.max_hp, INF)
		await physics_frame
		await physics_frame
		_check(mount.rebuilding and not mount.visible and mount._target_box.collision_layer == 0
			and not site.can_build() and site.wall._solid.collision_layer == 0, site.name + " support lost")
		site.wall.repair(site.wall.max_hp)
		await physics_frame
		await physics_frame
		_check(site.wall.blocking and mount.visible and mount._target_box.collision_layer == AsterArt.TARGET
			and mount.repair(mount.max_hp) and not mount.rebuilding, site.name + " restored")
	print("R5 restored both wall tiers")

func _gate_pair() -> void:
	var gate: AsterStructure = game.gate
	var left: AsterTurret = game.get_node("STINGER_01").turret
	var right: AsterTurret = game.get_node("STINGER_04").turret
	_check(gate.mounted_turrets.size() == 2 and left in gate.mounted_turrets and right in gate.mounted_turrets,
		"both Stingers belong to the same section")
	_check(gate.nearest_turret(left.position) == left and gate.nearest_turret(right.position) == right,
		"ledge attackers choose the nearer live gun")
	for opened in [true, false]:
		_check(gate.toggle_gate(), "gate drive starts")
		for tick in 72:
			await physics_frame
			if not left.visible or not right.visible or left.rebuilding or right.rebuilding:
				_check(false, "both guns stay visible throughout the gate cycle")
				break
		_check(gate.gate_open == opened and left._mount_ready() and right._mount_ready(), "gate leaves move independently")
	gate.damage(gate.max_hp, INF)
	await physics_frame
	await physics_frame
	for mount: AsterTurret in [left,right]:
		_check(mount.rebuilding and not mount.visible and mount.rounds == 0 and not mount.repair(1.0)
			and mount._target_box.collision_layer == 0, mount.name + " lost with the bridge")
	# A drone brings complete loads (18 rounds for a 64-round magazine).
	var payload: int = game.drone_tuning.payload_for(left.tuning.type)
	var loaded := left.capacity() - left.capacity() % payload
	for tick in range(360 * 60):
		if gate.blocking and not left.rebuilding and not right.rebuilding and left.rounds == loaded and right.rounds == loaded:
			break
		await physics_frame
	for mount: AsterTurret in [left,right]:
		print(mount.name, " after repair ", mount.hp, "/", mount.max_hp, " ammo ", mount.rounds, "/", loaded)
		_check(gate.blocking and mount.visible and not mount.rebuilding and mount.hp == mount.max_hp
			and mount.rounds == loaded and mount.has_box and mount._target_box.collision_layer == AsterArt.TARGET,
			mount.name + " rebuilt by engineers and resupplied")

func _independent_guns() -> void:
	var left := game.get_node("STINGER_01") as AsterTurretSite
	var right := game.get_node("STINGER_04") as AsterTurretSite
	game.set_physics_process(false)
	_check(left.turret != right.turret and left.service_point.distance_to(right.service_point) > 1.0,
		"independent guns and repair contacts")
	var hp := left.turret.hp
	right.turret.damage(right.turret.max_hp, INF)
	_check(right.turret.rebuilding and left.turret.hp == hp and is_equal_approx(hp, left.turret.max_hp)
		and left.turret.rounds == left.turret.capacity() and game.gate.nearest_turret(right.position) == left.turret,
		"losing one gun preserves the other")
	game.gate.damage(game.gate.max_hp, INF)
	_check(left.turret.rebuilding and not right.turret.visible and not left.turret.visible, "gate loss disables both")
