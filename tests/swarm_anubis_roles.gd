extends "res://tests/swarm_fixture.gd"
# --headless --fixed-fps 60 --script tests/swarm_anubis_roles.gd -- --automated

func _organ(kind: int, key: String) -> int:
	var data: Dictionary = ground.stats[kind]
	var organ: int = data["keys"].find(key)
	check(organ >= 0, "registered organ " + key)
	return organ

func _count() -> int:
	view.render_parts(null)
	var count := 0
	for batch: MultiMesh in view._batches:
		count += batch.visible_instance_count
	return count

func _cut_key(kind: int, key: String, extra := 0) -> void:
	var handle := id(kind)
	var organ := _organ(kind, key)
	if organ < 0:
		return
	var before := pool.health(handle)
	var count := _count()
	var organs: PackedInt32Array = ground.stats[kind].organs
	cut(handle, organ)
	check(pool.health(handle) > 0. and pool.health(handle) < before, "functional injury " + key)
	check(count - _count() == organs.count(organ) + extra, "detachment from MultiMesh " + key)
	for part in organs.size():
		if organs[part] == organ:
			check(not pool.part_transform(handle, part).origin.is_finite(), "no detached part " + key)
			check(pool.damage_hit(handle, part, 1., Vector3.INF, Vector3.UP, INF, false) == 0, "no repeat hit " + key)

# An independent AnimationPlayer reading the shipped GLB. The only live
# combatant is the native slot. Compare relative transforms after its turn
# and slope have been applied and probe a triangle in the articulated pose.
func _pose(kind: int, key: String, seconds: float) -> void:
	var family: String = AsterFaunaModels.FAMILIES[kind]
	var asset := load("res://assets/art/models/anubis/" + family + ".glb") as PackedScene
	var model := asset.instantiate() as Node3D
	root.add_child(model)
	model.hide()
	var animator := model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	animator.play(family)
	animator.pause()
	animator.seek(seconds, true)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var index := -1
	for i in meshes.size():
		if meshes[i].get_parent().name == StringName(key):
			index = i
			break
	check(index >= 0, "pivot " + key)
	if index >= 0:
		var shell: int = ground.stats[kind].dmg_shell
		var base := meshes[shell] as MeshInstance3D
		var placement := pool.part_transform(id(kind), shell) * base.global_transform.affine_inverse()
		var visual := meshes[index] as MeshInstance3D
		var expected := placement * visual.global_transform
		var pose := pool.part_transform(id(kind), index)
		check(pose.origin.distance_to(expected.origin) < .01, key + " R2 pivot")
		for axis in 3:
			check(pose.basis[axis].distance_to(expected.basis[axis]) < .02, key + " R2 orientation and signed scale")
		check(_probe(id(kind), index, visual.mesh, pose), key + " native triangle")
		if key == "Core":
			var origin: Vector3 = info(kind).release
			check(origin.distance_to(expected.origin) < .01, "lamp socket follows Core")
	model.free()

func _post_guards() -> void:
	for kind: int in [K.REAPER, K.STARBREAKER]:
		var handle := id(kind)
		var point := pool.positions()[pool.resolve(handle)]
		check(pool.route_resume(handle, point, -1), "arrived at hive post %d" % kind)
	pool.reindex()

