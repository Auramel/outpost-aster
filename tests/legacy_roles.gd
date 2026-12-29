extends SceneTree

const Kind = AsterBug.Kind
const Zone = AsterDamage.Zone
const Roles := preload("res://scripts/legacy_roles.gd")
const STEP := 1. / 60.
var game: Node
var failures := 0

class Dummy:
	extends Node3D
	var received := 0.
	func damage(amount: float, _penetration: float) -> void:
		received = amount

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", label)
	else:
		print("PASS ", label)

func _run() -> void:
	game = preload("res://scenes/outpost.tscn").instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 1, 2, 4])
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.player.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for gun: AsterTurret in game.turrets:
		gun.rounds = 0
	for frame in 4:
		await physics_frame
	_infantry()
	_siege()
	_air()
	await _delivery()
	_check(game.assault.ground_count() == 0 and game.assault.flyer_count == 0, "all nine kinds released")
	failures += await preload("res://tests/match_teardown.gd").finish(self, game)
	print("ASTER LEGACY ROLES failures=", failures)
	quit(int(failures > 0))

func _spawn(kind: AsterBug.Kind, at: Vector3) -> AsterBug:
	var bug: AsterBug = game.assault.spawn_enemy(at, kind)
	bug.set_physics_process(false)
	return bug

func _cut(bug: AsterBug, zone: int) -> void:
	for index in bug._organs.size():
		var part := bug._organs[index]
		if part.zone == zone and part.hp > 0.:
			bug.damage(part.hp, Vector3.INF, Vector3.UP, INF, index)
			_check(not part.visuals[0].visible, "lost organ %d/%d" % [bug.kind, zone])
			return
	_check(false, "missing organ %d/%d" % [bug.kind, zone])

func _kill(bug: AsterBug) -> void:
	var count: int = game.assault.enemies.size()
	var air: int = game.assault.flyer_count
	var flying := bug.is_airborne()
	bug.damage(1e6, Vector3.INF, Vector3.UP, INF)
	bug.damage(1e6, Vector3.INF, Vector3.UP, INF)
	_check(not game.assault.enemies.has(bug) and game.assault.enemies.size() == count - 1
		and game.assault.flyer_count == air - int(flying), "death releases one slot %d" % bug.kind)

func _rounds() -> int:
	var count := 0
	for child in game.get_children():
		if child is AsterBugProjectile:
			count += 1
	return count

func _infantry() -> void:
	var dummy := Dummy.new()
	game.add_child(dummy)
	var bug := _spawn(Kind.GROUND, Vector3(0, .1, 46))
	bug._attack = 0.
	bug._hit(dummy)
	bug._windup_left *= .5
	bug._update_pose(STEP)
	_check(dummy.received == 0. and bug._forks.size() == 2 and bug._forks[0].rotation.y > .05, "fork windup")
	bug._windup_left = 0.
	bug._hit(dummy)
	var full := dummy.received
	_cut(bug, Zone.TAIL)
	bug._attack = 0.
	bug._hit(dummy)
	bug._windup_left = 0.
	bug._hit(dummy)
	_check(full > dummy.received and is_equal_approx(dummy.received, full * game.balance.claw_damage_factor), "claw fallback")
	_kill(bug)
	game.player.global_position = Vector3(0, 1, 38)
	var shooter := _spawn(Kind.SHOOTER, Vector3(0, 1, 50)) as AsterSpecialBug
	shooter._player_visible = true
	shooter._player_search_left = 1.
	shooter._move(STEP)
	shooter._action_left *= .35
	shooter._update_pose(STEP)
	_check(shooter.state == &"shooter_aim" and shooter._launcher.rotation.x < -.2, "visible launcher preparation")
	var before := _rounds()
	shooter._action_left = 0.
	shooter._move(STEP)
	_check(_rounds() == before + 1, "physical quill")
	_cut(shooter, Zone.QUILL)
	_check(shooter._quills_disabled and shooter.state != &"shooter_aim", "interrupt burst")
	_kill(shooter)
	game.player.alive = false
	var ram := _spawn(Kind.RAM, Vector3(12, .1, 37)) as AsterSpecialBug
	ram._move_ram(STEP)
	_check(ram._target == game.outer_gate, "off-axis ram picks outer gate")
	ram.global_position = game.outer_gate.global_position + Vector3(0, .04, 3.)
	ram._move_ram(STEP)
	ram._update_pose(.10)
	_check(ram.state == &"ram_windup" and ram._prow.rotation.x < 0., "ram lowers head")
	_cut(ram, Zone.LEG)
	_check(ram._leg_speed_factor() < 1., "damaged charge")
	ram._action_left = 0.
	ram._move_ram(STEP)
	_check(ram.state == &"ram_charge", "committed to gate charge")
	_kill(ram)

