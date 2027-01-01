extends SceneTree
# Controlled live weapons and contacts. Run --headless --fixed-fps 60
# --script tests/garrison_combat.gd -- --automated --native-swarm --garrison
# --settings-file <test.cfg>. Movement and autonomous jobs run in garrison_live.
const Director := preload("res://scripts/garrison_director.gd")
const Combat := preload("res://scripts/garrison_combat.gd")
const HMG := preload("res://scripts/manual_hmg.gd")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Config := preload("res://scripts/operator_config.gd")
const DT := 1. / 60.
const K := AsterBug.Kind
const R := AsterRepairTuning.Path
var game: Node
var staff: Director
var combat: Combat
var trial: Node
var pool: AsterSwarmMarch
var player: AsterPlayer
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS ", label)
	else:
		printerr("FAIL ", label)
		failures += 1


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--native-swarm" not in args or "--automated" not in args or "--garrison" not in args or "--settings-file" not in args:
		quit(2)
		return
	AsterSettings.config_path = args[args.find("--settings-file")+1]
	seed(71)
	game = preload("res://scenes/outpost.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.daylight._storm_left = 0.
	game.daylight._storm_wait = 1000.
	game.daylight.set_clock(116., true)
	game.assault.set_physics_process(false)
	game.assault.regular_enabled = false
	game.assault.horde.schedule(INF, 71)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	player = game.player
	player.set_physics_process(false)
	for gun in player.emplacements:
		gun.set_physics_process(false)
	staff = game.garrison
	trial = game.assault.native_match
	if not staff or not trial or not trial.full_native or staff.active < 15:
		printerr("FAIL requires live native match and full posts")
		quit(2)
		return
	trial.set_physics_process(false)
	trial._phase.seed = 71
	pool = trial.pool
	combat = staff.combat
	for i in 4:
		await physics_frame
	await _weapons()
	await _incoming()
	await _stations()
	print("GARRISON COMBAT shots=",combat.shots," blocks=",combat.blocked," repairs=",combat.repairs,
		" target_calls=",combat.target_calls," target_us=",combat.target_us)
	combat = null
	pool = null
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("GARRISON COMBAT checks=",checks," failures=",failures)
	quit(int(failures != 0 or checks < 20))


func _sand(x: float, z: float) -> Vector3:
	return Vector3(x, AsterTerrain.surface_height(x,z) + .04, z)


func _place(m: Dictionary, point: Vector3, duty: StringName) -> void:
	m.body.global_position = point
	m.pos = point
	m.duty = duty
	m.at = true
	m.facing = Vector3.BACK
	m.body.rotation.y = PI


func _steps(n: int) -> void:
	for i in n:
		combat.tick(DT, staff.roster)


func _send(kind: int, point: Vector3) -> int:
	if not trial.send_ground(kind, PackedVector3Array([point,point + Vector3.FORWARD]), 0, Vector2.ZERO, 1.):
		return 0
	pool.reindex()
	return pool.admissions()[0]


func _shot(m: Dictionary) -> AsterBallistics.Round:
	for i in 90:
		_steps(1)
		if m.shot:
			return game.ballistics._rounds.back()
	_check(false, "G03 missing discharge at post %d target %s" % [m.post, m.target])
	return null


func _weapons() -> void:
	var m := staff.roster[3]
	var other := staff.roster[5]
	var base := _sand(0, 50)
	var blocker := _sand(0, 52)
	var side := _sand(-6, 50)
	var target := _send(K.GROUND, _sand(0, 66))
	_check(target != 0, "G03 ground admitted")
	if not target:
		return
	_place(m, base, &"fire")
	var magazine: int = m.magazine
	var stock: int = game.warehouse.stock(m.kind)
	player.global_position = blocker
	await physics_frame
	_steps(40)
	_check(m.magazine == magazine, "G03 player in lane")
	player.global_position = side
	_place(other, blocker, &"")
	await physics_frame
	_steps(40)
	_check(m.magazine == magazine, "G03 ally in lane")
	_place(other, _sand(8, 50), &"")
	for layer: int in [AsterArt.SOLID, AsterArt.ACCESS, AsterArt.TURRET_FIRE_COVER]:
		var cover := AsterArt.collider(game,Vector3(2.,2.,.20),blocker+Vector3.UP,layer)
		await physics_frame
		_steps(40)
		_check(m.magazine == magazine, "G03 no shot through layer %d" % layer)
		cover.free()
	# Narrow low obstacle lies below the eye ray but intersects the muzzle.
	var lip := AsterArt.collider(game,Vector3(1.,.26,.24),base + Vector3(0,1.27,.78), AsterArt.SOLID)
	await physics_frame
	_steps(42)
	_check(m.magazine == magazine and combat.blocked > 0, "G03 muzzle between eye and target blocked")
	lip.free()
	await physics_frame
	var control := _send(K.TANK, _sand(-5, 43))
	_check(control != 0, "G05 armor control admitted")
	var lmg: AsterTuning = player.weapons.tunings[Catalog.Kind.LMG]
	var old_damage := lmg.stat(Catalog.P.DAMAGE)
	var old_penetration: float = game.balance.rifle_penetration
	for upgraded in [false, true]:
		if upgraded:
			_check(player.weapons.enhance(Catalog.Kind.RIFLE), "G05 live ammunition upgrade")
		var guard := _shot(m)
		if not guard:
			return
		var goal := pool.track(target)[0]
		player.eye.look_at(goal)
		player._shot_timer = 0.
		var count: int = game.ballistics._rounds.size()
		player.fire_rifle()
		var human: AsterBallistics.Round = game.ballistics._rounds.back()
		_check(game.ballistics._rounds.size() == count + 1 and human.source == player and guard.source == m.body and
			not human.crew and guard.crew and m.target == target, "G05 independent attribution")
		_check(guard.damage == human.damage and guard.penetration == human.penetration and guard.remaining == human.remaining and
			guard.speed == human.speed and guard.enhanced == upgraded and human.enhanced == upgraded and
			guard.damage == game.balance.rifle_damage + (4. if upgraded else 0.) and
			guard.penetration == old_penetration + (5. if upgraded else 0.) and lmg.stat(Catalog.P.DAMAGE) == old_damage,
			"G05 matching production rounds, single modifier, untouched second caliber " + str(upgraded))
		if control:
			var start := pool.health(control)
			trial.damage.hit(control,-1,guard.damage,Vector3.INF,Vector3.UP,guard.penetration,guard.source)
			var between := pool.health(control)
			trial.damage.hit(control,-1,human.damage,Vector3.INF,Vector3.UP,human.penetration,human.source)
			_check(start > between and is_equal_approx(start-between,between-pool.health(control)),
				"G05 same native body armor receives equal damage " + str(upgraded))
		var hp := pool.health(target)
		game.ballistics.tick(.4)
		_check(pool.health(target) < hp, "G03 live projectile reaches target")
	_check(m.magazine == magazine-2 and game.warehouse.stock(m.kind) == stock, "G04 two debits from magazine only")
	m.magazine = 1
	m.reserve = 2
	if not _shot(m):
		return
	var ticks := ceili(game.balance.rifle_reload / DT)
	_steps(ticks - 1)
	_check(m.magazine == 0 and m.reserve == 2 and m.reload > 0., "G04 no debit before magazine seats")
	_steps(1)
	_check(m.magazine == 2 and m.reserve == 0, "G04 limited refill at real reload time")
	_steps(100)
	var spent := staff.shots
	_steps(90)
	_check(m.magazine == 0 and m.reserve == 0 and staff.shots == spent and game.warehouse.stock(m.kind) == stock,
		"G04 physically empty weapon stops and cannot debit stock")
	m.duty = &""
	for slot: int in [2, 4]:
		var specialist := staff.roster[slot]
		_place(specialist, _sand(3, 50), &"fire")
		var index: int = Catalog.IDS.find(specialist.weapon)
		var tuning: AsterTuning = player.weapons.tunings[index]
		_check(player.weapons.enhance(index), "G05 tune " + str(specialist.weapon))
		var round_fired := _shot(specialist)
		_check(round_fired != null and round_fired.enhanced and round_fired.damage == tuning.stat(Catalog.P.DAMAGE) and
			round_fired.penetration == tuning.stat(Catalog.P.PENETRATION) and round_fired.remaining == tuning.stat(Catalog.P.RANGE),
			"G05 live tuning for " + str(specialist.weapon))
		_place(specialist, staff.points[slot], &"")
	_steps(1)
	trial.orbital(base, 42., game.support)
	_steps(30)


func _incoming() -> void:
	var m := staff.roster[3]
	var center: Vector3 = m.pos + Vector3.UP * .86
	var hp: float = m.hp
	var quill := AsterBugProjectile.new()
	game.add_child(quill)
	quill.set_physics_process(false)
	quill.launch_quill(game, null, center + Vector3.BACK * 2.4, center)
	for i in 5:
		if quill.is_queued_for_deletion():
			break
		quill._physics_process(DT)
	var hit := AsterDamage.after_armor(game.balance.shooter_damage, game.balance.player_armor, game.balance.quill_penetration)
	_check(hit > 0. and is_equal_approx(m.hp,hp-hit), "G03 real quill hits personnel once through normal armor")
	player.global_position = Vector3(0, 7.08, .196)
	var point := _sand(0, 51)
	var enemy := _send(K.GROUND, point)
	_check(enemy != 0 and pool.route_resume(enemy,point,-1), "G03 melee contact admitted")
	await physics_frame
	_steps(1)
	hp = m.hp
	for i in 90:
		trial._advance(DT)
		if m.hp < hp:
			break
	_check(m.hp < hp, "G03 native strike against nearby guard")
	trial.orbital(point, 40., game.support)
	_steps(1)


func _stations() -> void:
	var left: HMG = player.emplacements[0]
	var right: HMG = player.emplacements[3]
	var a := staff.roster[0]
	var b := staff.roster[1]
	var stock: int = game.warehouse.stock(HMG.AMMO)
	_place(a, combat.gun_point(0,false), &"fire")
	_place(b, combat.gun_point(3,false), &"fire")
	_steps(1)
	_check(left.crew == a.id and right.crew == b.id and not left.occupied and not right.occupied, "G14 independent crews")
	left.rounds = 1
	var reserve := left.reserve
	_check(left.crew_aim(Vector3.BACK) and left.crew_trigger(a.id, a.body, Vector3.BACK) and left.rounds == 0 and
		left.reload_left == Config.HMG_RELOAD and left._pending + left.reserve == reserve, "G14 crew spends one actual belt round")
	player.global_position = left.to_global(Vector3(0,0,1.91))
	player.eye.look_at(left.attack_position())
	player.interaction.refresh()
	player.interaction.start()
	_check(player.interaction.usable == left and left.crew == 0 and not left.take_crew(a.id),
		"G14 interaction reserves the occupied post for the player")
	for i in ceili(game.balance.terminal_access_time / DT):
		player.interaction.tick(DT)
		_steps(1)
	_check(player.mounted == left and left.occupied and not left.crew and not left.crew_trigger(a.id,a.body,Vector3.BACK),
		"G14 no second trigger while occupied")
	for i in ceili(Config.HMG_RELOAD / DT) + 1:
		left._physics_process(DT)
	_check(left.rounds + left.reserve == reserve and left.rounds == left.capacity() and
		game.warehouse.stock(HMG.AMMO) == stock, "G04b changing gunner retains a single feed and depot balance")
	left.leave()
	player.global_position = Vector3(0, 7.08, .196)
	_steps(1)
	_check(player.mounted == null and not left.occupied and left.crew == a.id, "G14 return after dismount")
	left.damage(1e6,INF)
	right.damage(1e6,INF)
	_steps(1)
	_check(not left.crew and not right.crew and not left.board() and combat.gun_status(0)==3 and combat.gun_status(3)==3,
		"G06 destroyed stations release both crews")
	_place(a, combat.gun_point(3,true), &"repair")
	b.duty = &""
	_steps(20)
	_check(left.hp == 0. and right.hp == 0., "G06 no remote or cross repair")
	_place(a, combat.gun_point(0,true), &"repair")
	_place(b, combat.gun_point(3,true), &"repair")
	_steps(16)
	_check(left.hp > 0. and right.hp > 0. and is_equal_approx(left.hp,right.hp), "G06 both actual service points")
	right.supported = false
	var old := right.hp
	_steps(2)
	_check(right.hp == old and combat.gun_status(3) == 0, "G06 missing support stops work")
	right.supported = true
	var parent := right.get_parent()
	parent.remove_child(right)
	_steps(2)
	_check(right.hp == old and combat.gun_status(3) == 0 and not combat.gun_point(3,true).is_finite(),
		"G06 removed target cannot receive work")
	parent.add_child(right)
	staff.hit(b.id, 1e6, INF)
	_steps(1)
	_check(right.hp == old and staff.roster[1].is_empty(), "G07 dead operator cannot contribute")
	await _work(left)
	_check(left.rebuilding and game.engineering.work(left,1e6,false) and left.hp == left.max_hp and
		not left.rebuilding and not game.engineering.work(left,1.,true), "G07 clamped once at completion")
	_place(a, combat.gun_point(0,false), &"fire")
	_steps(1)
	_check(left.crew == a.id, "G07 gun available at full HP")
	staff.hit(a.id, 1e6, INF)
	_check(not left.crew, "G14 death relinquishes control before next tick")


func _work(gun: HMG) -> void:
	var engineering: AsterEngineering = game.engineering
	var robot := engineering.robots[0]
	var technician := engineering._service_point(gun)
	robot.global_position = technician
	robot.set_task(gun, false, PackedVector3Array())
	player.set_tool(2)
	player.global_position = gun.to_global(Vector3(1.2,0.,1.16))
	player.eye.look_at(gun.attack_position())
	await physics_frame
	var base_rate := player.repair_tuning.stat(R.RATE)
	var machine := engineering.robot_tuning.stat(AsterEngineeringTuning.Robot.REPAIR)
	for upgraded in [false, true]:
		if upgraded:
			_check(player.repair_tuning.apply_upgrade(R.RATE), "G07 player repair upgrade")
		var rate := player.repair_tuning.stat(R.RATE)
		var factor: float = game.balance.restoration_factor * DT
		var start := gun.hp
		_steps(1)
		var after_guard := gun.hp
		player.repair_target(DT)
		var after_player := gun.hp
		robot.tick(DT)
		var after_robot := gun.hp
		_check((not upgraded or rate > base_rate) and is_equal_approx(after_guard-start,rate*factor) and
			is_equal_approx(after_player-after_guard,rate*factor) and is_equal_approx(after_robot-after_player,machine*factor),
			"G07 operator, manual and KSM rates " + str(upgraded))
		_steps(1)
		robot.tick(DT)
		player.repair_target(DT)
		_check(is_equal_approx(gun.hp-after_robot, (rate*2. + machine)*factor), "G07 concurrent work once each " + str(upgraded))