func _guards() -> void:
	var player: AsterPlayer = game.player
	player.respawn(at(0., 62.), true)
	if not spawn([K.REAPER, K.STARBREAKER], [at(-1., 62.), at(22., 63.)]):
		return
	check(game.assault.guard_count == 2 and game.assault.enemies.is_empty(), "independent guard quota")
	var guard := id(K.REAPER)
	var star := id(K.STARBREAKER)
	_post_guards()
	check(guard > 0 and star > 0 and pool.track(guard)[0].is_finite() and pool.track(star)[0].is_finite(), "live native posts")
	var strength: float = info(K.REAPER).power
	var interval := 0
	for right: bool in [false, true]:
		var hp := player.hp
		var contact := 2.5 if right else 1.5
		var key := "SickleR" if right else "SickleL"
		for i in 180:
			tick()
			interval += 1
			if info(K.REAPER).windup > 0.:
				break
		if right:
			check(absf(interval * DT - game.balance.reaper_attack_period) <= DT, "sickle cadence")
		interval = 0
		var first := info(K.REAPER)
		check(first.windup > 0. and first.slash_right == right, key + " alternating windup")
		check(absf(first.phase - (contact - .5 * first.windup / AsterBug.WINDUP_TIME)) < .001, key + " windup time")
		_pose(K.REAPER, key, first.phase)
		for i in 24:
			tick()
			interval += 1
			if player.hp < hp:
				break
		var strike := info(K.REAPER)
		check(player.hp < hp and strike.strike_left > 0., key + " contact")
		check(absf(strike.phase - contact) < .001, key + " authored contact frame")
		_pose(K.REAPER, key, contact)
		check(player.alive != right, "second intact sickle kills a full-health operator")
		var remaining := player.hp
		interval += 8
		tick(8)
		check(is_equal_approx(remaining, player.hp), key + " one hit per strike")
	player.respawn(at(0., 62.), true)
	tick()
	check(info(K.STARBREAKER).state == "charging" and not game.assault.supply_jammed, "charge before interruption")
	_cut_key(K.REAPER, "armL")
	check(is_equal_approx(info(K.REAPER).power, strength * .62), "weaker sickle")
	for i in 180:
		tick()
		if info(K.REAPER).windup > 0.:
			break
	check(info(K.REAPER).windup > 0. and info(K.REAPER).slash_right, "surviving sickle")
	var before := player.hp
	tick(18)
	check(player.hp < before, "injured guard can still hit")
	player.global_position = at(-28., 64.)
	for i in ceili(game.balance.jammer_charge / DT) + 10:
		if pool.role_jammed():
			break
		tick()
	var active := info(K.STARBREAKER)
	check(active.jamming and game.assault.supply_jammed and absf(active.phase - 62. / 24.) < .001, "discharge frame and supply lock")
	_pose(K.STARBREAKER, "Core", 62. / 24.)
	var layer := pool.role_effects(true)
	check(layer.size() == 12, "single charge on the core")
	game._tick_supply(DT)
	check(not game.warehouse.fleet_ready and game.warehouse.interdicted and "Звездобой" in game.warehouse.link_status(), "supply hold distinct from weather")
	var core: int = ground.stats[K.STARBREAKER].organs.find(_organ(K.STARBREAKER, "charge"))
	var skin := pool.part_transform(star, core)
	check(skin.origin.is_finite(), "mounted core visible")
	if layer.size() == 12:
		for n in 3:
			check(is_equal_approx(layer[n * 4 + 3], skin.origin[n]), "charge stays on the core")
			for j in 3:
				check(is_equal_approx(layer[n * 4 + j], skin.basis[j][n]), "charge follows core scale and tilt")
	_cut_key(K.STARBREAKER, "weapon", 1)
	check(not pool.part_transform(star, core).origin.is_finite(), "core hidden with weapon")
	check(not game.assault.supply_jammed and pool.role_effects(true).is_empty(), "immediate AA shutdown")
	game._tick_supply(DT)
	check(game.warehouse.fleet_ready and not game.warehouse.interdicted, "link restored")

func _post() -> void:
	game.player.respawn(at(0., 62.), true)
	if not spawn([K.STARBREAKER, K.REAPER], [at(20., 62.), at(9., 62.)]):
		return
	_post_guards()
	tick(45)
	var home: Vector3 = info(K.REAPER).home
	var guard := id(K.REAPER)
	check(home.distance_to(pool.positions()[pool.resolve(guard)]) > 1., "pursuit from hive post")
	check(info(K.STARBREAKER).state == "charging", "charge active")
	_cut_key(K.STARBREAKER, "chargeL")
	check(info(K.STARBREAKER).blocked and pool.role_effects(true).is_empty(), "lost capacitor cancels charge")
	game.player.global_position = at(0., 220.)
	tick(120)
	check(home.distance_to(pool.positions()[pool.resolve(guard)]) < .8, "hive guard returns")
	game.player.global_position = at(-26., 62.)
	tick(ceili(game.balance.jammer_charge / DT) + 10)
	check(not pool.role_jammed() and pool.role_effects(true).is_empty(), "disabled weapon cannot resume")