func _siege() -> void:
	var gun: AsterTurret
	for turret: AsterTurret in game.turrets:
		if turret.tuning.type == AsterTurretTuning.Type.BULBA:
			gun = turret
			break
	var cat := _spawn(Kind.CATAPULT, Vector3(gun.global_position.x, .1, gun.global_position.z + 64.)) as AsterSpecialBug
	cat._move(STEP)
	_check(cat._target is AsterTurret and cat._target.tuning.type == AsterTurretTuning.Type.BULBA
		and cat._throw_range() > game.balance.catapult_range, "battery duel outside ordinary range")
	cat.state = &"catapult_dig"
	cat._action_left = cat.DIG_TIME * .4
	cat._catapult_attack(gun.attack_position(), STEP)
	cat._update_pose(STEP)
	_check(cat._rock.visible and cat._tail.rotation.x > .5, "tail scoop warning")
	_cut(cat, Zone.TAIL)
	_check(not cat.can_throw_rock() and not cat._rock.visible, "scoop disabled")
	_kill(cat)
	var guard := _spawn(Kind.TANK, Vector3(0, .1, 42)) as AsterSpecialBug
	var infantry := _spawn(Kind.GROUND, Vector3(.3, .1, 45))
	game.assault._rebuild_grid()
	guard._screen_swarm()
	guard._update_pose(STEP)
	_check(guard._guard == infantry and guard._guard_gun != null and guard._look.rotation.x < 0., "armoured screen")
	_cut(guard, Zone.LEG)
	_check(guard._leg_speed_factor() < 1., "slow the shield")
	_kill(guard)
	var giant := _spawn(Kind.SUPER_TANK, Vector3(12, .1, 49)) as AsterSpecialBug
	infantry.global_position = giant.global_position + Vector3(1.95, .15, -1.65)
	game.assault._rebuild_grid()
	var start := infantry.global_position
	giant._crush(STEP)
	_check(infantry.global_position.x > start.x and giant._throw_left > 0., "push aside and prepare stone")
	_kill(infantry)
	if not giant._rock:
		_kill(giant)
		return
	_check(giant._rock.global_basis.get_scale().is_equal_approx(Vector3.ONE * AsterBugProjectile.ROCK_SCALE), "held and released stone match")
	giant._throw_left = .05
	giant._update_pose(STEP)
	var before := _rounds()
	giant._crush(.06)
	_check(_rounds() == before + 1, "launched physical stone")
	giant._cooldown = 0.
	giant._crush(STEP)
	_cut(giant, Zone.LEG)
	_check(giant._throw_disabled and giant._throw_left == 0. and not giant._rock.visible, "broken hammer cancels throw")
	giant.hp = giant.max_hp * Roles.RAGE_HP
	giant._crush(STEP)
	giant._crush(STEP)
	_check(giant.enraged and is_equal_approx(giant._speed, game.balance.super_tank_speed * Roles.RAGE_SPEED)
		and is_equal_approx(giant._power, game.balance.super_tank_damage * Roles.RAGE_POWER), "rage applies once")
	var wall: AsterStructure = game.outer_gate
	var hp := wall.hp
	giant.global_position = wall.global_position + Vector3.BACK * giant._wall_standoff()
	giant._attack = 0.
	giant._hit(wall)
	giant._windup_left = 0.
	giant._hit(wall)
	_check(wall.hp < hp, "siege strike")
	_kill(giant)

func _air() -> void:
	var hornet := _spawn(Kind.FLYER, Vector3(0, 8, 52)) as AsterFlyingBug
	game.player.alive = true
	game.player.global_position = Vector3(0, 1, 36)
	hornet._player_visible = true
	var before := _rounds()
	hornet._move(STEP)
	hornet._flight_left = .08
	hornet._update_pose(STEP)
	_check(hornet.state == &"needle_aim" and hornet._needle.rotation.x < -.6 and _rounds() == before, "stylet warning")
	hornet._move(.09)
	hornet._move(STEP)
	_check(_rounds() == before + 1 and hornet._needle_spent, "one needle before closing")
	_cut(hornet, Zone.TAIL)
	hornet._recover(game.player.global_position)
	hornet.state = &"cruise"
	hornet._move(STEP)
	_check(hornet.state != &"needle_aim" and hornet._tail_disabled, "tail loss prevents rearming")
	var bomber := _spawn(Kind.KAMIKAZE, Vector3(0, 5, 40)) as AsterSpecialFlyer
	_check(bomber._cruise_y() < hornet._cruise_y(), "lower ingress")
	_kill(hornet)
	bomber._player_visible = true
	bomber._move(STEP)
	bomber._update_pose(.1)
	_check(bomber.state == &"dive" and bomber._wing_tuck > 0., "sac and wing signal")
	_cut(bomber, Zone.SAC)
	_check(bomber.hp == 0. and not game.assault.enemies.has(bomber) and game.assault.flyer_count == 0, "sac intercept frees slot")

func _delivery() -> void:
	game.player.alive = false
	for interrupt in [true, false]:
		var passenger := _spawn(Kind.GROUND, Vector3(-1, .05, 36))
		var carrier := _spawn(Kind.TRANSPORTER, passenger.global_position + Vector3.UP * 1.4) as AsterSpecialFlyer
		carrier._move(STEP)
		carrier._update_pose(.1)
		_check(carrier.has_passenger() and carrier._talons[0].rotation.z > 0. and carrier._talons[2].rotation.z < 0., "both grips close on passenger")
		var seat := carrier._look.to_local(passenger._look.global_position)
		_check(seat.is_equal_approx(Vector3(0, -1.217, -.451)), "R2 seat follows the carrier visual")
		if interrupt:
			_cut(carrier, Zone.GRIP)
			_check(not carrier.has_passenger() and passenger.transport == null, "grip shot interrupts delivery")
		else:
			carrier.set_physics_process(true)
			for frame in 720:
				if passenger.state == &"transport_fall":
					break
				await physics_frame
			_check(passenger.transport == null and passenger.global_position.z < 0. and passenger.state == &"transport_fall", "same passenger over court")
		_kill(carrier)
		_kill(passenger)
