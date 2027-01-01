extends SceneTree

# --headless --fixed-fps 60 --script tests/canyon_trajectory.gd -- --automated
# A high, empty test range isolates the game's real rounds and muzzle snapshots.
const GAME := preload("res://scenes/outpost.tscn")
const Catalog := preload("res://scripts/weapon_tuning.gd")
const Kind := Catalog.Kind
const Type := AsterTurretTuning.Type
const Payload := AsterTurretTuning.Payload
const Path := Catalog.P
const START := Vector3(0, 100, 0)
const SPEEDS := {&"rifle":145., &"sniper":365., &"launcher":100., &"lmg":158., &"shotgun":115., &"hmg":180.,
	&"T1":162., &"T2":365., &"T3":190., &"T5":150.}

var game: Node
var player: AsterPlayer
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
	var args := OS.get_cmdline_user_args()
	if not "--automated" in args:
		quit(2)
		return
	if "--settings-file" in args:
		AsterSettings.config_path = args[args.find("--settings-file")+1]
	game = GAME.instantiate()
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	ammo = game.ballistics
	player = game.player
	player.global_position = START
	player.rotation = Vector3.ZERO
	player.eye.rotation = Vector3.ZERO
	await physics_frame
	await physics_frame
	_profiles()
	await _thin_cover()
	_groups()
	_twin_shells()
	current_scene = null
	game.free()
	for tick in 6:
		await process_frame
		OS.delay_msec(20)
	print("ASTER TRAJECTORIES checks=", checks, " failures=", failures)
	quit(int(failures > 0))

func _fire(key: StringName, direction := Vector3.FORWARD) -> AsterBallistics.Round:
	var heavy := String(key).begins_with("T")
	var shell := key in [&"launcher", &"T5"]
	ammo.fire(START, direction, 180., 0., heavy, START, Vector3.ZERO, 1. if shell else 0.,
		key in [&"sniper", &"T2"], 0., Payload.STANDARD, null if heavy else player, false, key == &"T3",
		Vector3.INF, Vector3.ZERO, &"" if heavy else key)
	return ammo._rounds.back()

func _profiles() -> void:
	for key: StringName in SPEEDS:
		var speed: float = SPEEDS[key]
		var drops := PackedFloat32Array()
		for step: float in [1. / 30., 1. / 60., 1. / 144., 2.]:
			var round_ := _fire(key)
			_check(round_.speed == speed and ammo.rocket_impacts().is_empty(), key + " speed and type")
			for distance in [10., 50., 100.]:
				var time: float = distance / speed
				while round_.flight_age < time - .0000001:
					ammo.tick(minf(step, time - round_.flight_age))
				var drop := START.y - round_.position.y
				if step == 2.:
					drops.append(drop)
				_check(absf(drop - .5 * 9.81 * time * time) < .0001 and absf(round_.position.z + distance) < .0001,
					key + " drop at " + str(distance))
			ammo.tick(3.)
			_check(ammo._rounds.is_empty() and round_.remaining <= 0., key + " expires")
		print("DROP ", key, " speed=", speed, " y(10,50,100)=", drops)
		if key in [&"T1", &"T2", &"T3", &"T5"]:
			var target := START + Vector3(15, 23, -83)
			for velocity: Vector3 in [Vector3.ZERO, Vector3(13.2, -4., 1.), Vector3(-8.1, 5., -4.)]:
				var aim := AsterBallistics.intercept(START, target, velocity, speed)
				var shot := _fire(key, START.direction_to(aim))
				var seconds := START.distance_to(aim) / speed
				ammo.tick(seconds)
				_check(shot.position.distance_to(target + velocity * seconds) < .003, key + " lead " + str(velocity))
				ammo.tick(3.)
	var end := START + Vector3.FORWARD * 83.
	for cycle in 3:
		ammo.fire_rocket(START, end, 0., 1., 0.)
		var rocket := ammo._rounds[0]
		ammo.tick(.42)
		_check(ammo.rocket_impacts().size() == 1 and ammo.rocket_impacts()[0].distance_to(end) < .001, "rocket prediction")
		ammo.tick(4.)
		var reused := _fire(&"sniper")
		_check(reused == rocket and reused.flight_age == 0. and reused.trail_left == 0. and not reused.fx03
			and ammo.rocket_impacts().is_empty() and reused.velocity.z == -365., "rocket to bullet pool reuse")
		ammo.tick(2.)

