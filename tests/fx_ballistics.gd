extends SceneTree

# The real projectile pool, with a deck high above the canyon for reproducible
# support queries. No manual replacement of movement, impacts or audio.
const GAME := preload("res://scenes/outpost.tscn")
const DECK := Vector3(0, 68, 34)
const PORT := DECK + Vector3.UP * 1.25
const DT := 1.0 / 60.0
const Payload = AsterTurretTuning.Payload
const Brass = AsterBallistics.Brass
const Ammo = AsterBallistics.Ammo
const Flight = AsterBallistics.Flight
const Catalog = preload("res://scripts/weapon_tuning.gd")

var ammo: AsterBallistics
var player: AsterPlayer
var thresher: AsterTurret
var dragonfly: AsterTurret
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func _run() -> void:
	var game: Node = GAME.instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	ammo = game.ballistics
	player = game.player
	thresher = game.turrets[0]
	dragonfly = game.get_node("DRAGONFLY_03").turret
	var brass_batches := ammo._brass._batches.duplicate()
	brass_batches.append_array(ammo._ammo._cases)
	brass_batches.append(thresher._kit._feed.multimesh)
	for batch: MultiMesh in brass_batches:
		var material := batch.mesh.surface_get_material(0) as StandardMaterial3D
		var colors: PackedColorArray = batch.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		_check(material.vertex_color_use_as_albedo and not material.vertex_color_is_srgb
			and material.metallic > .6 and colors.size() > 0, "linear COLOR_0 patina on " + str(batch.mesh.resource_name))
	player.global_position = DECK + Vector3.BACK
	var rig := Node3D.new()
	root.add_child(rig)
	var floor_body := AsterArt.collider(rig, Vector3(16, .2, 16), DECK + Vector3.DOWN * .10, AsterArt.SOLID)
	AsterArt.collider(rig, Vector3(1.5, .2, 1), DECK + Vector3(0, 1.9, -2), AsterArt.ACCESS)
	await physics_frame
	await physics_frame
	_shots()
	_overhang()
	_flight()
	_budget()
	_projectile_budget()
	var site := game.get_node("DREADNOUGHT_01") as AsterTurretSite
	_check(is_instance_valid(site.dreadnought) and not site.can_order(), "installed T-5 for live shell tests")
	_heavy_flight(site.dreadnought)
	_heavy_budget(site.dreadnought)
	floor_body.collision_layer = 0
	ammo._process(0.0)
	_check(_brass_count() == 0, "destroyed decks leave no suspended cases")
	floor_body.collision_layer = AsterArt.SOLID
	ammo._process(0.0)
	_check(_brass_count() == 0, "rebuilding the deck never restores old deposits")
	_operator_flight(floor_body)
	floor_body.set_meta(AsterArt.FOOTSTEP_SURFACE, &"sand")
	# A marker on the far side of the deck cannot pull the case through it.
	ammo.fire(PORT, Vector3.FORWARD, 4., 0., false, DECK + Vector3.DOWN, Vector3.RIGHT,
		0., false, 0., Payload.STANDARD, player, true, false, PORT, Vector3.ZERO, &"shotgun")
	_check(ammo._cases.back().position.y > DECK.y and ammo._rounds.back().position == PORT,
		"covered Eject keeps the case in front of cover and leaves the shot unchanged")
	_fire(thresher)
	for i in 100:
		ammo.tick(DT)
	ammo._process(0.0)
	_check(_brass_count() == 0, "sand never keeps a static deck deposit")
	game.free()
	rig.free()
	for frame in 5:
		await process_frame
		OS.delay_msec(20)
	print("FX BALLISTICS failures=", failures)
	quit(int(failures > 0))

func _fire(source: Node3D, port := PORT, side := Vector3.RIGHT, payload := Payload.STANDARD) -> void:
	ammo.fire(port, Vector3.FORWARD, 4.0, 0.0, source != player, port, side, 0.0, false, 0.0, payload, source)

func _brass_count() -> int:
	var total := 0
	for batch in ammo._brass._batches:
		total += batch.visible_instance_count
	for batch in ammo._operator_fx._cases:
		total += batch.visible_instance_count
	return total

