extends SceneTree

# --fixed-fps 60 --script tests/hit_contacts.gd -- --automated [--baseline] [--capture-dir DIR] [--hd]

const GAME := preload("res://scenes/outpost.tscn")
const Kind = AsterBug.Kind
const Type = AsterTurretTuning.Type
const DT := 1.0 / 60.0
const WALL := Vector3(-14.59697, 2.4, 17.30684)

var args := OS.get_cmdline_user_args()
var game: Node
var player: AsterPlayer
var ammo: AsterBallistics
var failures := 0
var mismatches := {}
var shots := 0
var baseline := "--baseline" in args
var fixtures: Array[AsterBug] = []
var capture_dir := ""
var resolution := Vector2i(1920, 1080) if "--hd" in args else Vector2i(3440, 1440)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(723)
	AsterSettings.config_path = OS.get_temp_dir().path_join("aster-contact-%s.cfg" % OS.get_process_id())
	AsterSettings.graphics_quality = 2
	if "--capture-dir" in args:
		capture_dir = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(capture_dir)
		await AsterDisplay.apply(root, AsterDisplay.Mode.WINDOWED if "--hd" in args else AsterDisplay.Mode.FULLSCREEN, resolution)
		root.content_scale_size = resolution
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	game = GAME.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([13, 4, 7, 4])
	root.add_child(game)
	player = game.player
	ammo = game.ballistics
	game.set_physics_process(false)
	player.set_physics_process(false)
	game.assault.set_physics_process(false)
	game.daylight.set_clock(60.0, true)
	for site: AsterTurretSite in game.turret_sites:
		if site.type == Type.DREADNOUGHT:
			site.begin()
			site.repair(game.balance.construction_work[site.type])
	await physics_frame
	await physics_frame
	await _cases()
	if baseline:
		for issue in ["miss", "phantom", "wrong part"]:
			_check(issue in mismatches, "original defect not reproduced: " + issue)
	print("ASTER CONTACTS shots=", shots, " baseline=", baseline, " differences=", mismatches, " failures=", failures)
	game.queue_free()
	await process_frame
	await process_frame
	# Let the audio mixer release active streams even with --fixed-fps.
	OS.delay_msec(100)
	quit(int(failures > 0))

func _spawn(kind: int, pos: Vector3) -> AsterBug:
	var bug: AsterBug = game.assault.spawn_enemy(pos, kind)
	fixtures.append(bug)
	bug.set_physics_process(false)
	bug._phase = .5
	bug._stride_phase = .25
	bug._update_pose(DT)
	return bug

func _clear() -> void:
	game.assault.enemies.clear()
	game.assault.flyer_count = 0
	for bug in fixtures:
		if is_instance_valid(bug):
			bug.free()
	fixtures.clear()

func _aim(at: Vector3) -> void:
	var direction := player.eye.global_position.direction_to(at)
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.eye.rotation.x = asin(direction.y)

# Independent world-space ray against the rendered triangles at the current pose.
# No collision layers, generated shapes or game intersection code participate.
func _surface(start: Vector3, end: Vector3) -> Dictionary:
	var result := {}
	var best := INF
	for bug in fixtures:
		if bug.hp <= 0.0:
			continue
		for part: MeshInstance3D in bug._look.find_children("*", "MeshInstance3D", true, false):
			if not part.is_visible_in_tree() or part in bug._wounds:
				continue
			var pose := part.global_transform
			if (pose * part.get_aabb()).intersects_segment(start, end) == null:
				continue
			var organ := -1
			for i in bug._organs.size():
				if part in bug._organs[i].visuals:
					organ = i
			var faces := pose * part.mesh.get_faces()
			for i in range(0, faces.size(), 3):
				var point = Geometry3D.segment_intersects_triangle(start, end, faces[i], faces[i + 1], faces[i + 2])
				if point == null or start.distance_squared_to(point) >= best:
					continue
				best = start.distance_squared_to(point)
				var normal := (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).normalized()
				if normal.dot(end - start) > 0.0:
					normal = -normal
				result = {"bug": bug, "part": part.name, "position": point, "normal": normal, "organ": organ}
	return result

func _check(condition: bool, message: String) -> void:
	if not condition:
		print("CONTACT FAIL ", message)
		failures += 1

