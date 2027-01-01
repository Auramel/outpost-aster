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
	_machine_guns()
	await _weapons()
	await _incoming()
	await _stations()
	_wall_fire()
	print("GARRISON COMBAT shots=",combat.shots," blocks=",combat.blocked," repairs=",combat.repairs,
		" target_calls=",combat.target_calls," target_us=",combat.target_us)
	combat = null
	pool = null
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("GARRISON COMBAT checks=",checks," failures=",failures)
	quit(int(failures != 0 or checks < 20))


# Exercise the stock M-75s at their actual rests before any weapon upgrades.
# Only the selected gunner fires. Drain its rounds before the next admission.
func _machine_guns() -> void:
	var middle: Vector3 = (player.emplacements[0].global_position+player.emplacements[1].global_position)*.5
	var gallery := staff.get_node("FiringRest4") as Node3D
	var gate := staff.get_node("FiringRest6") as Node3D
	_check(gallery.global_position.distance_to(middle+Vector3.UP*Combat.Rest.TOP)<.002,"M-75 midway between KP-12 1 and 2")
	_check(absf(gate.global_position.x)<.002 and absf(gate.global_position.z-12.75)<.002,"M-75 on gate axis")
	for slot in [4,6]:
		var m := staff.roster[slot]
		var rest := gallery if slot == 4 else gate
		var point := _sand(rest.global_position.x,82.)
		var target := _send(K.GROUND,point)
		if target == 0:
			_check(false,"M-75 admission %d" % slot)
			return
		var hp := pool.health(target)
		var magazine: int = m.magazine
		var isolated := true
		var open := true
		m.at = true
		m.braced = true
		m.duty = &"fire"
		for step in 90:
			_steps(1)
			if m.view:
				staff._pose(m,DT)
			for round: AsterBallistics.Round in game.ballistics._rounds:
				isolated = isolated and round.source==m.body and round.crew and round.operator_id==&"lmg"
				if round.flight_age == 0.:
					var pivot := Combat.Rest._pivot(staff.points[slot],false)
					open = open and AsterArt.ray(game.get_world_3d(),pivot,round.launch+round.direction*1.6,Combat.COVER).is_empty()
			game.ballistics.tick(DT)
			if pool.health(target)<hp:
				break
		_check(isolated and open and m.magazine<magazine and pool.health(target)<hp,
			"M-75 post %d clear bore and sole projectile source, hp %.1f -> %.1f" % [slot,hp,pool.health(target)])
		# An empty M-75 must play the full 331-frame take (30 Hz).
		# No rounds move between reserve and box before the last tick.
		var action := combat._action[slot]
		var rounds: int = m.magazine
		var reserve: int = m.reserve
		m.magazine = 0
		var held := not combat._personal_ready(m,action,DT)
		for tick in 661:
			var progress: float = m.reload
			if combat._personal_ready(m,action,DT) or m.magazine!=0 or m.reserve!=reserve or m.reload<=progress:
				held = false
				break
		_check(held and combat._personal_ready(m,action,DT) and m.magazine==mini(m.capacity,reserve)
			and m.reserve+m.magazine==reserve,"M-75 seats exactly once after 662 ticks at post %d" % slot)
		m.magazine = rounds
		m.reserve = reserve
		m.reload = 0.
		m.braced = false
		m.duty = &""
		game.ballistics.tick(1.)
		trial.orbital(point,5.,game.support)
		_steps(1)


# Let the native march pick real striking positions against all six sections.
# Freeze the attackers only after the strikes, then isolate the eight rifles.
func _wall_fire() -> void:
	var posts := range(AsterGarrison.OUTWORK, Director.N)
	var attackers := PackedInt64Array()
	var striking := {}
	for m in staff.roster:
		if not m.is_empty():
			m.duty = &""
	for i in posts:
		var at := _sand(staff.points[i].x, 32.)
		var id := _send(K.GROUND, at)
		if not id or not pool.route_resume(id, at, -1):
			_check(false, "wall contact admission %d" % i)
			return
		attackers.append(id)
	for step in 235:
		trial._advance(DT)
		for id in attackers:
			if pool.route_info(pool.resolve(id)).z > 0.:
				striking[id] = true
	_check(striking.size() == posts.size(), "all eight attackers actually struck the wall")
	var health := PackedFloat32Array()
	for id in attackers:
		health.append(pool.health(id))
	for i in posts:
		staff.roster[i].duty = &"fire"
	for step in 90:
		_steps(1)
		game.ballistics.tick(DT)
	for k in posts.size():
		var m := staff.roster[posts[k]]
		_check(m.magazine < m.capacity and health[k] > pool.health(attackers[k]),
			"wall rifle %d discharged and contact %d took projectile damage" % [posts[k], k])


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
	# Two consecutive SV-12 discharges require a whole manual cycle.
	var ticks := ceili(1. / .65 / DT) if m.weapon == &"sniper" else 90
	for i in ticks:
		_steps(1)
		if m.shot:
			return game.ballistics._rounds.back()
	_check(false, "G03 missing discharge at post %d target %s" % [m.post, m.target])
	return null