func _drawn() -> int:
	# A body and its residual tail use one tracer slot.
	var total := ammo._flight._drawn + ammo._operator_fx._drawn
	for batch in ammo._ammo._tips:
		total += batch.visible_instance_count
	return total + ammo._tapered_mesh.visible_instance_count + ammo._round_mesh.visible_instance_count \
		+ ammo._gauss_mesh.visible_instance_count + ammo._sniper_mesh.visible_instance_count

func _shots() -> void:
	seed(723)
	for index in 3:
		randf_range(1.55, 2.6)
		randf_range(1.25, 2.35)
		randf_range(-PI, PI)
		randf_range(11.0, 23.0)
	var expected := randi()
	seed(723)
	_fire(player)
	_fire(thresher, PORT, Vector3.LEFT, Payload.INCENDIARY)
	_fire(dragonfly)
	_check(randi() == expected, "four original RNG draws per ejection")
	var rifle := ammo._cases[0]
	var heavy := ammo._cases[1]
	var flak := ammo._cases[2]
	var metrics := player.weapon_audio.metrics
	var wall_metrics: AsterAudioMetrics = ammo._game.turret_audio.metrics
	var contacts: int = wall_metrics.totals.get(&"case_events", 0)
	var events: int = metrics.totals.get(&"events", 0)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 0
		and ammo._ammo._tips[1].visible_instance_count == 0,
		"no trails before the rounds leave their physical muzzles")
	_check(rifle.audio_pending and heavy.audio_pending and heavy.orientation.y == Vector3.FORWARD
		and rifle.orientation.y == Vector3.BACK, "both +Y mouths initially follow the port slots")
	_check(_brass_count() == 2 and ammo._case_mesh.visible_instance_count == 0
		and flak.kind == AsterBallistics.CaseKind.DRAGONFLY and flak.audio_pending
		and ammo._ammo._cases[0].visible_instance_count == 1 and ammo._ammo._cases[1].visible_instance_count == 0,
		"T-3 ejects one sound-enabled detailed shell without a legacy cylinder")
	ammo.tick(.001)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.mesh is ArrayMesh and ammo._tapered_mesh.visible_instance_count == 2
		and ammo._round_mesh.visible_instance_count == 0 and ammo._rounds[1].payload == Payload.INCENDIARY
		and ammo._rounds[2].dragonfly and ammo._ammo._tips[1].visible_instance_count == 1,
		"operator and incendiary T-1 keep their tapers, nearby T-3 uses just one combined mesh")
	var shot := ammo._rounds[1]
	var length := AsterBallistics.TRACER_LENGTH
	var pose := AsterBallistics._tracer_pose(shot, Basis.IDENTITY, Vector3(1.66, 1.66, 1.36), length)
	_check((pose * (Vector3.BACK * length * .5)).distance_to(PORT) < .001
		and (pose * (Vector3.FORWARD * length * .5)).distance_to(shot.position) < .001,
		"the widened tracer spans only the distance already travelled")
	var bounced := false
	var flak_bounced := false
	for frame in 90:
		ammo.tick(DT)
		if rifle in ammo._cases and not rifle.audio_pending and rifle.velocity.y > 0.0:
			bounced = rifle.kind == AsterBallistics.CaseKind.OPERATOR
		if flak.velocity.y > 0.0 and absf(flak.position.y - DECK.y - Ammo.CASE_RADIUS) < .001:
			flak_bounced = true
	ammo._process(0.0)
	_check(bounced and not heavy.audio_pending and not flak.audio_pending
		and wall_metrics.totals.get(&"case_events", 0) == contacts + 2
		and metrics.totals.get(&"events", 0) == events + 1, "one first contact per T-1, T-3 and operator case despite the bounces")
	_check(flak_bounced and ammo._cases.is_empty() and _brass_count() == 2 and ammo._brass._rest.size() == 2
		and ammo._ammo._cases[0].visible_instance_count == 0, "T-3 bounces at its own radius and leaves no deposit")
	for index in ammo._brass._rest.size():
		var rest := ammo._brass._rest[index]
		var wall := bool(ammo._brass._wall[index])
		_check(absf(rest.basis.y.y) < .001 and is_equal_approx(rest.basis.y.length(), 1.0 if wall else .68)
			and absf(rest.origin.y - DECK.y - Brass.rest_height(wall)) < .001,
			"resting on the side at the correct radius and scale")
	ammo.tick(3.0)