func _capture(label: String) -> void:
	if capture_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == resolution, "capture size %s: %s" % [label, image.get_size()])
	_check(image.save_png(capture_dir.path_join(label + ".png")) == OK, "save " + label)
	await physics_frame

func _player_shot(label: String, kind: int, offset: Vector3, distance := 8.0, wall := false, moving := false, capture := false) -> void:
	var pos := WALL if wall else Vector3(0, AsterTerrain.surface_height(0, 50) + .025, 50)
	player.global_position = pos
	player.rotation.y = PI
	player.set_physics_process(true)
	Input.action_press(&"aim")
	for frame in 20:
		await physics_frame
	var at := Vector3(pos.x, 0, pos.z + distance)
	if kind in [Kind.FLYER, Kind.TRANSPORTER]:
		at.y = 4.0 if distance < 20.0 else 13.0
	var bug := _spawn(kind, at)
	var cover: CollisionObject3D
	if label == "cover":
		cover = AsterArt.collider(game, Vector3(3, 3, .4), player.eye.global_position.lerp(bug.hit_point(), .5), AsterArt.SOLID)
	if label == "front":
		_spawn(Kind.TRANSPORTER, player.eye.global_position.lerp(bug.global_position + offset, (distance + 5.0) / distance) - Vector3.UP * .72)
	bug.set_physics_process(moving)
	for frame in 4:
		await physics_frame
	await _trigger(label, bug, offset, moving, capture, cover)
	if label == "wing":
		# A second registered hit severs the same wing. Shoot through the
		# vacated space, then through the body without a second kill.
		var kills: int = game.kills
		for attempt in ["sever", "missing-wing", "corpse"]:
			player.set_physics_process(true)
			Input.action_press(&"aim")
			for frame in 20:
				await physics_frame
			var point := offset if attempt in ["sever", "missing-wing"] else Vector3(0, .74, 0)
			await _trigger(attempt, bug, point)
			bug.set_physics_process(false)
			if attempt == "sever":
				_check(bug.hp == 0.0 and not bug._organs[1].visuals[0].visible and game.kills == kills + 1, "fatal wing loss")
		_check(bug.hp == 0.0 and game.kills == kills + 1 and not game.assault.enemies.has(bug), "one credited kill")
	if cover:
		cover.free()
	_clear()

func _trigger(label: String, bug: AsterBug, offset: Vector3, moving := false, capture := false, cover: CollisionObject3D = null) -> void:
	var aim := bug.global_position + offset
	# Hold over at the two long-range stations, leaving the short-range
	# fixtures and the spread of the actual weapon unchanged.
	if label in ["edge", "wall-edge", "outside"]:
		aim = AsterBallistics.intercept(player.eye.global_position, aim, Vector3.ZERO, AsterBallistics.RIFLE_SPEED)
	_aim(aim)
	_check(player.aim_amount == 1.0 and player.is_on_floor(), label + " stance")
	if capture:
		await _capture(label + "-aim")
	var before := player.magazine
	var eye := player.eye.global_position
	var sight: Vector3 = eye - player.eye.global_basis.z * game.balance.rifle_range
	var seen := _surface(eye, sight)
	if label == "lower-claw":
		_check(seen.get("part") == "claw_right", "lower claw covers old gap")
	elif label == "gap":
		_check(seen.is_empty(), "clear line of sight between limbs")
	var preview := AsterBallistics.trace(root.world_3d, eye, sight, AsterPlayer.WEAPON_COVER | AsterArt.ENEMY)
	if label == "front":
		_check(_surface(eye + (aim - eye) * 1.25, sight).get("bug") == fixtures[1], "rear in line")
	if not baseline and label not in ["parapet", "cover"]:
		if seen.is_empty():
			_check(preview.is_empty() or not (preview.collider is AsterBug), label + " empty sight")
		else:
			_check(not preview.is_empty() and preview.position.distance_to(seen.position) < .01, label + " camera surface")
			_check(not preview.is_empty() and _organ(preview) == seen.organ, label + " camera part")
	seed(723)
	Input.action_press(&"fire")
	await physics_frame
	Input.action_release(&"fire")
	Input.action_release(&"aim")
	player.set_physics_process(false)
	_check(player.magazine == before - 1 and ammo._rounds.size() == 1, label + " single input")
	var start := bug.global_position
	await _flight(label, bug, player, {"eye": eye, "aim": aim, "sight": seen.get("part"), "preview": preview.get("position")}, cover)
	if moving:
		_check(bug.global_position.distance_to(start) > .01, label + " travel during flight")
		bug.set_physics_process(false)
	if capture:
		await _capture(label + "-result")

