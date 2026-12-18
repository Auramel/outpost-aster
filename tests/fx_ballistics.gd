extends SceneTree

# The real projectile pool, with a deck high above the canyon for reproducible
# support queries. No manual replacement of movement, impacts or audio.
const GAME := preload("res://scenes/outpost.tscn")
const DECK := Vector3(0, 68, 34)
const PORT := DECK + Vector3.UP * 1.25
const DT := 1.0 / 60.0
const Payload = AsterTurretTuning.Payload
const Brass = AsterBallistics.Brass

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
	_budget()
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
	var metrics := player.weapon_audio.metrics
	var events: int = metrics.totals.get(&"events", 0)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 0,
		"no trails before the rounds leave their physical muzzles")
	_check(rifle.audio_pending and not heavy.audio_pending and heavy.orientation.y == Vector3.FORWARD
		and rifle.orientation.y == Vector3.BACK, "both +Y mouths initially follow the port slots")
	_check(_brass_count() == 2 and ammo._case_mesh.visible_instance_count == 1, "T-3 keeps its own case")
	ammo.tick(.001)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.mesh is ArrayMesh and ammo._tapered_mesh.visible_instance_count == 2
		and ammo._round_mesh.visible_instance_count == 1 and ammo._rounds[1].payload == Payload.INCENDIARY,
		"only the operator and T-1 use the tapered mesh, including incendiary ammunition")
	var shot := ammo._rounds[1]
	var length := AsterBallistics.TRACER_LENGTH
	var pose := AsterBallistics._tracer_pose(shot, Basis.IDENTITY, Vector3(1.66, 1.66, 1.36), length)
	_check((pose * (Vector3.BACK * length * .5)).distance_to(PORT) < .001
		and (pose * (Vector3.FORWARD * length * .5)).distance_to(shot.position) < .001,
		"the widened tracer spans only the distance already travelled")
	var bounced := false
	for frame in 90:
		ammo.tick(DT)
		if rifle in ammo._cases and not rifle.audio_pending and rifle.velocity.y > 0.0:
			bounced = rifle.kind == AsterBallistics.CaseKind.OPERATOR
	ammo._process(0.0)
	_check(bounced and metrics.totals.get(&"events", 0) == events + 1, "one audio event despite the bounce")
	_check(ammo._cases.size() == 1 and _brass_count() == 2 and ammo._brass._rest.size() == 2,
		"settling releases both simulation slots without doubling the visuals")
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
	var crossed := false
	for frame in 100:
		ammo.tick(DT)
		if casing.position.y < DECK.y + 1.8 and casing.audio_pending:
			crossed = true
	_check(crossed and not casing.audio_pending and absf(casing.position.y - DECK.y - Brass.rest_height(false)) < .001,
		"overhanging brass falls through to the lower deck before playing a contact")

func _budget() -> void:
	# Mix a recycled case and tracer slot with other weapon classes.
	ammo.fire_rocket(PORT, PORT + Vector3.FORWARD * 12.0, 0.0, 2.0, 0.0)
	ammo.fire(PORT, Vector3.FORWARD, 4.0, 0.0, true, PORT, Vector3.ZERO, 0.0, true)
	ammo.tick(.001)
	ammo._process(0.0)
	_check(ammo._tapered_mesh.visible_instance_count == 0 and ammo._round_mesh.visible_instance_count == 1
		and ammo._gauss_mesh.visible_instance_count == 1 and ammo._cases.is_empty(),
		"recycled rocket and Gauss rounds retain their original meshes and eject no brass")
	_fire(player)
	var first := ammo._cases[0]
	for index in AsterBallistics.MAX_CASES + 2:
		_fire(dragonfly if index % 4 == 0 else thresher)
	ammo._process(0.0)
	_check(first in ammo._cases and first.kind == AsterBallistics.CaseKind.OPERATOR
		and ammo._brass._batches[0].visible_instance_count == 1 and ammo._brass._near == Brass.MAX_NEAR,
		"operator retains priority over a full wall volley within the detailed budget")
	_check(ammo._cases.size() == AsterBallistics.MAX_CASES and ammo._case_mesh.visible_instance_count > 0
		and _brass_count() + ammo._case_mesh.visible_instance_count == AsterBallistics.MAX_CASES,
		"all visible brass shares one cap, active cases displace deposits")
	ammo.tick(3.0)
	ammo._process(0.0)
	_check(ammo._cases.is_empty() and _brass_count() == 3, "deposits survive pool reuse without simulation")
