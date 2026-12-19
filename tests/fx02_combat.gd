extends SceneTree
## Same test driver for both packs, with and without visible FX.
## --headless --fixed-fps 60 --script ... -- --automated [--hidden]

const GAME := preload("res://scenes/outpost.tscn")
const HP := 100000.0

class Ground extends AsterBug:
	var contacts := 0

	func damage(amount: float, hit := Vector3.INF, normal := Vector3.UP, penetration := 0.0,
			organ_index := -1, area_damage := false, source: Node3D = null, surface: MeshInstance3D = null) -> bool:
		if not area_damage:
			contacts += 1
		return super.damage(amount, hit, normal, penetration, organ_index, area_damage, source, surface)

class Flyer extends AsterFlyingBug:
	var contacts := 0

	func damage(amount: float, hit := Vector3.INF, normal := Vector3.UP, penetration := 0.0,
			organ_index := -1, area_damage := false, source: Node3D = null, surface: MeshInstance3D = null) -> bool:
		if not area_damage:
			contacts += 1
		return super.damage(amount, hit, normal, penetration, organ_index, area_damage, source, surface)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	var game: Node = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 1, 1, 0])
	game.balance.first_storm_delay = Vector2(9999, 9999)
	root.add_child(game)
	current_scene = game
	game.assault.set_physics_process(false)
	game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	var stinger: AsterTurret = game.get_node("STINGER_01").turret
	var aa: AsterTurret = game.get_node("DRAGONFLY_03").turret
	if "--hidden" in OS.get_cmdline_user_args():
		for node in [game.effects, game.dust, game.bug_fx, game.ballistics]:
			node.hide()
		for gun in [stinger, aa]:
			gun.set_fire_fx_visible(false)

	var ground := Ground.new()
	var flyer := Flyer.new()
	game.add_child(ground)
	game.add_child(flyer)
	var point := Vector3(0, 0, 58.081)
	point.y = AsterTerrain.surface_height(point.x, point.z) + .06
	ground.global_position = point
	flyer.global_position = aa.global_position + aa.facing * 22 + Vector3.UP * 14
	ground.setup(game, AsterBug.Kind.GROUND, Vector2.ZERO)
	flyer.setup(game, AsterBug.Kind.FLYER, Vector2.ZERO)
	for bug: AsterBug in [ground, flyer]:
		game.assault.enemies.append(bug)
		bug.set_physics_process(false)
		bug.hp = HP
		for organ in bug._organs:
			organ.max_hp = HP
			organ.hp = HP
	var initial := [stinger.rounds, aa.rounds]
	seed(723)
	var failed := false
	for phase in ["stock", "special"]:
		if phase == "special":
			for gun: AsterTurret in [stinger, aa]:
				for path in gun.tuning.path_count():
					for rank in gun.tuning.level_cap(path):
						if not gun.tuning.apply_upgrade(path):
							failed = true
		for tick in 360:
			await physics_frame
		var shots := [stinger.shots_fired, aa.shots_fired]
		var spent := [initial[0] - stinger.rounds, initial[1] - aa.rounds]
		var hits := [ground.contacts, flyer.contacts]
		var damage := [HP - ground.hp, HP - flyer.hp]
		print("FX02 COMBAT ", phase, " ", JSON.stringify([shots, spent, hits, damage]))
		if spent != shots or hits.min() <= 0 or damage.min() <= 0:
			failed = true
	print("FX02 NEXT RNG ", randi())
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	quit(int(failed))