func _organ(hit: Dictionary) -> int:
	return int(hit.get("organ", hit.collider.get_meta(&"organ", -1)))

func _feedback(bug: AsterBug, shot: AsterBallistics.Round, hit: Dictionary, drop: int, spark: int, organ_hp: Array, hp: float) -> void:
	var organ := _organ(hit)
	var zone := bug._organs[organ].zone if organ >= 0 else bug.hit_zone(hit.position, hit.normal)
	var dealt := AsterDamage.after_armor(shot.damage, bug._zone_armor[zone], shot.penetration)
	var glanced := dealt <= shot.damage * AsterDamage.MIN_FRACTION
	var severed: bool = zone == AsterDamage.Zone.WING and dealt >= organ_hp[organ]
	_check(absf(bug.hp - (0.0 if severed else maxf(0, hp - dealt))) < .001, "single damage event")
	if not shot.heavy:
		_check(player.hit_flash > 0.0 and player.hit_armored == glanced, "HUD marker")
	if bug.hp > 0:
		for i in bug._organs.size():
			var after := maxf(0, organ_hp[i] - dealt) if i == organ else float(organ_hp[i])
			_check(is_equal_approx(bug._organs[i].hp, after), "organ health")
	else:
		_check(bug.killed_by == shot.source, "kill attribution")
	if glanced:
		_check(game.effects._next != spark and bug._wounds.is_empty() and bug._flash == 0.0, "ricochet")
		if not baseline:
			_check(game.effects._sparks[spark].global_position.distance_to(hit.position + hit.normal * .06) < .002, "spark origin")
	else:
		_check(game.bug_fx._next_drop != drop and bug._flash > 0.0, "blood and flash")
		_check(game.bug_fx._drops[drop].point.distance_to(hit.position + hit.normal * .036) < .002, "blood origin")
		if organ == -1:
			_check(not bug._wounds.is_empty(), "wound")
			if not baseline and not bug._wounds.is_empty():
				_check(bug._wounds[bug._next_wound - 1].global_position.distance_to(hit.position + hit.normal * .017) < .003, "wound origin")