func _thin_cover() -> void:
	# A 4 mm plate at the apex. A ray between origin and target and a ray
	# along the elevated sights both miss this obstruction.
	var target := START + Vector3.FORWARD * 110.
	var speed := AsterBallistics.TURRET_SPEED
	var aim := AsterBallistics.intercept(START, target, Vector3.ZERO, speed)
	var center := START.lerp(target, .5) + Vector3.UP * ((aim.y - target.y) * .25)
	var holder := Node3D.new()
	root.add_child(holder)
	AsterArt.collider(holder, Vector3(.5, .08, .004), center, AsterArt.SOLID)
	await physics_frame
	await physics_frame
	var query := PhysicsRayQueryParameters3D.create(START, target, AsterArt.SOLID)
	var world := game.get_world_3d() as World3D
	_check(world.direct_space_state.intersect_ray(query).is_empty()
		and not AsterBallistics.clear_path(world, query, START, aim, speed), "curved clearance")
	for step: float in [1. / 144., 1. / 30., 1.]:
		var shot := _fire(&"T1", START.direction_to(aim))
		var count: int = game.effects._next
		while not ammo._rounds.is_empty():
			ammo.tick(step)
		_check(game.effects._next != count and shot.position.distance_to(center) < .004, "thin plate at step " + str(step))
	holder.free()