func _overhang() -> void:
	# The first predicted floor is the upper ledge, but the case travels past
	# its outside edge before the first potential impact.
	_fire(player, DECK + Vector3(0, 3, -2))
	var casing := ammo._cases[0]
	casing.velocity = Vector3(2, 1.5, 0)
	_fire(dragonfly, casing.position)
	var flak := ammo._cases[1]
	flak.velocity = casing.velocity
	var crossed := false
	var flak_crossed := false
	for frame in 100:
		ammo.tick(DT)
		if casing.position.y < DECK.y + 1.8 and casing.audio_pending:
			crossed = true
		if flak.position.y < DECK.y + 1.8 and flak.velocity.y < 0:
			flak_crossed = true
	_check(crossed and not casing.audio_pending and absf(casing.position.y - DECK.y - Brass.rest_height(false)) < .001,
		"overhanging brass falls through to the lower deck before playing a contact")
	_check(flak_crossed and absf(flak.position.y - DECK.y - Ammo.CASE_RADIUS) < .001 and ammo._cases.is_empty(),
		"T-3 falls past the ledge, bounces on the lower deck and releases its slot")

func _flight() -> void:
	var visual := PORT + Vector3(.105, -.22, -.31)
	ammo.fire(PORT, Vector3.DOWN, 10.0, 0.0, true, PORT, Vector3.RIGHT, 0.0, false, 9.0,
		Payload.FRAGMENTATION, dragonfly, false, true, visual)
	var shot := ammo._rounds[0]
	ammo.tick(.001)
	ammo._process(0.0)
	var length := AsterBallistics.TRACER_LENGTH
	var pose := AsterBallistics._tracer_pose(shot, Basis.looking_at(Vector3.DOWN, Vector3.RIGHT),
		Vector3(1.66, 1.66, 1.36), length)
	_check(shot.source == dragonfly and shot.payload == Payload.FRAGMENTATION and shot.dragonfly
		and shot.position.distance_to(PORT + Vector3.DOWN * .190) < .001
		and (pose * (Vector3.BACK * length * .5)).distance_to(visual) < .001,
		"vertical FRAG trajectory remains physical while the visible tail starts at the moving bore")
	_check(ammo._ammo._tips[1].visible_instance_count == 1 and ammo._tapered_mesh.visible_instance_count == 0,
		"near T-3 draws once even when the case is suppressed")
	ammo.tick(.01)
	ammo._process(0.0)
	_check(ammo._rounds.is_empty() and ammo._ammo._tips[1].visible_instance_count == 0
		and ammo._tapered_mesh.visible_instance_count == 0, "impact on the deck removes both tip and trail")

func _budget() -> void:
	# Mix a recycled case and tracer slot with other weapon classes.
	var old := ammo._free_rounds.back() as AsterBallistics.Round
	ammo.fire_rocket(PORT, PORT + Vector3.FORWARD * 12.0, 0.0, 2.0, 0.0)
	_check(ammo._rounds[0] == old and not old.dragonfly and old.muzzle_delta == Vector3.ZERO
		and old.tapered and old.fx03 and old.marker_point == PORT and old.marker_axis == old.direction
		and old.trail_left == Flight.TRAIL_STEP and old.flight_age == 0.0,
		"a recycled FRAG round loses its offset and T-3 identity even on a launch without a turret")
	ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, true, PORT, Vector3.ZERO, 0.0, true)
	ammo.tick(.001)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 0
		and ammo._gauss_mesh.visible_instance_count == 0 and ammo._ammo._tips[0].visible_instance_count == 1
		and ammo._flight._batches[0].visible_instance_count == 1 and ammo._cases.is_empty(),
		"near rocket and T-2 dart each draw one body without a separate taper or ejected brass")
	_fire(player)
	var first := ammo._cases[0]
	for index in AsterBallistics.MAX_CASES + 2:
		_fire(dragonfly if index % 4 == 0 else thresher)
	ammo._process(0.0)
	_check(first in ammo._cases and first.kind == AsterBallistics.CaseKind.OPERATOR
		and ammo._brass._batches[0].visible_instance_count == 1 and ammo._brass._near == Brass.MAX_NEAR,
		"operator retains priority over a full wall volley within the detailed budget")
	_check(ammo._cases.size() == AsterBallistics.MAX_CASES and ammo._case_mesh.visible_instance_count == 0
		and ammo._ammo._cases[0].visible_instance_count == 0 and ammo._ammo._cases[1].visible_instance_count > 0
		and _brass_count() + ammo._ammo._cases[1].visible_instance_count == AsterBallistics.MAX_CASES,
		"all visible brass shares one cap, active cases displace deposits")
	ammo.tick(3.0)
	ammo._process(0.0)
	_check(ammo._cases.is_empty() and _brass_count() == 3, "deposits survive pool reuse without simulation")