# Keep the real target and the post's native limits. Moving just the sight
# avoids scenery and other enemies changing either side of the boundary.
func _range(m: Dictionary, target: int, reach: float) -> void:
	var first: int = 4 * m.post
	var rows := combat._posts.slice(first, first + 4)
	var lock := PackedInt64Array([target])
	var exclude := PackedInt64Array([0])
	var center := pool.track(target)[0]
	var limit: float = game.daylight.visual_range(reach, false)
	var valid := is_equal_approx(rows[2].x, limit) and limit <= reach
	for gap: float in [-.02, .02]:
		rows[0] = center - rows[1] * (limit + gap)
		var answer := pool.garrison_targets(rows, lock, exclude, 1, 0)
		valid = valid and answer[0][0] == (target if gap < 0. else 0)
	_check(valid, "G05 native range boundary %s %.1f m" % [m.weapon, reach])


func _parity(guard: AsterBallistics.Round, human: AsterBallistics.Round) -> void:
	_check(guard.crew and not human.crew and guard.operator_id == human.operator_id and
		guard.speed == human.speed and guard.duration == human.duration and guard.remaining == human.remaining and
		guard.damage == human.damage and guard.penetration == human.penetration and guard.payload == human.payload and
		guard.gauss == human.gauss and guard.enhanced == human.enhanced,
		"G05 matching player and crew projectiles " + str(guard.operator_id))


