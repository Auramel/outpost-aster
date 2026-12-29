extends SceneTree
# --headless --fixed-fps 60 --script tests/anubis_roles.gd -- --automated

const K := AsterBug.Kind
const DT := 1. / 60.
var game: Node
var assault: AsterAssault
var player: AsterPlayer
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _sand(x: float, z: float) -> Vector3:
	return Vector3(x, AsterTerrain.surface_height(x, z) + .04, z)

func _spawn(kind: AsterBug.Kind, at: Vector3) -> AsterBug:
	var actor := assault.spawn_enemy(at, kind)
	actor.set_physics_process(false)
	if kind >= K.REAPER:
		_check(actor.rig != null and not actor._parts.is_empty() and not actor._organs.is_empty(), "rig %d" % kind)
		_check(actor.hp == actor.max_hp and actor.hit_point().is_finite(), "vitals %d" % kind)
	return actor

func _step(bug: AsterBug, count: int) -> void:
	for i in count:
		bug._physics_process(DT)

func _break_part(bug: AsterBug, key: String) -> void:
	for i in bug._organs.size():
		var organ := bug._organs[i]
		if bug.rig.organ_key(organ) == key:
			var before := bug.hp
			bug.damage(organ.hp + .1, Vector3.INF, Vector3.UP, INF, i)
			_check(organ.hp == 0. and bug.hp < before and not organ.visuals[0].visible, "functional hit " + key)
			return
	_check(false, "missing " + key)

func _clear() -> void:
	for bug: AsterBug in assault.enemies.duplicate():
		bug.damage(INF, Vector3.INF, Vector3.UP, INF)
	_check(assault.enemies.is_empty() and assault.flyer_count == 0 and assault.ground_count() == 0 and assault.guard_count == 0, "all slots returned")

func _guards() -> void:
	var start := player.global_position
	player.global_position = _sand(0., 62.)
	var guard := _spawn(K.REAPER, _sand(-1., 62.))
	var star := _spawn(K.STARBREAKER, _sand(22., 63.))
	_check(assault.ground_count() == 0 and assault.guard_count == 2, "independent guard quota")
	_check(assault.spawn_enemy(_sand(2., 64.), K.REAPER) == null, "no duplicate post")
	for contact in [1.5, 2.5]:
		guard._attack_target = player
		guard._windup_left = AsterBug.WINDUP_TIME
		guard._update_pose(DT)
		_check(is_equal_approx(guard.rig._player.current_animation_position, contact - .5), "single sickle windup")
		guard._attack_target = null
		guard._windup_left = 0.
		guard._strike_left = AsterBug.STRIKE_TIME
		guard._update_pose(DT)
		_check(is_equal_approx(guard.rig._player.current_animation_position, contact), "alternating sickle contact")
		guard._strike_left = 0.
	var strength := guard._power
	_break_part(guard, "armL")
	_check(guard._power < strength, "weaker sickle")
	_step(guard, 20)
	_check(guard._windup_left > 0., "sickle windup")
	var before := player.hp
	_step(guard, 18)
	_check(player.hp < before, "guard hits intruder")
	_step(star, 12)
	_check(star.state == &"charging" and not assault.supply_jammed, "charge before interruption")
	_step(star, ceili(game.balance.jammer_charge / DT))
	_check(assault.supply_jammed, "supply interrupted")
	game._tick_supply(DT)
	_check(not game.warehouse.fleet_ready and game.warehouse.interdicted and "Звездобой" in game.warehouse.link_status(), "supply hold distinct from weather")
	var core: Node3D = star.rig._pivots["Core"]
	_check(core.is_visible_in_tree(), "mounted core visible")
	_break_part(star, "weapon")
	_check(not core.is_visible_in_tree(), "detached core excluded from direct traces")
	_check(not assault.supply_jammed and star.hp > 0., "disable AA organ")
	game._tick_supply(DT)
	_check(game.warehouse.fleet_ready and not game.warehouse.interdicted, "link restored")
	_clear()
	player.global_position = AsterRedCanyon.route(5)[27]
	assault._watch_hive()
	_check(assault.guard_count == 0, "guard cooldown")
	assault.elapsed += game.balance.guard_restore + 1.
	assault._watch_hive()
	_check(assault.guard_count == 2 and assault.ground_count() == 0, "guard posts restored")
	_clear()
	player.respawn(start, true)

func _planted() -> void:
	for kind in [K.GROUND, K.TANK, K.SUPER_TANK, K.RAM, K.CATAPULT, K.SHOOTER]:
		var bug := _spawn(kind, _sand(2., 46.))
		var at := bug.global_transform
		var scale_before := bug._look.scale
		var family: String = AsterFaunaModels.FAMILIES[kind]
		bug._stride_weight = 1.
		bug._sand_normal = Vector3.UP
		bug._sand_stride = .05
		bug.velocity = Vector3.FORWARD * 3.
		bug._update_pose(DT)
		_check(bug._pose_clip == AsterBug.SUPPORT.get_animation(family + "_run_planted_loop"), family + " run")
		bug._attack_target = player
		bug._windup_left = .1
		bug._update_pose(DT)
		_check(bug._pose_clip == AsterBug.SUPPORT.get_animation(family + "_melee_planted") and is_equal_approx(bug._pose_time, .29), family + " windup")
		bug._attack_target = null
		bug._melee_strike = true
		bug._strike_left = AsterBug.STRIKE_TIME
		bug._update_pose(DT)
		_check(is_equal_approx(bug._pose_time, .39), family + " contact")
		bug._ground_tilt = Vector2(PI / 6., 0)
		bug._death_left = .01
		bug._update_fall(DT)
		_check(bug._pose_clip == AsterBug.SUPPORT.get_animation(family + "_death_planted"), family + " death")
		var flat := bug._pose_clip.position_track_interpolate(0, bug._pose_time)
		_check(bug._look.position.is_equal_approx(flat.rotated(Vector3.RIGHT, PI / 6.)), family + " slope")
		_check(bug.global_transform == at and bug._look.scale.is_equal_approx(scale_before), family + " root and scale")
		_clear()