func _projectile_budget() -> void:
	for index in 12:
		var gauss := index % 2 == 0
		ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, true, PORT, Vector3.RIGHT, 0.0, gauss, 0.0,
			Payload.PIERCING if gauss else Payload.FRAGMENTATION, null, false, not gauss)
	ammo.tick(.001)
	ammo._process(0.0)
	var tips := ammo._ammo._tips
	_check(tips[0].visible_instance_count == 4 and tips[1].visible_instance_count == 4
		and ammo._gauss_mesh.mesh is ArrayMesh and ammo._gauss_mesh.visible_instance_count == 2
		and ammo._tapered_mesh.visible_instance_count == 2 and ammo._round_mesh.visible_instance_count == 0,
		"T-2 and T-3 share eight near forms, excess shots retain a single taper each")
	player.global_position += Vector3.RIGHT * 10
	ammo._process(0.0)
	_check(tips[0].visible_instance_count == 0 and tips[1].visible_instance_count == 0
		and ammo._gauss_mesh.visible_instance_count == 6 and ammo._tapered_mesh.visible_instance_count == 6,
		"distant shots only draw their regular tapers")
	player.global_position -= Vector3.RIGHT * 10
	for index in 270:
		ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, true, PORT, Vector3.RIGHT, 0.0, false, 0.0,
			Payload.STANDARD, dragonfly, false)
	ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, false, PORT, Vector3.RIGHT, 0.0, true, 0.0, Payload.PIERCING, player)
	ammo.tick(.001)
	ammo._process(0.0)
	_check(ammo._rounds.size() == 283 and _drawn() == 256 and ammo._sniper_mesh.visible_instance_count == 1
		and ammo._sniper_mesh.mesh is BoxMesh, "AA saturation caps drawing alone and preserves the operator's S-12 needle")
	ammo.tick(.1)
	_fire(dragonfly, PORT + Vector3.RIGHT * 10)
	_fire(dragonfly, PORT + Vector3.RIGHT * 25)
	ammo._process(0.0)
	_check(ammo._ammo._cases[0].visible_instance_count == 0 and ammo._ammo._cases[1].visible_instance_count == 1
		and ammo._case_mesh.visible_instance_count == 0, "only the T-3 case inside 22 m reaches the distant batch")
	ammo.tick(3.0)
	ammo._process(0.0)
	_check(ammo._cases.is_empty() and ammo._rounds.is_empty() and ammo._ammo._cases[1].visible_instance_count == 0
		and tips[0].visible_instance_count == 0 and tips[1].visible_instance_count == 0,
		"empty frames release the detail and brass batches")

func _shell(gun: AsterDreadnought, payload: AsterTurretTuning.Payload) -> void:
	ammo.fire(PORT, Vector3.DOWN, 10.0, 0.0, true, PORT, Vector3.ZERO, 2.0, false, 30.0, payload, gun)