# Observe the same segment the live round will fly this tick. Only ammo.tick applies damage.
func _flight(label: String, bug: AsterBug, source: Node3D, record: Dictionary, cover: CollisionObject3D = null) -> void:
	if ammo._rounds.size() != 1:
		_check(false, label + " launch")
		return
	shots += 1
	var shot := ammo._rounds[0]
	_check(shot.source == source and shot.blast_radius == 0.0, label + " source")
	var mask := AsterArt.SOLID if shot.heavy else AsterArt.SOLID | AsterArt.ACCESS
	var origin := shot.position
	var hp := bug.hp
	var organs := []
	for organ in bug._organs:
		organs.append(organ.hp)
	var first := {}
	var hit := {}
	var ticks := 0
	var drop := 0
	var spark := 0
	var target: AsterBug
	var start := bug.global_position
	while not ammo._rounds.is_empty() and ticks < 100:
		var end := shot.point_at(minf(shot.duration, shot.flight_age + DT))
		if first.is_empty():
			first = _surface(shot.position, end)
		hit = AsterBallistics.trace(root.world_3d, shot.position, end, mask | AsterArt.ENEMY)
		if not hit.is_empty():
			target = hit.collider as AsterBug if hit.collider is AsterBug else AsterArt.hit_target(hit.collider) as AsterBug
			if first.is_empty() and target != null:
				first = _surface(shot.position, shot.position + shot.direction * shot.remaining)
		drop = game.bug_fx._next_drop
		spark = game.effects._next
		ammo.tick(DT)
		ticks += 1
		if not ammo._rounds.is_empty():
			_check(hit.is_empty() and bug.hp == hp, label + " early damage")
			await physics_frame
	_check(ammo._rounds.is_empty(), label + " end")
	var expected := label not in ["gap", "wing-gap", "outside", "cover", "parapet", "missing-wing", "corpse"]
	_check((first.get("bug") == bug) == expected, label + " mesh fixture")
	var part := _organ(hit) if target else -1
	var diff := ""
	if target == null and expected:
		diff = "miss"
	elif target != null and not expected:
		diff = "phantom"
	elif target != null and (target != bug or part != first.get("organ")):
		diff = "wrong part"
	elif target != null and hit.position.distance_to(first.position) > .01:
		diff = "surface"
	elif target != null and hit.normal.dot(first.normal) < .99:
		diff = "normal"
	if diff != "":
		mismatches[diff] = mismatches.get(diff, 0) + 1
		_check(baseline, label + " " + diff)
	if target != null:
		_check(target == bug, label + " first bug")
		_feedback(target, shot, hit, drop, spark, organs, hp)
	else:
		_check(bug.hp == hp and player.hit_flash == 0.0, label + " negative")
	if label == "parapet":
		_check(not hit.is_empty() and target == null and spark != game.effects._next, "parapet")
	if label == "outside":
		_check(hit.is_empty() and shot.remaining <= 0.0, "expired")
	if cover:
		_check(hit.get("collider") == cover and spark != game.effects._next, label + " solid first")
	if label == "front":
		_check(fixtures[1].hp == fixtures[1].max_hp, "rear protected")
	if label == "armor":
		_check(player.hit_armored and player.hit_flash > 0, "armored indicator")
	record.merge({"case": label, "launch": origin, "dir": shot.direction, "ticks": ticks, "start": start,
		"pose": bug.global_position, "phase": bug._phase, "orientation": bug._look.global_rotation, "mesh": first.get("part", ""), "surface": first.get("position"),
		"organ": first.get("organ"), "registered": part if target else null, "contact": hit.get("position"),
		"hp_loss": hp - bug.hp, "normal": hit.get("normal"), "reference_normal": first.get("normal"), "payload": shot.payload, "difference": diff})
	print("ASTER CONTACT ", JSON.stringify(record))

func _turret_shot(model: int, opposite := false) -> void:
	var label := "T%d" % (model + 1)
	player.hit_flash = 0.0
	var gun: AsterTurret
	for turret: AsterTurret in game.turrets:
		if turret.tuning.type == model:
			gun = turret
			break
	if model == Type.STINGER:
		gun = game.get_node("STINGER_04" if opposite else "STINGER_01").turret
		if opposite:
			label += "-right"
	var dread: AsterDreadnought = game.dreadnoughts[0]
	var pos := Vector3(dread.global_position.x, 0, 52)
	var kind := Kind.GROUND
	if gun:
		if not opposite:
			gun.tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
		pos = gun.global_position + gun.facing * (22 if model == Type.THRESHER else 34)
		pos.y = 0
	if model == Type.STINGER:
		kind = Kind.RAM
		pos = Vector3(-1.7 if opposite else 1.7, 0, 43)
	elif model == Type.DRAGONFLY:
		kind = Kind.TRANSPORTER
		pos.y = 16
	elif model == Type.DREADNOUGHT:
		pos = Vector3(10, 0, 70)
	elif model == Type.BULBA:
		pos.z = 52
	var target := _spawn(kind, pos)
	var secondary: AsterBug
	if model >= Type.DRAGONFLY:
		secondary = _spawn(kind, pos + Vector3(2.5, 0, .4))
	await physics_frame
	seed(723)
	if gun:
		for frame in 360:
			gun.tick(DT, game.assault.enemies)
			if not ammo._rounds.is_empty():
				break
		_check(gun.shots_fired == 1, label + " fired")
		if ammo._rounds.is_empty():
			_clear()
			return
		_check(ammo._rounds[0].payload == AsterTurretTuning.SPECIAL_PAYLOADS[model], label + " payload")
	else:
		dread.aim_point = target.hit_point()
		_check(dread.can_hit(dread.aim_point), "T5 reachable")
		for frame in 300:
			dread.tick(DT, 0.0)
		_check(dread.aligned(), "T5 aligned")
		dread.tuning.apply_upgrade(AsterTurretTuning.SupportPath.SPECIAL_AMMO)
		dread.fire()
		_check(ammo._rounds.size() == 1 and ammo._rounds[0].payload == AsterTurretTuning.Payload.HIGH_EXPLOSIVE
			and is_equal_approx(ammo._rounds[0].damage, 690.0) and is_equal_approx(ammo._rounds[0].blast_radius, 8.4), "T5 HE shell damage and radius")
	var spark: int = game.effects._next
	if model <= Type.DRAGONFLY:
		_check(ammo._rounds[0].gauss == (model == Type.STINGER), label + " travel")
		await _flight(label, target, gun, {})
		_check(game.effects._next != spark and player.hit_flash == 0.0, label + " effects")
		if model == Type.THRESHER:
			_check(target._burn_left > 0.0, label + " burn")
		if secondary:
			_check(secondary.hp < secondary.max_hp, label + " fragments")
	else:
		var blast: int = game.effects._next_blast
		var count := ammo._rounds.size()
		_check(count == 1, label + " rounds")
		for shot in ammo._rounds:
			_check(shot.blast_radius > 0 and (shot.projectile == AsterBallistics.Projectile.ROCKET) == (gun != null), label + " trajectory")
		for frame in 360:
			ammo.tick(DT)
			if ammo._rounds.is_empty():
				break
		_check(ammo._rounds.is_empty() and game.effects._next_blast != blast, label + " blast")
		_check(target.hp < target.max_hp and secondary.hp < secondary.max_hp, label + " splash")
		for bug in fixtures:
			for organ in bug._organs:
				_check(organ.hp == organ.max_hp, label + " bypass organs")
		if gun:
			_check(game.effects._next != spark, label + " cluster")
		print("ASTER SPLASH ", label, " rounds=", count, " primary=", target.max_hp - target.hp, " secondary=", secondary.max_hp - secondary.hp)
	_clear()