func _veil() -> void:
	game.player.respawn(at(0., 220.), true)
	if not spawn([K.STORMCALLER, K.GROUND, K.GROUND], [at(0., 70.), at(1., 70.), at(5.8, 70.)]):
		return
	var weather: float = game.daylight.storm_strength
	var caller := id(K.STORMCALLER)
	var inside := id(K.GROUND)
	var edge := id(K.GROUND, 1)
	tick(220)
	var center := pool.positions()[pool.resolve(caller)]
	check(pool.route_resume(inside, center + Vector3.RIGHT * 2., -1), "place inner target")
	check(pool.route_resume(edge, center + Vector3.RIGHT * 5.8, -1), "place outer target")
	tick(6)
	var state := info(K.STORMCALLER)
	check(state.fan_time >= 43. / 24. and state.fan_time < 66. / 24., "open fan loop")
	_pose(K.STORMCALLER, "Fan0", state.fan_time)
	check(pool.role_effects(false).size() == 12 * 12, "twelve dust puffs")
	var points := pool.positions()
	check(points[pool.resolve(caller)].distance_to(points[pool.resolve(edge)]) < state.veil_radius, "edge within visible dust")
	check(not pool.role_visible(inside) and pool.role_visible(edge) and game.daylight.storm_strength == weather, "local concealed centre and visible edge")
	var radius: float = state.veil_radius
	for key in ["Fan-1", "Fan0", "Fan1"]:
		_cut_key(K.STORMCALLER, key)
		var smaller: float = info(K.STORMCALLER).veil_radius
		check(smaller < radius, "injured fan shrinks veil " + key)
		radius = smaller
	check(info(K.STORMCALLER).blocked and pool.role_visible(inside) and pool.role_effects(false).is_empty(), "three lost fans immediately disable veil")
	tick(60)
	check(info(K.STORMCALLER).fan_time == 0., "remaining fans fold")

func _jam_death() -> void:
	game.player.respawn(at(-20., 62.), true)
	if not spawn([K.STARBREAKER], [at(20., 62.)]):
		return
	var star := id(K.STARBREAKER)
	check(pool.route_resume(star, pool.positions()[0], -1), "star at post")
	tick(ceili(game.balance.jammer_charge / DT) + 10)
	check(pool.role_jammed(), "active before lethal hit")
	var count := _count()
	damage.hit(star, -1, INF, Vector3.INF, Vector3.UP, INF)
	check(not pool.role_jammed() and pool.role_effects(true).is_empty(), "death cancels interference")
	check(count > 0 and _count() == count and pool.resolve(star) < 0, "fall retained without live target")
	tick(ceili(AsterBug.FALL_TIME / DT) + 1)
	check(_count() == 0 and pool.falling_count() == 0, "body retired after authored fall")