func _heavy_flight(gun: AsterDreadnought) -> void:
	for offset: Vector3 in [Vector3(0, -8, -10), Vector3(0, -50, -65)]:
		var end := PORT + offset
		var duration := AsterBallistics.launch_duration(PORT, end)
		var launch := AsterBallistics.rocket_velocity(PORT, end)
		var pitch := AsterBulbaKit.MAX_PITCH if offset.z == -10 else AsterBulbaKit.MIN_PITCH
		var impact := PORT + launch * duration - Vector3.UP * (.5 * AsterBallistics.ROCKET_GRAVITY * duration ** 2)
		_check(is_equal_approx(launch.normalized().y, sin(pitch)) and impact.distance_to(end) < .001,
			"Bulba preserves the impact at the %.0f degree stop" % rad_to_deg(pitch))
	var target := PORT + Vector3.FORWARD * 42.0
	var axis := AsterBallistics.rocket_velocity(PORT, target).normalized()
	var velocity := ammo.fire_rocket(PORT, target, 0.0, 2.0, 10.0, Payload.CLUSTER, null, axis)
	var rocket := ammo._rounds[0]
	_shell(gun, Payload.STANDARD)
	_shell(gun, Payload.HIGH_EXPLOSIVE)
	var shell := ammo._rounds[2]
	var batches := ammo._flight._batches
	ammo._draw_rounds(PORT)
	_check(ammo._flight._drawn == 0 and ammo._cases.is_empty() and rocket.position == PORT
		and rocket.flight_pose().origin == PORT and shell.fx03 and shell.marker_point == PORT
		and shell.marker_axis == Vector3.DOWN, "launch snapshots precede any drawing or motion")
	ammo.tick(.004)
	ammo._draw_rounds(PORT)
	var pose := rocket.flight_pose()
	var physical := PORT + velocity * .004 - Vector3.UP * (.5 * AsterBallistics.ROCKET_GRAVITY * .004 ** 2)
	_check(rocket.position.distance_to(physical) < .001 and rocket.traveled < Flight.ROCKET_LENGTH
		and pose.origin == rocket.position and (-pose.basis.z).dot(rocket.direction) > .99999
		and (-pose.basis.z).dot(axis) > .9999 and shell.flight_pose().origin == shell.position,
		"both heavy models follow their physical trajectories from the muzzle")
	_check(ammo._flight._counts == PackedInt32Array([0, 1, 1, 1, 0, 2])
		and ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 0,
		"CLST motor stays inside the tube while each T-5 body has just its own tail")
	ammo._draw_rounds(PORT + Vector3.RIGHT * 40.0)
	_check(ammo._flight._drawn == 0 and ammo._tapered_mesh.visible_instance_count == 3,
		"beyond 30 m each heavy round uses only one taper")
	ammo.tick(.005)
	ammo._draw_rounds(PORT)
	_check(ammo._rounds.size() == 1 and batches[2].visible_instance_count == 0
		and batches[3].visible_instance_count == 0 and batches[Flight.TRACER].visible_instance_count == 0
		and ammo._tapered_mesh.visible_instance_count == 0, "deck contacts immediately release both T-5 bodies and tails")
	ammo._game.effects.hide()
	ammo.tick(.139)
	ammo._game.effects.show()
	ammo._draw_rounds(PORT)
	_check(is_equal_approx(rocket.flight_age, .148) and is_equal_approx(rocket.trail_left, .132)
		and batches[Flight.ENGINE].visible_instance_count == 1, "hidden T-4 sample is consumed and the live motor resumes")
	ammo.tick(.10)
	pose = rocket.flight_pose()
	_check(rocket.traveled >= 7.0 and pose.origin == rocket.position and rocket.direction.y < axis.y
		and (-pose.basis.z).dot(rocket.direction) > .9999 and ammo.rocket_impacts()[0].distance_to(target) < .001,
		"gravity lowers the visible trajectory and preserves the predicted impact")
	ammo.tick(3.0)
	ammo._draw_rounds(PORT)
	var empty := true
	for batch in batches:
		empty = empty and batch.visible_instance_count == 0
	_check(empty and ammo._rounds.is_empty(), "all six heavy batches clear when the last rocket hits")

func _heavy_budget(gun: AsterDreadnought) -> void:
	ammo.fire_rocket(PORT, PORT + Vector3.FORWARD * 42.0, 0.0, 2.0, 10.0, Payload.CLUSTER)
	var oldest := ammo._rounds[0]
	ammo.tick(.01)
	for index in AsterBallistics.MAX_ROUNDS - Flight.LIMIT - 3:
		ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, true, PORT, Vector3.RIGHT, 0.0, false, 0.0,
			Payload.STANDARD, dragonfly, false)
	for index in Flight.LIMIT + 2:
		_shell(gun, Payload.HIGH_EXPLOSIVE)
	ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, false, PORT, Vector3.ZERO, 0.0, true, 0.0, Payload.PIERCING, player)
	_check(ammo._rounds.size() == AsterBallistics.MAX_ROUNDS and ammo._rounds.back() == oldest
		and not oldest.fx03 and oldest.marker_point == Vector3.ZERO and oldest.marker_axis == Vector3.ZERO
		and oldest.flight_age == 0.0 and oldest.trail_left == 0.0 and oldest.velocity == Vector3.FORWARD * AsterBallistics.GAUSS_SPEED
		and oldest.projectile == AsterBallistics.Projectile.BULLET,
		"at 640 rounds eviction clears rocket state before the next S-12 round")
	ammo.tick(.004)
	ammo._draw_rounds(PORT)
	_check(_drawn() == AsterBallistics.MAX_TRACERS and ammo._flight._batches[3].visible_instance_count == Flight.LIMIT
		and ammo._flight._batches[Flight.TRACER].visible_instance_count == Flight.LIMIT
		and ammo._sniper_mesh.visible_instance_count == 1 and ammo._round_mesh.visible_instance_count == 0,
		"T-3 yields to 16 detailed shells, two fallback tapers and the S-12 inside the 256-shot budget")
	ammo.tick(.1)
	ammo._draw_rounds(PORT)
	_check(ammo._rounds.is_empty() and ammo._flight._drawn == 0 and ammo._tapered_mesh.visible_instance_count == 0,
		"all 640 rounds still resolve under draw saturation")

