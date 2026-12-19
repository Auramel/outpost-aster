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
	floor_body.collision_layer = 0
	ammo._process(0.0)
	_check(_brass_count() == 0, "destroyed decks leave no suspended cases")
	floor_body.collision_layer = AsterArt.SOLID
	ammo._process(0.0)
	_check(_brass_count() == 0, "rebuilding the deck never restores old deposits")
	floor_body.set_meta(AsterArt.FOOTSTEP_SURFACE, &"sand")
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
	return total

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
	var events: int = metrics.totals.get(&"events", 0)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 0
		and ammo._ammo._tips[1].visible_instance_count == 0,
		"no trails before the rounds leave their physical muzzles")
	_check(rifle.audio_pending and not heavy.audio_pending and heavy.orientation.y == Vector3.FORWARD
		and rifle.orientation.y == Vector3.BACK, "both +Y mouths initially follow the port slots")
	_check(_brass_count() == 2 and ammo._case_mesh.visible_instance_count == 0
		and flak.kind == AsterBallistics.CaseKind.DRAGONFLY and not flak.audio_pending
		and ammo._ammo._cases[0].visible_instance_count == 1 and ammo._ammo._cases[1].visible_instance_count == 0,
		"T-3 ejects one silent detailed shell without a legacy cylinder")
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
	_check(bounced and metrics.totals.get(&"events", 0) == events + 1, "one audio event despite the bounce")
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
		and shot.position.distance_to(PORT + Vector3.DOWN * .162) < .001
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
		and not old.tapered, "a recycled FRAG round loses the muzzle offset and T-3 identity on rocket launch")
	ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, true, PORT, Vector3.ZERO, 0.0, true)
	ammo.tick(.001)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 1
		and ammo._gauss_mesh.visible_instance_count == 0 and ammo._ammo._tips[0].visible_instance_count == 1
		and ammo._cases.is_empty(), "rocket keeps its regular mesh, near T-2 draws one dart, neither ejects brass")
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
	var drawn := tips[0].visible_instance_count + tips[1].visible_instance_count + ammo._gauss_mesh.visible_instance_count \
		+ ammo._tapered_mesh.visible_instance_count + ammo._round_mesh.visible_instance_count + ammo._sniper_mesh.visible_instance_count
	_check(ammo._rounds.size() == 283 and drawn == 256 and ammo._sniper_mesh.visible_instance_count == 1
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