# The moving contact is still visible, but its intercept has just
# passed the sight limit. The muzzle is closer and cannot extend it.
func _lead_limit(m: Dictionary, target: int) -> void:
	var eye := combat._posts[4 * int(m.post)]
	var center := pool.track(target)[0]
	var velocity := Vector3.BACK * 3.
	var original: float = game.balance.rifle_range
	game.balance.rifle_range = eye.distance_to(center) + .10
	var ready := combat._prepare(m.post, m, DT)
	var action := combat._action[m.post]
	var lead := AsterBallistics.intercept(eye, center, velocity, action.speed)
	var magazine: int = m.magazine
	action.heading = eye.direction_to(lead)
	action.trigger = 0.
	action.settle = 0.
	combat._track(m, action, pool, center, velocity, DT)
	_check(ready and eye.distance_to(center) < action.reach and eye.distance_to(lead) > action.reach and
		not m.shot and m.magazine == magazine and action.rejected == target and not action.lock,
		"G05 no extra reach from the muzzle on a receding contact")
	game.balance.rifle_range = original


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
		_parity(guard, human)
		_range(m, target, human.remaining)
		_check(guard.enhanced == upgraded and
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
		if not upgraded:
			_lead_limit(m, target)
		var hp := pool.health(target)
		game.ballistics.tick(.4)
		_check(pool.health(target) < hp, "G03 live projectile reaches target")
	_check(m.magazine == magazine-2 and game.warehouse.stock(m.kind) == stock, "G04 two debits from magazine only")
	m.magazine = 1
	m.reserve = 2
	if not _shot(m):
		return
	player.magazine = 1
	player.reserve = 2
	player._shot_timer = 0.
	player.fire_rifle()
	var ticks := ceili(game.balance.rifle_reload / DT)
	for i in ticks - 1:
		player._advance_reload(DT)
		_steps(1)
	_check(m.magazine == 0 and m.reserve == 2 and m.reload > 0. and player.magazine == 0 and
		player.reserve == 2 and player.reload_left > 0., "G04 no debit before magazine seats")
	player._advance_reload(DT)
	_steps(1)
	_check(m.magazine == 2 and m.reserve == 0 and player.magazine == 2 and player.reserve == 0,
		"G04 player and crew seat the magazine on the same tick")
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
		player.weapons.issue(index)
		for upgraded in [false, true]:
			if upgraded:
				_check(player.weapons.enhance(index), "G05 tune " + str(specialist.weapon))
			var guard := _shot(specialist)
			if not guard:
				return
			player._shot_timer = 0.
			player.fire_rifle()
			var human: AsterBallistics.Round = game.ballistics._rounds.back()
			_parity(guard, human)
			_range(specialist, target, human.remaining)
			var action := combat._action[slot]
			_check(guard.enhanced == upgraded and guard.remaining == tuning.stat(Catalog.P.RANGE) and
				guard.damage == tuning.stat(Catalog.P.DAMAGE) and guard.penetration == tuning.stat(Catalog.P.PENETRATION) and
				specialist.capacity == player.magazine_capacity() and specialist.reserve_cap == player.reserve_capacity() and
				absf(action.trigger - player._shot_timer) <= DT + .00001 and action.reload_time == Catalog.RELOAD[index],
				"G05 matching live feed and cycle " + str(specialist.weapon))
		_place(specialist, staff.points[slot], &"fire")
		specialist.braced = true
		_steps(1)
		var limits := combat._posts[slot * 4 + 2]
		var impulse := Combat.Bipod.sight_kick(Combat.Bipod.impulse_curve(DT)) if index == Catalog.Kind.LMG else 0.
		_check(is_equal_approx(limits.y, cos(deg_to_rad(Config.BIPOD_YAW))) and
			is_equal_approx(combat._action[slot].recoil, impulse),
			"G05 common bipod stops and recoil " + str(specialist.weapon))
		var post := staff.points[slot]
		_check(Combat.Rest.can_aim(post, post+Vector3(0,1.4,10), index) and
			not Combat.Rest.can_aim(post, post+Vector3(9,1.4,10), index) and
			not Combat.Rest.can_aim(post, post+Vector3(0,5,10), index) and
			not Combat.Rest.can_aim(post, post+Vector3(0,-5,10), index),
			"G05 mechanical support stops " + str(specialist.weapon))
		specialist.braced = false
		specialist.duty = &""
	player.weapons.issue(Catalog.Kind.RIFLE)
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
	for gun: HMG in [left, right]:
		_check(gun.support_present() and gun.clear_bore() and gun.standing_spot(Vector3(0,0,1.27)).is_finite(),
			"G14 supported mount, open bore and player access " + str(gun.global_position))
	var point := _sand(0, 66)
	var target := _send(K.GROUND, point)
	_check(target != 0, "G05 mounted range target")
	if target:
		_range(a, target, Config.HMG_RANGE)
		trial.orbital(point, 32., game.support)
	# Isolate each crewed emplacement. No competing shooter can receive credit.
	for m: Dictionary in [a, b]:
		var gun := player.emplacements[m.gun] as HMG
		a.duty = &"fire" if m == a else &""
		b.duty = &"fire" if m == b else &""
		var at := _sand(gun.global_position.x, 94.)
		var id := _send(K.GROUND, at)
		var hp := pool.health(id)
		var rounds := gun.rounds
		for step in 90:
			_steps(1)
			game.ballistics.tick(DT)
			gun._physics_process(DT)
		_check(id != 0 and pool.health(id) < hp and gun.rounds < rounds,
			"G14 live mounted hits from post %d" % m.post)
		trial.orbital(at,5.,game.support)
	a.duty = &"fire"
	_steps(1)
	left.rounds = 1
	var reserve := left.reserve
	_check(left.crew_aim(Vector3.BACK) and left.crew_trigger(a.id, a.body, Vector3.BACK) and left.rounds == 0 and
		left.reload_left == Config.HMG_RELOAD and left._pending + left.reserve == reserve, "G14 crew spends one actual belt round")
	var guard: AsterBallistics.Round = game.ballistics._rounds.back()
	player.global_position = left.to_global(Vector3(0,0,1.91))
	player.eye.look_at(left.attack_position())
	_check(player.interaction.can_reach(left), "G14 original gallery has room behind the gun")
	# Approach along the gallery, beside the operator.
	var approach := left.standing_spot(Vector3(.85,0,1.2))
	_check(approach.is_finite(), "G14 supported side approach")
	if not approach.is_finite():
		return
	player.global_position = approach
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
	_check(left.trigger(true), "G05 mounted player trigger")
	_parity(guard, game.ballistics._rounds.back())
	left.trigger(false)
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
