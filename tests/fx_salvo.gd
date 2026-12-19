extends SceneTree
## Real mounts in Red Canyon, with only the test gun advancing.

const Game := preload("res://scenes/outpost.tscn")
const Type = AsterTurretTuning.Type
const Payload = AsterTurretTuning.Payload
var game: Node
var ammo: AsterBallistics
var fx: AsterEffects
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	game = Game.instantiate()
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([0, 2, 2, 0])
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	ammo = game.ballistics
	fx = game.effects
	var guns: Dictionary[int, AsterTurret] = {}
	for gun: AsterTurret in game.turrets:
		guns[gun.tuning.type] = gun
		for skin in gun._salvo._skins:
			_check(not skin.piece.visible and skin.piece.transform == Transform3D.IDENTITY
				and skin.piece.visibility_range_end == 24.0, "cold mask at source transform")
	await _dragonfly(guns[Type.DRAGONFLY])
	_stinger(guns[Type.STINGER])
	for gun: AsterTurret in game.turrets:
		if gun != guns[gun.tuning.type]:
			_check(gun._salvo.last_bore == -1, "an idle mount remains cold despite shared upgrades")
	game.free()
	print("FX SALVO %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func _target(gun: AsterTurret, kind: AsterBug.Kind) -> AsterBug:
	var aim := gun._head.global_position - gun._elevation.global_basis.z * 16.0
	var bug: AsterBug = game.assault.spawn_enemy(aim, kind)
	bug.global_position += aim - bug.hit_point()
	bug.velocity = Vector3.ZERO
	gun.target = bug
	gun._search = 30.0
	return bug

func _dragonfly(gun: AsterTurret) -> void:
	var kit := gun._dragonfly_kit
	var state := gun._salvo
	var flyer := _target(gun, AsterBug.Kind.FLYER)
	var cover := Node3D.new()
	root.add_child(cover)
	for i in 4:
		_check(state._skins[i].piece.get_parent() == (kit.fixed_left if i < 2 else kit.fixed_right)
			and state._skins[i].piece.mesh == AsterEffects.Salvo.T3_MASKS[i], "mask follows its own gondola and row")
	for side: float in [-1.0, 1.0]:
		var muzzle := gun._carriage.to_global(gun._muzzle(side))
		AsterArt.collider(cover, Vector3.ONE * .16, muzzle.lerp(gun._head.global_position, .1), AsterArt.SOLID)
	await physics_frame
	await physics_frame
	var start := gun.rounds
	gun.tick(.016, [flyer])
	_check(gun.rounds == start and state.last_bore == -1 and fx._next == 0
		and ammo._rounds.is_empty() and ammo._cases.is_empty(), "both gondolas blocked")
	cover.get_child(0).queue_free()
	await physics_frame
	await physics_frame
	var tip := kit.muzzle(-1, false).global_position
	var port := kit.fixed_left.to_global(AsterDragonflyKit.Ports.exit_position(-1))
	_fire(gun, flyer)
	_check(state.last_bore == 0 and is_equal_approx(state.heat[0], .052) and state.heat[2] == 0.0
		and fx._gun_jets[0].global_position.distance_to(tip) < .004, "covered right forces the lower left bore")
	_check(ammo._cases.size() == 1 and ammo._cases[0].position.distance_to(port) < .004
		and ammo._cases[0].velocity.dot(kit.fixed_left.global_basis.x) < 0, "one case through the left port")
	_check_exit(kit.fixed_left, ammo._cases[0], -1.0)
	cover.queue_free()
	await physics_frame
	await physics_frame
	# Check the other port at the pole, including the visual carriage slide.
	gun._head.rotation.y = PI
	gun._set_elevation(PI * .5)
	gun._pose_recoil(gun._visual_carriage, 0.0)
	port = kit.fixed_right.to_global(AsterDragonflyKit.Ports.exit_position(1))
	var aim := gun._head.global_position + Vector3.UP * 16.0 + Vector3.BACK * .001
	flyer.global_position += aim - flyer.hit_point()
	for i in 25:
		gun.tick(1.0 / gun.tuning.firing_rate(), [flyer])
	_check(gun.shots_fired == 26 and state.last_bore == 0 and ammo._cases.size() == 26,
		"all vertical shots eject exactly once")
	if ammo._cases.size() != 26:
		return
	var casing := ammo._cases[24]
	_check(casing.position.distance_to(port) < .004 and casing.orientation.y.dot(Vector3.DOWN) > .999
		and casing.velocity.dot(kit.fixed_right.global_basis.x) > 0,
		"right case starts lengthwise at full elevation")
	_check_exit(kit.fixed_right, casing, 1.0)
	_check(state._skins[0].piece.visible and state._skins[3].piece.visible, "sustained fire heats both sides")
	var before := state.heat.duplicate()
	gun.tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	_check(gun._salvo.heat == before, "FRAG upgrade retains temperatures on both sides")
	gun.set_fire_fx_visible(false)
	_check(not kit._ports[0].visible and not kit._ports[1].visible and not state._skins[0].piece.visible,
		"hidden effects include ports and heat")
	_fire(gun, flyer)
	gun.set_fire_fx_visible(true)
	_check(kit._ports[0].visible and state._skins[0].piece.visible, "visibility toggle keeps heat")
	_lifecycle(gun)

func _check_exit(piece: MeshInstance3D, casing: AsterBallistics.Casing, side: float) -> void:
	# Check the whole spinning cylinder against the outer lip, even while
	# the cheek follows recoil. Its 110 mm length runs along local +Y.
	var outward := piece.global_basis.x * side
	var axis := casing.orientation.y
	var gap := INF
	for step in 8:
		var reach := .055 * absf(outward.dot(casing.orientation.y)) + AsterBallistics.Ammo.CASE_RADIUS
		var x := piece.to_local(casing.position).x * side
		gap = minf(gap, x - reach - AsterDragonflyKit.Ports.PLANE - .006 - .094 * absf(AsterDragonflyKit.Ports.SLOPE))
		ammo.tick(1.0 / 120.0)
	_check(gap > 0.0 and not casing.orientation.y.is_equal_approx(axis), "case clears lip before tumbling")

func _stinger(gun: AsterTurret) -> void:
	var bug := _target(gun, AsterBug.Kind.GROUND)
	var state := gun._salvo
	var count := ammo._cases.size()
	_check(state._skins[0].piece.get_parent() == gun._stinger_kit.fixed_carriage, "T-2 mask follows recoil")
	_fire(gun, bug)
	_check(ammo._rounds.back().payload == Payload.STANDARD and is_equal_approx(state.heat[0], .23),
		"stock dart heats a single tube")
	gun.tuning.apply_upgrade(AsterTurretTuning.Path.SPECIAL_AMMO)
	_check(is_equal_approx(state.heat[0], .23), "AP upgrade preserves temperature")
	var slot := fx._next
	var visual := gun._stinger_muzzle.global_position
	var origin := gun._carriage.to_global(AsterTurret.STINGER_MUZZLE)
	_fire(gun, bug)
	var bullet: AsterBallistics.Round = ammo._rounds.back()
	var jet := fx._gun_jets[slot]
	var colors: PackedColorArray = jet.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	_check(bullet.source == gun and bullet.gauss and bullet.payload == Payload.PIERCING and not colors.is_empty()
		and colors[0].to_html(false) == AsterTurretTuning.PAYLOAD_COLORS[Payload.PIERCING].to_html(false)
		and ammo._cases.size() == count, "blue AP pulse, original gun, no brass")
	_check(jet.global_position.distance_to(visual) < .004 and bullet.position.distance_to(origin) < .004,
		"AP jet and dart retain their pre-recoil starts")
	gun.set_fire_fx_visible(false)
	_fire(gun, bug)
	gun.set_fire_fx_visible(true)
	_lifecycle(gun)

func _fire(gun: AsterTurret, bug: AsterBug) -> void:
	var slot := fx._next
	var count := ammo._rounds.size()
	# Two spread rolls, then four for the T-3 case and one for its size.
	seed(723)
	for i in (2 if gun._salvo.gauss else 6):
		randf_range(-1, 1)
	var size := 1.0 if gun._salvo.gauss else randf_range(.79, 1.14)
	var expected := randi()
	seed(723)
	gun._shot_timer = 0.0
	gun.tick(0.0, [bug])
	_check(randi() == expected and ammo._rounds.size() == count + 1, "shot preserves gameplay RNG")
	if gun._fire_fx_visible:
		_check(fx._next == (slot + 1) % AsterEffects.COUNT and is_equal_approx(fx._gun_jets[slot].scale.x, size),
			"exactly one jet with the original scale roll")
	else:
		_check(fx._next == slot, "hidden shot skips jet allocation")

func _lifecycle(gun: AsterTurret) -> void:
	var state := gun._salvo
	var heat := state.heat[0]
	gun.rounds = 0
	gun.has_box = false
	gun.tick(1.0, [])
	_check(state.heat[0] > 0.0 and state.heat[0] < heat, "cool while empty")
	heat = state.heat[0]
	gun.start_drone_reload(10)
	gun._advance_reload(gun.reload_left)
	_check(gun.rounds == 10 and state.heat[0] == heat, "new box preserves heat")
	gun.destroy()
	_check(gun.repair(gun.max_hp) and state.last_bore == -1 and state.heat.count(0.0) == state.heat.size()
		and not state._skins[0].piece.visible, "repair restores cold metal")