# Consume the original support resource independently of the view recorder.
# The same six poses should be present in both native rendering and traces.
func _planted() -> void:
	var kinds := [K.GROUND, K.TANK, K.SUPER_TANK, K.RAM, K.CATAPULT, K.SHOOTER]
	var points := []
	for i in kinds.size():
		points.append(at((i - 2.5) * 5., 62.))
	if not spawn(kinds, points):
		return
	var initial := _count()
	var rows := pool.instances()
	for i in kinds.size():
		var kind: int = kinds[i]
		var family: String = AsterFaunaModels.FAMILIES[kind]
		var clip := AsterBug.SUPPORT.get_animation(family + "_run_planted_loop")
		var t := rows[i * 16 + 12] * clip.length
		var placement := Transform3D.IDENTITY
		for row in 3:
			for col in 3:
				placement.basis[col][row] = rows[i * 16 + row * 4 + col]
			placement.origin[row] = rows[i * 16 + row * 4 + 3]
		var scale: float = game.balance.super_tank_scale if kind == K.SUPER_TANK else 1.
		var local := Transform3D(Basis(clip.rotation_track_interpolate(1, t)).scaled(Vector3.ONE * scale),
			clip.position_track_interpolate(0, t))
		var expected := placement * local
		var shell: int = ground.stats[kind].dmg_shell
		var pose := pool.part_transform(id(kind), shell)
		check(rows[i * 16 + 13] == 0. and pose.origin.distance_to(expected.origin) < .005, family + " R2 run")
		for axis in 3:
			check(pose.basis[axis].distance_to(expected.basis[axis]) < .01, family + " shell orientation and scale")
		check(_probe(id(kind), shell, AsterFaunaModels.parts(kind)[&"Body"], pose), family + " precise surface")
	for kind: int in kinds:
		damage.hit(id(kind), -1, INF, Vector3.INF, Vector3.UP, INF)
	pool.decay(AsterBug.FALL_TIME * .5)
	rows = pool.instances()
	check(pool.falling_count() == kinds.size() and _count() == initial, "all planted falls still visible")
	for i in kinds.size():
		check(rows[16 * i + 13] == 1. and is_equal_approx(rows[16 * i + 12], .5), "planted fall phase %d" % kinds[i])
	pool.decay(AsterBug.FALL_TIME * .5 + DT)
	check(_count() == 0, "all planted bodies released")

# Compare the recorded transforms against the HQ-14 role angle and unmodified
# support tracks. A root-only tilt would move the feet and the hammer heads.
func _heavy_support() -> void:
	for kind: int in [K.TANK, K.SUPER_TANK]:
		var model := AsterAssault.make_bug(kind) as AsterSpecialBug
		model.setup(game, kind, Vector2.ZERO)
		model.enraged = kind == K.SUPER_TANK
		model._role_pose(DT, kind == K.TANK)
		var pitch := model._look.rotation.x
		var rows := model._parts.size() * 3
		var atlas := Image.create_empty(VIEW.SAMPLES + 1, rows * 9, false, Image.FORMAT_RGBAF)
		for track: int in [4 if kind == K.TANK else 8, 6]:
			view._record(model, atlas, track)
			var body_ok := true
			var limbs_ok := true
			for frame: int in [0, 85, 170, 255]:
				var t := float(frame) / VIEW.SAMPLES
				model._pose_clip = model._melee_clip if track == 6 else model._run_clip
				model._pose_time = .39 - AsterBug.WINDUP_TIME + t * (AsterBug.WINDUP_TIME + AsterBug.STRIKE_TIME) if track == 6 else t * model._run_clip.length
				model._apply_support()
				model._write_support()
				var center := (model._legs[1].position + model._legs[4].position) * .5
				for i in model._parts.size():
					var mesh := model._parts[i].visual
					var shell := mesh == model._shell
					if not shell and mesh not in model._limb_meshes:
						continue
					var pose := mesh.transform
					var joint := mesh.get_parent_node_3d()
					while joint != model._look:
						pose = joint.transform * pose
						joint = joint.get_parent_node_3d()
					if shell:
						pose.origin = center + (pose.origin - center).rotated(Vector3.RIGHT, pitch)
						pose.basis = pose.basis.rotated(Vector3.RIGHT, pitch)
					pose = model._look.transform * pose
					for row in 3:
						var expected := Color(pose.basis.x[row], pose.basis.y[row], pose.basis.z[row], pose.origin[row])
						var actual := atlas.get_pixel(frame, rows * track + i * 3 + row)
						if shell:
							body_ok = body_ok and actual.is_equal_approx(expected)
						else:
							limbs_ok = limbs_ok and actual.is_equal_approx(expected)
			check(body_ok, "HQ-14 pitch %d track %d" % [kind, track])
			check(limbs_ok, "unchanged R2 support %d track %d" % [kind, track])
		model.free()

func exercise() -> void:
	game.daylight.set_clock(150., true)
	_guards()
	_jam_death()
	_planted()
	_heavy_support()
	_post()
	_veil()