func _ram_burrow() -> void:
	var start: float = AsterTerrain.FLANK_PASS_Z + game.balance.ram_burrow_length
	var bug := _spawn(K.RAM, _sand(0., start + 1.))
	_step(bug, 1)
	_check(bug.state == &"ram_approach" and bug.is_ground_target(), "surface approach")
	_step(bug, 50)
	_check(bug.state == &"dig" and bug.turret_visible() and bug._look.visible, "digging telegraph")
	_step(bug, 80)
	_check(bug.state == &"burrowing" and not bug.turret_visible() and not bug.is_ground_target(), "below sand")
	_check(bug.collision_layer == 0 and bug._direct_area.collision_layer == 0 and not bug._look.visible, "no direct hits")
	var depth := bug.global_position.z
	_step(bug, 60)
	_check(depth - bug.global_position.z > game.balance.ram_speed, "faster underground")
	for i in 720:
		if bug.state != &"burrowing":
			break
		_step(bug, 1)
	_check(bug.is_ground_target() and bug.turret_visible() and bug._look.visible and absf(bug.global_position.z - AsterTerrain.FLANK_PASS_Z - 1.) < .1, "emerges outside")
	_check(bug.collision_layer == AsterArt.ENEMY and bug._direct_area.collision_layer == AsterArt.BUG_ORGAN, "direct hits restored")
	var gate_hp: float = game.outer_gate.hp
	var strikes := 0
	for i in 720:
		_step(bug, 1)
		if game.outer_gate.hp < gate_hp:
			strikes += 1
			gate_hp = game.outer_gate.hp
			if strikes == 2:
				break
	_check(strikes == 2 and bug.state == &"ram_retreat", "repeated gate strikes")
	bug.global_position = _sand(0., start - 1.)
	bug.state = &"front"
	_step(bug, 5)
	_check(bug.is_ground_target() and bug.state != &"dig" and bug.global_position.z < start - 1., "no second dig")
	_clear()

func _veil() -> void:
	var caller := _spawn(K.STORMCALLER, _sand(0., 52.))
	var inside := _spawn(K.GROUND, _sand(1., 52.))
	var edge := _spawn(K.GROUND, _sand(5.8, 52.))
	var weather: float = game.daylight.storm_strength
	for i in 220:
		caller._screen(DT)
		caller._update_pose(DT)
	_check(caller._fan_time >= 43. / 24. and caller._fan_time < 66. / 24., "open fan loop")
	assault._rebuild_grid()
	_check(edge.global_position.distance_to(caller.global_position) < caller.veil_radius, "edge within visible dust")
	_check(not inside.turret_visible() and edge.turret_visible() and game.daylight.storm_strength == weather, "local concealed centre and visible edge")
	for key in ["Fan-1", "Fan0", "Fan1"]:
		_break_part(caller, key)
	_check(inside.turret_visible() and caller.hp > 0., "fans disable veil immediately")
	_clear()

func _bomber() -> void:
	player.respawn(_sand(0., 45.), true)
	var at := player.global_position
	at.y = game.balance.thunderwing_altitude
	var wing := _spawn(K.THUNDERWING, at) as AsterFlyingBug
	wing._base_victim = player
	_check(wing._cruise_y() > game.balance.flyer_cruise_height and assault.flyer_count == 1, "bomber altitude and slot")
	_break_part(wing, "egg00")
	_step(wing, 40)
	_check(wing.state == &"bombing" and wing.released == 0, "warning before release")
	_step(wing, 90)
	_check(wing.released == 1 and wing._next_egg == 2, "damaged egg skipped")
	_step(wing, ceili(game.balance.egg_delay / DT))
	_check(wing.released == 2, "staggered release")
	var before := player.hp
	_break_part(wing, "wingL")
	_check(wing.hp == 0. and assault.flyer_count == 0 and assault.enemies.is_empty(), "intercept during attack")
	for i in 142:
		await physics_frame
	_check(player.hp < before, "released eggs explode after interception")

func _composition() -> void:
	assault.elapsed = 730.
	assault._special_rng.seed = 751
	game.daylight.set_clock(380.)
	var seen := {}
	for i in 2000:
		seen[assault._reinforcement_kind(false)] = true
		seen[assault._reinforcement_kind(true)] = true
	for kind in [K.RAM, K.GROUND, K.STORMCALLER, K.THUNDERWING]:
		_check(seen.has(kind), "regular role %d" % kind)
	_check(not seen.has(K.REAPER) and not seen.has(K.STARBREAKER), "guards remain at hive")
	game.balance.anubis_enabled = false
	for i in 100:
		for air in [false, true]:
			var at := assault._special_rng.state
			var original := assault._wave_kind(air)
			assault._special_rng.state = at
			_check(assault._reinforcement_kind(air) == original, "baseline unchanged")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file") + 1]
	RenderingServer.render_loop_enabled = false
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	assault = game.assault
	player = game.player
	game.set_physics_process(false)
	assault.set_physics_process(false)
	player.set_physics_process(false)
	await physics_frame
	await physics_frame
	_guards()
	_planted()
	_ram_burrow()
	_veil()
	await _bomber()
	_composition()
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("ASTER ANUBIS checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))