func _cases() -> void:
	await _player_shot("shell", Kind.GROUND, Vector3(0, .8, 0), 8, false, false, true)
	await _player_shot("claw", Kind.GROUND, Vector3(1.18, .54, 0), 8, false, false, true)
	await _player_shot("wrong", Kind.GROUND, Vector3(.4, .8, 0))
	# At the current ground pose the old gap ray clips the right claw.
	# Keep that hit and aim between the claw and the leg for the miss.
	await _player_shot("lower-claw", Kind.GROUND, Vector3(1, .37, 0))
	await _player_shot("gap", Kind.GROUND, Vector3(.70, .30, 0))
	await _player_shot("wing", Kind.FLYER, Vector3(1.08, .02, 0), 8, false, false, true)
	await _player_shot("wing-gap", Kind.FLYER, Vector3(2.12, -.16, 0))
	await _player_shot("tail", Kind.FLYER, Vector3(0, -.2, 0), 8, false, false, true)
	await _player_shot("cover", Kind.GROUND, Vector3(0, .78, 0))
	await _player_shot("front", Kind.TANK, Vector3(0, 1.4, 0), 14)
	await _player_shot("moving", Kind.GROUND, Vector3(0, .78, 0), 10, false, true)
	await _player_shot("edge", Kind.TRANSPORTER, Vector3(0, .72, 0), game.balance.rifle_range - 1.4)
	await _player_shot("outside", Kind.TRANSPORTER, Vector3(0, .72, 0), game.balance.rifle_range + 5.0)
	await _player_shot("parapet", Kind.GROUND, Vector3(0, .8, 0), 11, true)
	await _player_shot("wall", Kind.GROUND, Vector3(0, .8, 0), 16, true, false, true)
	await _player_shot("armor", Kind.SUPER_TANK, Vector3(0, 2.45, 0), 21, true, false, true)
	await _player_shot("wall-moving", Kind.GROUND, Vector3(0, .8, 0), 17, true, true)
	await _player_shot("wall-edge", Kind.TRANSPORTER, Vector3(0, .72, 0), game.balance.rifle_range - .5, true, false, true)
	for model in range(Type.DREADNOUGHT + 1):
		await _turret_shot(model)
		if model == Type.STINGER and not baseline:
			await _turret_shot(model, true)

