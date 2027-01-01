extends SceneTree

# --headless --fixed-fps 60 --script tests/canyon_arsenal.gd -- --automated
# Controlled fixtures. tests/siege_probe.gd covers the unmodified assault.
const GAME := preload("res://scenes/outpost.tscn")
const Kind := AsterBug.Kind
const Type := AsterTurretTuning.Type
const Payload := AsterTurretTuning.Payload
const Path := AsterTurretTuning.Path
const Zone := AsterDamage.Zone
const T1_BC := [1000, 1400, 2000, 2800, 3800, 5000]
const T3_BC := [1350, 2215, 3513, 5243, 7405, 10000]
const T1_RATES := [7.2, 8.28, 9.9, 12.06, 14.76, 18.]
const DT := 1. / 60.
var game: Node
var t1: AsterTurret
var t3: AsterTurret
var ammo: AsterBallistics
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	if not "--automated" in OS.get_cmdline_user_args():
		quit(2)
		return
	seed(723)
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	t1 = game.get_node("THRESHER_01").turret
	t3 = game.get_node("DRAGONFLY_03").turret
	ammo = game.ballistics
	await physics_frame
	_ranks()
	_partial_load()
	_thresher()
	_armor()
	for special in [false, true]:
		if special:
			t3.tuning.apply_upgrade(Path.SPECIAL_AMMO)
		for kind in [Kind.FLYER, Kind.KAMIKAZE, Kind.TRANSPORTER]:
			for damage: float in [7., 7. / 1.5, 6.5]:
				await _flak(kind, damage)
	await _crossing()
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER ARSENAL checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _ranks() -> void:
	for rank in 6:
		if rank:
			for mount in [t1, t3]:
				mount.tuning.apply_upgrade(Path.RATE)
				mount.tuning.apply_upgrade(Path.CAPACITY)
		_check(t1.capacity() == T1_BC[rank] and t3.capacity() == T3_BC[rank], "capacity rank " + str(rank))
		_check(is_equal_approx(t1.tuning.firing_rate(), T1_RATES[rank]), "T1 rate " + str(rank))
		_check(t1.rounds == 1000 and t3.rounds == 1350, "upgrades grant no rounds")
		print("RANK ", rank, " T1=", t1.tuning.firing_rate(), "/", t1.capacity(), " T3=", t3.tuning.firing_rate(), "/", t3.capacity())
	_check(t3.tuning.firing_rate() == 48. and t3.tuning.damage() == 6.5, "T3 unrounded and 48 total")

func _partial_load() -> void:
	var warehouse: AsterSupply = game.warehouse
	var start := warehouse.stock(Type.THRESHER)
	warehouse.take(Type.THRESHER, start - 137)
	var quantity := warehouse.take(Type.THRESHER, 200)
	var loaded := t1.rounds
	_check(quantity == 137 and t1.start_drone_reload(quantity) == 137 and t1.rounds == loaded, "partial delivery pending")
	t1.tick(t1.reload_left + .01, [])
	_check(t1.rounds == loaded + 137 and warehouse.stock(Type.THRESHER) == 0, "partial load preserves stock")
	warehouse.return_rounds(Type.THRESHER, start - 137)

func _thresher() -> void:
	# Freeze one ground target on the barrel axis. Here we count emitted
	# rounds and alternating muzzle snapshots, independent of target health.
	var pivot := t1._head.global_position
	var aim := pivot - t1._head.global_basis.z * 20.
	var bug: AsterBug = game.assault.spawn_enemy(aim)
	bug.set_physics_process(false)
	bug.global_position += aim - bug.hit_point()
	bug.velocity = Vector3.ZERO
	for hz in [60, 15, 120]:
		t1._search = 0.
		t1._set_elevation(0.)
		# Begin halfway through one firing interval, avoiding edge rounding.
		t1._shot_timer = .5 / t1.tuning.firing_rate()
		var before := t1.rounds
		var start := t1.shots_fired
		var alternates := true
		for i in 10 * hz:
			t1.tick(1. / hz, [bug])
			while not ammo._rounds.is_empty():
				var shot := ammo._rounds[0]
				var right := (t1.shots_fired - ammo._rounds.size()) % 2 == 0
				alternates = alternates and (t1._head.to_local(shot.launch).x > 0.) == right
				ammo._rounds.pop_front()
		var count := t1.shots_fired - start
		print("T1 hz=", hz, " shots in 10s=", count, " alternating=", alternates)
		_check(alternates and count == 180 and before - t1.rounds == count, "T1 cadence and debit " + str(hz))
	bug.damage(bug.hp, Vector3.INF, Vector3.UP, INF)

