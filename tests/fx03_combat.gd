extends SceneTree
## Same external driver for both packs. Use --fx03 for additional B-only assertions.
## --headless --fixed-fps 60 --script ... -- --automated [--hidden] [--fx03]

const Type = AsterTurretTuning.Type
const Payload = AsterTurretTuning.Payload
const Bulba = AsterTurretTuning.BulbaPath
const HP := 100000.0

# Observe the real impact arguments and resulting splash damage, including misses.
class Battle extends "res://scripts/game.gd":
	var step := 0
	var guns: Array = []
	var contacts := [0, 0, 0, 0, 0, 0]
	var damage_done := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var impacts := HashingContext.new()

	func artillery_impact(point: Vector3, normal: Vector3, damage: float, radius: float, rocket := false,
			penetration := 0.0, payload := AsterTurretTuning.Payload.STANDARD, source: Node3D = null) -> void:
		var before := _health()
		super.artillery_impact(point, normal, damage, radius, rocket, penetration, payload, source)
		var after := _health()
		var mount := guns.find(source)
		contacts[mount] += 1
		for i in before.size():
			damage_done[mount] += before[i] - after[i]
		impacts.update(var_to_bytes([step, mount, point, normal, damage, radius, rocket, penetration, payload, before, after]))

	func _health() -> Array:
		var result := []
		for bug in assault.enemies:
			result.append(bug.hp)
		return result

var game: Battle
var failed := false
var hidden := false
var fx03 := false
var ticks := [[], [], [], [], [], []]
var paths := HashingContext.new()
var last_launch := -100
var samples := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL at step ", game.step, " ", label)

func _run() -> void:
	hidden = "--hidden" in OS.get_cmdline_user_args()
	fx03 = "--fx03" in OS.get_cmdline_user_args()
	seed(723)
	game = Battle.new()
	game.balance = preload("res://scenes/balance.tres").duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 0, 0, 4])
	game.balance.first_storm_delay = Vector2(9999, 9999)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	for site: AsterTurretSite in game.turret_sites:
		if site.type == Type.DREADNOUGHT:
			site.begin()
			site.repair(game.balance.construction_work[site.type])
	game.guns.append_array(game.turrets)
	game.guns.append_array(game.dreadnoughts)
	_check(game.guns.size() == 6, "four launchers and two roof guns")
	# The fourth launcher can only fire two of its last five rockets.
	game.turrets[3].rounds = 9
	var initial := []
	for gun in game.guns:
		initial.append(gun.rounds)
		if hidden and gun.has_method("set_fire_fx_visible"):
			gun.set_fire_fx_visible(false)
		if fx03:
			_check(gun.charge.last_bore == -1 and Array(gun.charge.heat).max() == 0.0, "fresh mount is cold")
	if hidden:
		for node in [game.effects, game.dust, game.bug_fx, game.ballistics]:
			node.hide()
	# The east roof gun needs a group beyond the parapet for both barrels.
	for point in [Vector2(-12,54), Vector2(-10.8,54), Vector2(-9.6,54), Vector2(22,54), Vector2(23.2,54),
			Vector2(24.4,54), Vector2(20,72), Vector2(21.2,72), Vector2(22.4,72)]:
		var bug := game.assault.spawn_enemy(Vector3(point.x, 0.0, point.y), AsterBug.Kind.GROUND)
		bug.set_physics_process(false)
		bug.hp = HP
		for organ in bug._organs:
			organ.max_hp = HP
			organ.hp = HP
	game.impacts.start(HashingContext.HASH_SHA256)
	paths.start(HashingContext.HASH_SHA256)
	await physics_frame
	seed(723)
	for phase in 3:
		if phase > 0:
			_check(game.turret_tunings[Type.BULBA].apply_upgrade(Bulba.SALVO_SIZE), "salvo size upgrade")
		if phase == 2:
			for kind in [Type.BULBA, Type.DREADNOUGHT]:
				_check(game.turret_tunings[kind].apply_upgrade(Bulba.SPECIAL_AMMO), "special payload")
		while game.step < [480, 1380, 2460][phase]:
			game.step += 1
			await physics_frame
			_sample(phase)
		var shots := []
		var spent := []
		for i in game.guns.size():
			shots.append(game.guns[i].shots_fired)
			spent.append(initial[i] - game.guns[i].rounds)
			_check(ticks[i].size() == shots[i], "one round per shot")
		print("FX03 STEP ", game.step, " shots=", shots, " spent=", spent,
			" impacts=", game.contacts, " damage=", game.damage_done)
		var expected := [[3,3,3,3,1,1], [7,7,7,7,1,1], [12,12,12,9,2,2]][phase] as Array
		_check(shots == expected and spent == expected, "salvo sizes, partial salvo and independent reload")
		_check(game.contacts == shots and game.damage_done.min() > 0.0, "all rounds resolved with damage per gun")
		_check(game.ballistics._rounds.is_empty() and game.ballistics._cases.is_empty(), "no stray rounds or cases")
	print("FX03 TICKS ", ticks)
	print("FX03 TRAJECTORIES ", samples, " ", paths.finish().hex_encode())
	print("FX03 IMPACTS ", game.impacts.finish().hex_encode())
	print("FX03 NEXT RNG ", randi())
	if fx03:
		_lifecycle()
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed))