func _operator_flight(deck: StaticBody3D) -> void:
	const Kind = Catalog.Kind
	var fx := ammo._operator_fx
	player.rotation.y = -PI * .5
	player.eye.rotation.x = .05
	# Sample the original F1 rig with the engine's transform chain, before
	# restoring the visual scale. The shot must preserve this position exactly.
	var presentation := player.view.carry.transform
	player.view.carry.transform = Transform3D.IDENTITY
	var origin := player._carbine.muzzle_offset.to_global(AsterPlayer.MUZZLE)
	player.view.carry.transform = presentation
	var lip := player._gun_flash.global_position
	var ports: Dictionary = {}
	# Fire every weapon before drawing. Earlier shots must keep their original style.
	for kind in [Kind.RIFLE, Kind.SNIPER, Kind.LAUNCHER, Kind.LMG, Kind.SHOTGUN]:
		if kind != Kind.RIFLE:
			player.weapons.issue(kind)
		player._shot_timer = 0.0
		var loaded := player.magazine
		if kind == Kind.RIFLE:
			ports[kind] = player._carbine.ejection_port()
		elif kind in [Kind.LMG, Kind.SHOTGUN]:
			ports[kind] = (player.weapon_view._model.get_node("Eject") as Node3D).global_position
		player.fire_rifle()
		var bullet: AsterBallistics.Round = ammo._rounds.back()
		_check(bullet.operator_id == Catalog.IDS[kind] and bullet.operator_visible and not bullet.fx03
			and not bullet.dragonfly and player.magazine == loaded - 1, "snapshot and debit " + Catalog.IDS[kind])
		if kind == Kind.RIFLE:
			_check(bullet.position == origin and (bullet.position + bullet.lip_delta).distance_to(lip) < .0001,
				"carbine snapshot preserves the physical muzzle and records the visible lip")
	ammo._process(0.0)
	_check(_drawn() == 0 and ammo._rounds.size() == 13 and ammo._cases.size() == 3 and _brass_count() == 3,
		"no early bodies, no S-12 or RG-4 brass, one visible DK-12 case for nine pellets")
	var lmg := ammo._cases[1]
	var shotgun := ammo._cases[2]
	var eye := player.eye.global_position
	_check(ammo._cases[0].position == ports[Kind.RIFLE] and lmg.position == ports[Kind.LMG]
		and shotgun.position == ports[Kind.SHOTGUN] and fx._case_count[0] == 1 and fx._case_count[1] == 1,
		"each case starts at its own Eject marker before recoil, including after switching weapons")
	ammo.tick(.004)
	ammo._draw_rounds(eye)
	_check(fx._count == PackedInt32Array([1,1,1,1,8]) and fx._trail_count == PackedInt32Array([11,1])
		and ammo._tapered_mesh.visible_instance_count == 1 and _drawn() == 13,
		"12 nearby bodies and tails, one fallback pellet and no duplicate tracers")
	_check(is_equal_approx(ammo._rounds[1].traveled, 365.0 * .004)
		and absf(ammo._rounds[2].traveled - 100.0 * .004) < .0001 and ammo._rounds[2].velocity.y < ammo._rounds[2].initial_velocity.y
		and ammo._rounds[2].projectile == AsterBallistics.Projectile.SHELL,
		"S-12 keeps AP speed and RG-4 follows its own arc")
	ammo._draw_rounds(eye + Vector3.RIGHT * 32)
	_check(fx._drawn == 0 and ammo._tapered_mesh.visible_instance_count == 12
		and ammo._sniper_mesh.visible_instance_count == 1 and _drawn() == 13, "one distant trail per operator round")
	ammo.tick(.085)
	ammo._draw_cases(eye)
	_check(fx._case_count[1] == 1 and shotgun.position != ports[Kind.SHOTGUN],
		"DK-12 brass is moving and visible at 89 ms")
	var before_move := shotgun.position
	player.global_position += Vector3.RIGHT * .16
	ammo.tick(.002)
	ammo._draw_cases(eye)
	var port := player.weapon_view.ejection_port()
	_check(fx._case_count[1] == 1 and port.is_finite() and port != ports[Kind.SHOTGUN]
		and shotgun.position.distance_to(before_move) < .01, "movement does not drag the ejected case")
	player._shot_timer = 0.0
	player.fire_rifle()
	var second: AsterBallistics.Casing = ammo._cases.back()
	_check(second != shotgun and second.position == port, "second shot samples the moved Eject marker")
	player.set_tool(2)
	ammo.tick(.091)
	ammo._draw_cases(eye)
	_check(shotgun.position != second.position and second.position != port
		and fx._case_count[1] == 2, "stowing DK-12 does not affect either case")
	var events: int = player.weapon_audio.metrics.totals.get(&"events", 0)
	for frame in 100:
		ammo.tick(DT)
	ammo._process(0.0)
	_check(_drawn() == 0 and fx._trail_count == PackedInt32Array([0,0]) and ammo._cases.is_empty()
		and fx._case_count == PackedInt32Array([0,0,1,2]) and _brass_count() == 4
		and player.weapon_audio.metrics.totals.get(&"events", 0) == events + 4,
		"all trails clear, four first contacts, all three brass styles on the deck")
	# Wrap the same ring used by T-1 and carbine cases, replacing two M-75 slots.
	for i in Brass.DEPOSITS + 2:
		ammo._brass.remember(Transform3D(Basis.IDENTITY, PORT), false, ammo._case_time, deck,
			&"lmg" if i < Brass.DEPOSITS else &"shotgun")
	ammo._draw_cases(eye)
	_check(_brass_count() == 32 and fx._case_count == PackedInt32Array([0,0,30,2]),
		"settled case styles wrap together at 32 without using detailed slots")
	deck.collision_layer = 0
	ammo._process(0.0)
	deck.collision_layer = AsterArt.SOLID
	ammo._process(0.0)
	_check(_brass_count() == 0, "destroyed support permanently clears FX-04 brass")
	_operator_limits()