func _armor() -> void:
	var balance := game.balance as AsterBalance
	var sniper: AsterTuning = game.player.weapons.tunings[1]
	var t2 := AsterTurretTuning.new(balance, Type.STINGER)
	for rank in 5:
		t2.apply_upgrade(AsterTurretTuning.StingerPath.PENETRATION)
	_check(is_equal_approx(t2.firing_rate(), .52) and t2.damage() == 119. and t2.penetration() == 80., "T2 maximum standard")
	t2.apply_upgrade(Path.SPECIAL_AMMO)
	_check(t2.penetration() > balance.super_tank_zone_armor[Zone.BODY]
		and t2.penetration() < balance.super_tank_zone_armor[Zone.HEAD], "only some plates defeated")
	_check(sniper.stat(AsterRifleTuning.Path.PENETRATION) == 68. and sniper.stat(AsterRifleTuning.Path.DAMAGE) == 125., "S12 independent")
	for kind in [Kind.TANK, Kind.SUPER_TANK]:
		var hp := balance.tank_hp if kind == Kind.TANK else balance.super_tank_hp
		for profile in [Vector2(83., 48.), Vector2(83., 88.), Vector2(83., 72.), Vector2(83., 112.),
				Vector2(t2.damage(), 80.), Vector2(t2.damage(), t2.penetration())]:
			var hits := PackedInt32Array()
			for zone in [Zone.BODY, Zone.HEAD, Zone.BACK, Zone.SIDE]:
				var dealt := AsterDamage.after_armor(profile.x, balance.bug_armor(kind)[zone], profile.y)
				hits.append(ceili(hp / dealt))
			print("T2 ", Kind.keys()[kind], " dmg/pen=", profile, " rounds(body/head/back/side)=", hits)

func _flak(kind: AsterBug.Kind, damage: float) -> void:
	# A fresh static target and an identical seed for historical and current damage settings.
	# Count actual shots, including ones already airborne on the lethal tick.
	seed(723)
	game.balance.dragonfly_damage = damage
	var pivot := t3._head.global_position
	var point := pivot + Vector3(0, 18, 30)
	var bug: AsterBug = game.assault.spawn_enemy(point, kind)
	bug.set_physics_process(false)
	bug.global_position += point - bug.hit_point()
	bug.velocity = Vector3.ZERO
	t3._head.rotation.y = PI
	t3._set_elevation(atan2(18., 30.))
	t3._search = 0.
	t3._shot_timer = 0.
	t3._kick = 0.
	t3._pose_recoil(t3._carriage, 0.)
	t3._pose_recoil(t3._visual_carriage, 0.)
	t3.rounds = t3.capacity()
	t3.shots_fired = 0
	await physics_frame
	await physics_frame
	var pen := t3.tuning.penetration()
	var hp := bug.hp
	var armor: float = game.balance.bug_armor(kind)[Zone.BODY]
	var expected := AsterDamage.after_armor(damage, armor, pen)
	bug.damage(damage, Vector3.INF, Vector3.UP, pen)
	var direct := hp - bug.hp
	_check(is_equal_approx(expected, direct), "T3 direct")
	bug.hp = hp
	var fragment := 0.
	if t3.tuning.payload() == Payload.FRAGMENTATION:
		game.special_round_impact(Payload.FRAGMENTATION, point + Vector3.RIGHT * 2., Vector3.UP, damage, pen, null, false, t3)
		fragment = hp - bug.hp
		_check(is_equal_approx(fragment, AsterDamage.after_armor(damage * .72 * .725, armor, pen)), "T3 fragments at 2m")
		bug.hp = hp
	seed(723)
	var ticks := 0
	while bug.hp > 0. and ticks < 2500:
		ammo.tick(DT)
		t3.tick(DT, [bug])
		ticks += 1
	print("T3 ", Kind.keys()[kind], " dmg=", damage, " pen=", pen, " direct=", direct, " fragment=", fragment,
		" body_hits=", ceili(hp / expected), " fired=", t3.shots_fired, " seconds=", snappedf(ticks * DT, .001))
	_check(bug.hp <= 0. and t3.capacity() - t3.rounds == t3.shots_fired and bug.killed_by == t3, "T3 flight and debit")
	ammo.tick(3.)
	await physics_frame


func _crossing() -> void:
	# A target climbing across the line of sight. Only the first projectile
	# is allowed to fly, and the bug actually moves between physics steps.
	var pivot := t3._head.global_position
	var point := pivot + Vector3(0, 18, 42)
	var bug: AsterBug = game.assault.spawn_enemy(point, Kind.FLYER)
	bug.set_physics_process(false)
	bug.global_position += point - bug.hit_point()
	bug.velocity = Vector3(8.1, 3., 0.)
	t3._search = 0.
	t3._shot_timer = 0.
	t3._kick = 0.
	t3._pose_recoil(t3._carriage, 0.)
	t3._pose_recoil(t3._visual_carriage, 0.)
	for rank in 5:
		t3.tuning.apply_upgrade(Path.STABILITY)
	seed(723)
	await physics_frame
	await physics_frame
	var before := bug.hp
	for i in 60:
		t3.tick(DT, [bug])
		if not ammo._rounds.is_empty():
			break
	_check(ammo._rounds.size() == 1, "T3 fired on climbing flyer")
	if ammo._rounds.is_empty():
		return
	var shot := ammo._rounds[0]
	for i in 120:
		bug.global_position += bug.velocity * DT
		await physics_frame
		ammo.tick(DT)
		if ammo._rounds.is_empty():
			break
	_check(bug.hp < before and bug.hit_point().x > point.x + 1.5 and bug.hit_point().y > point.y + .5, "T3 climbing crossing contact")
	print("T3 crossing offset=", bug.hit_point() - point, " time=", shot.flight_age, " damage=", before - bug.hp)