func _sample(phase: int) -> void:
	for bullet in game.ballistics._rounds:
		var mount := game.guns.find(bullet.source)
		samples += 1
		paths.update(var_to_bytes([game.step, mount, bullet.payload, bullet.position, bullet.direction,
			bullet.velocity, bullet.traveled, bullet.remaining]))
		if bullet.traveled > 0.0:
			continue
		var rocket := mount < 4
		var special := Payload.CLUSTER if rocket else Payload.HIGH_EXPLOSIVE
		_check(bullet.payload == (special if phase == 2 else Payload.STANDARD), "payload at launch")
		if rocket:
			_check(game.step - last_launch >= ceili(60.0 * game.ROCKET_LAUNCH_GAP), "global launch gap")
			last_launch = game.step
		if fx03:
			var charge = game.guns[mount].charge
			var bore: int = ticks[mount].size() % (12 if rocket else 2)
			_check(charge.last_bore == bore and is_equal_approx(charge.heat[bore], .58 if rocket else .85),
				"only accepted shots heat the expected bore")
			_check(charge._skins[bore % 2].piece.visible != hidden, "heat follows visibility")
		ticks[mount].append(game.step)

func _lifecycle() -> void:
	# Two competing launchers on the very same step, after the measured window.
	var a := game.turrets[0]
	var b := game.turrets[1]
	var aim := game.assault.enemies[0].hit_point()
	for gun in [a, b]:
		gun.rounds = 1
		gun._salvo_aim = aim
		gun._salvo_left = 1
	a._launch_bulba(a.detection_range(), 1.)
	var slot := game.effects._next
	var before = b.charge.heat.duplicate()
	b._launch_bulba(b.detection_range(), 1.)
	_check(game.effects._next == slot and game.ballistics._rounds.size() == 1 and b.rounds == 1
		and b.charge.heat == before and b._salvo_left == 1, "denied launch has no effect")
	_check(a.charge.last_bore == 0 and a.charge.heat[0] > 0.0 and a.rounds == 0, "cycle wraps after 12")
	before = a.charge.heat.duplicate()
	_check(a.tuning.apply_upgrade(Bulba.CAPACITY) and a.start_drone_reload(2) == 2
		and a.charge.heat == before, "rank and supply keep heat")
	a.tick(.2, [])
	_check(a.charge.heat[0] > 0.0 and a.charge.heat[0] < before[0], "cooling while empty and reloading")
	a.destroy()
	_check(Array(a.charge.heat).max() == 0.0 and a.charge.last_bore == -1, "wreck resets heat")
	_check(a.repair(a.max_hp) and not a.rebuilding and Array(a.charge.heat).max() == 0.0, "repair stays cold")
	var cannon := game.dreadnoughts[0]
	before = cannon.charge.heat.duplicate()
	_check(before[1] > 0.0 and cannon.tuning.apply_upgrade(AsterTurretTuning.SupportPath.CAPACITY)
		and cannon.start_drone_reload(2) == 2 and cannon.charge.heat == before, "T5 supply and rank keep heat")
	cannon.rounds = 0
	cannon.tick(20.0, 0.0)
	_check(Array(cannon.charge.heat).max() == 0.0, "T5 cools when idle")