func _operator_limits() -> void:
	var eye := player.eye.global_position
	ammo.fire(eye, Vector3.FORWARD, 4., 0., false, PORT, Vector3.RIGHT, 0., false, 0.,
		Payload.STANDARD, player, false, false, PORT, Vector3.ZERO, &"rifle")
	ammo.tick(.001)
	ammo._draw_rounds(eye)
	_check(ammo._operator_fx._drawn == 0 and ammo._tapered_mesh.visible_instance_count == 1,
		"camera-origin fallback suppresses the body even with a finite lip")
	for i in 270:
		ammo.fire(PORT, Vector3.FORWARD, 4., 0., true, PORT, Vector3.RIGHT, 0., false, 0.,
			Payload.STANDARD, dragonfly, i < 32)
	for i in 64:
		ammo.fire(PORT, Vector3.FORWARD, 4., 0., false, PORT, Vector3.RIGHT, 0., false, 0.,
			Payload.STANDARD, player, true, false, PORT, Vector3.ZERO, &"lmg")
	ammo.tick(.001)
	ammo._process(0.0)
	_check(_drawn() == AsterBallistics.MAX_TRACERS and ammo._operator_fx._drawn == 12
		and ammo._operator_fx._case_count == PackedInt32Array([12,0,52,0])
		and _brass_count() == 64 and ammo._ammo._cases[1].visible_instance_count == 32,
		"FX-04 shares 256 shots and 96 cases with T-3, including 12 detailed cases")
	ammo.tick(3.)
	_fire(thresher)
	var old := ammo._rounds[0]
	var shell := ammo._cases[0]
	_check(old.operator_id == &"" and not old.operator_visible and old.lip_delta == Vector3.ZERO
		and shell.operator_id == &"" and shell.kind == AsterBallistics.CaseKind.THRESHER and shell.position == PORT,
		"wall shots do not inherit recycled operator markers")
	ammo.tick(3.)
	ammo._process(0.0)
	_check(_drawn() == 0 and _brass_count() == 0, "empty frames clear the operator batches")