func _groups() -> void:
	for id in Kind.KNIFE:
		player.weapons.issue(id)
		var tuning := player.weapons.tunings[id]
		var baseline := {}
		var grouping := Vector2(tuning.stat(Path.ACCURACY), tuning.stat(Path.RECOIL))
		for loadout in 2:
			tuning.set("enhanced", loadout == 1)
			_check(grouping == Vector2(tuning.stat(Path.ACCURACY), tuning.stat(Path.RECOIL)), "ammo retains spread and recoil")
			var modes := ["single", "burst"]
			# The braced muzzle follows the scaled eye mount. Compare pitch
			# against singles from that same mount, with the same seed.
			if id in [Kind.RIFLE, Kind.LMG]:
				modes.append("supported_single")
			if id in [Kind.RIFLE, Kind.SNIPER, Kind.LMG]:
				modes.append("supported")
			var single_height := 0.
			for mode: String in modes:
				var single := mode in ["single", "supported_single"]
				seed(723)
				# Start each group outside the draw clip, at the same idle phase.
				player.motion.equip(id)
				player.clear_aim()
				if id != Kind.LAUNCHER:
					player.magazine = player.magazine_capacity()
				player._update_aim(.4, true)
				# Isolate recoil and spread from stance acquisition.
				player.bipod.active = mode in ["supported", "supported_single"]
				var points := PackedVector2Array()
				var centers := PackedVector2Array()
				var distance := 25. if id == Kind.SHOTGUN else 50.
				var pellets := Catalog.PELLETS if id == Kind.SHOTGUN else 1
				for count in 48:
					var decay := 1. if single else 1. / tuning.stat(Path.RATE)
					# The range freezes player physics. Run the normal one-round
					# reload between RG-4 shots, replenishing only the test reserve.
					if id == Kind.LAUNCHER:
						decay = maxf(decay, Catalog.RELOAD[id])
						if player.reserve == 0:
							player.reserve = player.reserve_capacity()
					else:
						player.magazine = player.magazine_capacity()
					var stock := player.reserve
					player._advance_recoil(decay)
					player._shot_timer = 0.
					player.fire_rifle()
					_check(ammo._rounds.size() == pellets, "one launch per projectile")
					var center := Vector2.ZERO
					for shot in ammo._rounds:
						if id == Kind.LMG:
							_check(shot.remaining == (162.5 if loadout else 137.5), "M-75 range at launch")
						var time := distance / -shot.initial_velocity.z
						var hit := shot.point_at(time) - shot.launch
						var point := Vector2(hit.x, hit.y)
						center += point
						points.append(point)
					centers.append(center / pellets)
					ammo.tick(3.)
					if id == Kind.LAUNCHER:
						_check(player.magazine == 0 and player.reserve == stock and player.reload_left == 2.90,
							"RG-4 starts reload on launch")
						player._advance_reload(2.90)
						_check(player.magazine == 1 and player.reserve == stock - 1 and player.reload_left == 0.,
							"RG-4 seats one rocket")
				if player.bipod.active:
					_check((player._recoil > 0.) == (id == Kind.LMG) and is_zero_approx(player._view_kick), "bipod isolates sight from stock")
					player.bipod.release()
				if id in [Kind.RIFLE, Kind.LMG]:
					var height := 0.
					for impact in points:
						height += impact.y / points.size()
					if single:
						single_height = height
					elif mode == "burst":
						_check(height - single_height > .3 and height - single_height < 1.4, "controlled climb at 50 m " + Catalog.IDS[id])
					else:
						_check(absf(height - single_height) < .001, "no climb on bipod " + Catalog.IDS[id])
				var radius := _stats(points, Catalog.IDS[id], loadout, mode, distance)
				if pellets > 1:
					_stats(centers, &"pellet center", loadout, mode, distance)
				if loadout == 0:
					baseline[mode] = radius
				elif id == Kind.LMG:
					# The longer range moves the point where muzzle and camera rays meet.
					_check(tuning.stat(Path.RANGE) == 162.5 and absf(radius - baseline[mode]) < .001, "LMG grouping at 50 m " + mode)
				else:
					_check(is_equal_approx(radius, baseline[mode]), "same dispersion for both ammo types " + Catalog.IDS[id] + " " + mode)
				_check(radius > .001, "nonzero spread " + Catalog.IDS[id])
		tuning.set("enhanced", false)

func _stats(points: PackedVector2Array, key: StringName, loadout: int, mode: String, distance: float) -> float:
	if points.is_empty():
		_check(false, "empty shot group " + key + " " + mode)
		return 0.
	var mean := Vector2.ZERO
	for point in points:
		mean += point
	mean /= points.size()
	var radius := 0.
	for point in points:
		radius = maxf(radius, mean.distance_to(point))
	print("GROUP ", key, " enhanced=", loadout == 1, " mode=", mode, " m=", distance, " n=", points.size(),
		" mean=", mean, " radius=", snappedf(radius, .0001))
	return radius

func _twin_shells() -> void:
	var site := game.get_node("DREADNOUGHT_01") as AsterTurretSite
	_check(is_instance_valid(site.dreadnought) and not site.can_order(), "installed T5")
	var gun := site.dreadnought
	var point := gun.global_position + Vector3(8, 24, 94)
	var left := Vector3.ZERO
	for i in 2:
		gun.cooldown = 0.
		gun.aim_point = point
		for tick in 300:
			gun.tick(1. / 60., 0.)
		gun.fire()
		_check(ammo._rounds.size() == 1, "T5 shell launched")
		if ammo._rounds.is_empty():
			return
		var shot := ammo._rounds[0]
		if i == 0:
			left = shot.launch
		else:
			_check(absf(shot.launch.distance_to(left) - 1.46) < .001, "alternate muzzle")
		ammo.tick(3.)
		_check(shot.source == gun and shot.position.distance_to(point) < .001 and ammo._rounds.is_empty(), "T5 burst at aim")
