extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const Burst = preload("res://assets/fx01/kit/burst.gd")
const Flash = AsterEffects.Flash
const Salvo = AsterEffects.Salvo
const Charge = AsterEffects.Charge
const Fx03Flash = AsterEffects.Fx03Flash
const Flight = AsterEffects.Flight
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
	seed(723)
	var game: Node = GAME.instantiate()
	root.add_child(game)
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var fx: AsterEffects = game.effects
	var player: AsterPlayer = game.player
	var axis := -player.eye.global_basis.z
	var tip := player.eye.global_position + axis
	var limiter := fx._gas_budget
	for i in 3:
		_check(limiter.request(true, 4, true), "wall burst")
	_check(not limiter.request(true, 4, true), "wall cap")
	var barrel := Burst.Barrel.new()
	barrel.fired()
	fx.rifle_gas(barrel, tip, axis, true)
	var first := fx._fumes[0]
	_check(first.operator_gas and first.sprite.texture == Burst.ATLAS and first.sprite.frame >= 12
		and is_equal_approx(first.peak, .32 * .46) and first.duration == .175, "operator reserve and ADS gas")
	fx.rifle_gas(barrel, tip, axis, true)
	_check(fx._next_fume == 1, "one allocation per eligible shot")
	for i in AsterEffects.FUME_COUNT:
		fx.piercing_impact(tip, axis)
	_check(first.sprite.texture == Burst.ATLAS and fx._next_fume == 2, "wrap keeps live operator gas")
	fx._process(.18)
	fx._next_fume = 0
	fx.piercing_impact(tip, axis)
	_check(first.sprite.texture == AsterBattleDust.puff_texture() and first.sprite.frame == 0
		and first.sprite.hframes == 1 and first.sprite.vframes == 1 and first.peak == .62
		and not first.operator_gas, "ordinary dust restored")
	fx._physics_process(.3)
	_check(not limiter.request(true, 400, true) and not limiter.request(true, 1, false), "far and hidden excluded")
	_check_salvo_slots(fx, tip, axis)
	_check_heavy_slots(fx, tip, axis)
	_check_operator_slots(fx, player, tip, axis)
	await _check_cover(fx, tip, axis)
	_check(not player.rifle_tuning.apply_upgrade(AsterRifleTuning.Path.DAMAGE), "no damage upgrade")
	player._carbine.update_heat(1.0, true)
	var barrel_skin := player._carbine._skins[0]
	_check(player._carbine._skins.size() == 1 and barrel_skin.piece.visible
		and barrel_skin.piece.layers == AsterModels.VIEWMODEL_LAYER, "factory barrel heat")
	_check(absf(player._carbine.muzzle_offset.position.z) < .001 and player._gun_flash.position == player.MUZZLE,
		"fixed muzzle")
	for i in 34:
		player._shot_timer = 0.0
		player.fire_rifle()
		player._barrel.tick(.1)
	_check(player._barrel.heat == 1.0 and player._carbine._skins[0].piece.visible, "full rifle heat")
	_check(player._barrel.tick(.12) and not player._barrel.tick(.02), "one residual wisp")
	player.set_tool(2)
	player.input_enabled = false # No locomotion in the disabled physics space.
	for i in 480:
		player._physics_process(1.0 / 60)
	player.set_tool(1)
	_check(player._barrel.heat == 0.0 and not player._carbine._skins[0].piece.visible, "cool while holstered")
	game.free()
	for i in 6:
		await process_frame
		OS.delay_msec(20)
	print("FX POOLS %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

func _check_salvo_slots(fx: AsterEffects, tip: Vector3, axis: Vector3) -> void:
	var state := Burst.Barrel.new(true)
	var gauss := Salvo.new(true, Burst)
	var flak := Salvo.new(false, Burst)
	var slot := fx._next
	var jet := fx._gun_jets[slot]
	var stock := jet.mesh
	state.fired()
	fx.thresher_flash(tip, axis, true, state, true)
	_check(jet.mesh == Burst.select(state.variant, true, false, false, true), "incendiary jet")
	var light := fx._next_gun_light
	fx._next = slot
	gauss.fired(1, 0)
	fx.salvo_flash(tip, Vector3.UP, gauss, true)
	_check(jet.mesh == Flash.select(true, true, false, gauss.variant) and jet.scale.is_equal_approx(Vector3.ONE)
		and jet.global_basis.is_finite() and jet.material_override == null and fx._time[slot] == .064
		and fx._gun_lights[light].light_color == Color("#67d7ff"), "T-2 restores unit scale and cool AP light")
	_check(fx._gas_budget._wall == 1.0, "T-1 and T-2 consume the same three-token wall reserve")
	fx._physics_process(.3)
	var fume_slot := fx._next_fume
	var fume := fx._fumes[fume_slot]
	for shot in 4:
		fx._next = slot
		flak.fired(1 if shot % 2 == 0 else -1, shot)
		fx.salvo_flash(tip, axis, flak, false)
		flak.tick(.05)
	_check(jet.mesh == Flash.select(false, false, false, flak.variant) and fx._time[slot] == .043
		and jet.scale.x >= .79 and jet.scale.x <= 1.14 and not fx._muzzles[slot].visible, "T-3 replaces the AP jet")
	_check(fx._next_fume == fume_slot + 1 and fume.sprite.texture == Burst.ATLAS
		and fume.duration == .185 and fume.peak == .33, "one T-3 gas interval for all four bores")
	fx._next_fume = fume_slot
	fx.piercing_impact(tip, axis)
	_check(fume.sprite.texture == AsterBattleDust.puff_texture() and fume.sprite.hframes == 1
		and fume.peak == .62 and fume.duration == .28 and fume.age == 0.0, "impact restores dust after T-3")
	fx._next = slot
	fx._next_gun_light = light
	fx.thresher_flash(tip + axis * 26, axis, true, state)
	_check(jet.mesh == Burst.select(state.variant, true, false, true)
		and fx._gun_lights[light].light_color == Color("#ffc18a"), "distant T-1 restores warm light")
	fx._next = slot
	fx.repair_beam(tip, tip + axis)
	_check(not jet.visible and jet.mesh == stock and jet.scale == Vector3.ONE, "beam after heavy jet")
	for i in 3:
		gauss.fired(1, i)
		fx.salvo_flash(tip, axis, gauss, false)
	_check(fx._next_fume == fume_slot + 3 and fx._gas_budget._wall == 0.0, "two remaining wall tokens")
	fx._physics_process(.3)
	_check(not gauss.request_gas(fx._gas_budget, 1, true), "denied gas is never replayed")

func _check_heavy_slots(fx: AsterEffects, tip: Vector3, axis: Vector3) -> void:
	var launcher := Charge.new(true)
	var artillery := Charge.new(false)
	var slot := fx._next
	var jet := fx._gun_jets[slot]
	var light_slot := fx._next_gun_light
	var light := fx._gun_lights[light_slot]
	var gas_slot := fx._next_fume
	var fume := fx._fumes[gas_slot]
	var children := fx.get_child_count()
	seed(3045)
	var roll := randf_range(.79, 1.14)
	randf_range(.79, 1.14)
	var expected := randi()
	seed(3045)
	launcher.fired(0)
	fx.rocket_flash(tip, axis, true, launcher)
	_check(jet.mesh == Fx03Flash.select(true, true, false, launcher.variant)
		and jet.scale.is_equal_approx(Vector3.ONE * roll) and fx._time[slot] == .095
		and not fx._muzzles[slot].visible and jet.material_override == null, "T-4 CLST jet and size roll")
	_check(fume.sprite.texture == Burst.ATLAS and fume.duration == .32 and fume.peak == .32
		and light.visible and light.light_color == Color("#ffb77d"), "T-4 gas and launch light")
	fx._next = slot
	fx._next_gun_light = light_slot
	fx._next_fume = gas_slot
	artillery.fired(1)
	fx.artillery_flash(tip, Vector3.UP, true, artillery)
	_check(jet.mesh == Fx03Flash.select(false, true, false, artillery.variant)
		and jet.scale.is_equal_approx(Vector3.ONE) and fx._time[slot] == .13
		and jet.global_basis.is_finite() and not fx._muzzles[slot].visible, "T-5 HE replaces T-4 jet")
	_check(fume.sprite.texture == Burst.ATLAS and fume.duration == .43 and fume.peak == .38
		and light.light_color == Color("#ff7244") and light.light_energy == 9.0, "T-5 gas and heavy light")
	var next := fx._next
	launcher.fired(1)
	fx.rocket_flash(tip, axis, false, launcher, false)
	fx.hide()
	artillery.fired(2)
	fx.artillery_flash(tip, axis, false, artillery)
	fx.show()
	_check(fx._next == next and not launcher.request_gas(fx._gas_budget, 1, true)
		and not artillery.request_gas(fx._gas_budget, 1, true), "hidden shots consume pending gas")
	_check(randi() == expected, "one T-4 roll even when hidden, none for T-5")
	var bullet := AsterBallistics.Round.new()
	bullet.fx03 = true
	bullet.projectile = AsterBallistics.Projectile.ROCKET
	bullet.position = tip
	bullet.velocity = axis * 50.0
	bullet.direction = axis
	bullet.traveled = 7.0
	bullet.flight_age = Flight.TRAIL_STEP
	bullet.trail_left = Flight.TRAIL_STEP
	fx._next_fume = gas_slot
	fx.rocket_trail(bullet, Flight.TRAIL_STEP)
	_check(fume.sprite.texture == Burst.ATLAS and fume.duration == .38 and fume.peak == .25
		and fume.sprite.global_position.distance_to(tip - axis * .78) < .001
		and fx._gas_budget._wall == 0.0, "rocket nozzle trail consumes final wall token")
	fx._next_fume = gas_slot
	fx.piercing_impact(tip, axis)
	_check(fume.sprite.texture == AsterBattleDust.puff_texture() and fume.sprite.frame == 0
		and fume.sprite.hframes == 1 and fume.sprite.vframes == 1
		and fume.peak == .62 and fume.duration == .28, "impact restores dust after FX-03")
	gas_slot = fx._next_fume
	next = fx._next
	fx.artillery_flash(tip, axis)
	_check(fx._next_fume == gas_slot and fx._gun_jets[next].visible, "empty budget skips gas only")
	fx._physics_process(.3)
	fx.hide()
	bullet.flight_age += Flight.TRAIL_STEP
	fx.rocket_trail(bullet, Flight.TRAIL_STEP)
	fx.show()
	_check(fx._next_fume == gas_slot and fx._gas_budget._wall == 3.0, "hidden trail keeps wall reserve")
	bullet.position = tip - axis * 2.0
	bullet.flight_age += Flight.TRAIL_STEP
	fx.rocket_trail(bullet, Flight.TRAIL_STEP)
	bullet.position = tip
	bullet.flight_age += .01
	fx.rocket_trail(bullet, .01)
	_check(fx._next_fume == gas_slot and is_equal_approx(bullet.trail_left, Flight.TRAIL_STEP - .01),
		"offscreen trail is never replayed")
	fx._next_gun_light = light_slot
	fx.thresher_flash(tip, axis, true)
	_check(light.light_color == Color("#ffc18a") and light.light_energy == 4.0
		and is_equal_approx(fx._gun_light_left[light_slot], .056), "T-1 restores light after HE")
	fx._process(.14)
	_check(not jet.visible and jet.mesh == AsterEffects._rifle_flash_mesh
		and jet.material_override == null and jet.scale == Vector3.ONE and not light.visible,
		"FX-03 slots expire and restore mesh")
	slot = fx._next
	for i in AsterEffects.COUNT + 1:
		artillery.fired(i)
		fx.artillery_flash(tip + axis * 32, axis, false, artillery)
	_check(fx.get_child_count() == children and fx._next_fume == gas_slot
		and fx._gun_jets[slot].mesh == Fx03Flash.select(false, false, true, artillery.variant),
		"distant flashes reuse the ring without gas or new nodes")

func _check_operator_slots(fx: AsterEffects, player: AsterPlayer, tip: Vector3, axis: Vector3) -> void:
	fx._physics_process(.4)
	for i in 3:
		_check(fx._gas_budget.request(true, 4, true), "wall token available")
	var slot := fx._next_fume
	var fume := fx._fumes[slot]
	var gun := AsterEffects.Fx04Salvo.new(&"shotgun")
	gun.fired(0, false, true)
	fx.operator_gas(gun, tip, axis, true)
	_check(fume.operator_gas and fume.sprite.texture == Burst.ATLAS and fume.sprite.frame == 13
		and fume.peak == .32 and fume.duration == .203, "DK-12 uses protected token")
	var next := fx._next_fume
	fx.operator_gas(gun, tip, axis, true)
	_check(fx._next_fume == next, "no duplicate after pellet fan")
	fx._process(.21)
	fx._next_fume = slot
	fx.piercing_impact(tip, axis)
	_check(not fume.operator_gas and fume.sprite.texture == AsterBattleDust.puff_texture()
		and fume.sprite.frame == 0 and fume.peak == .62, "dust replaces operator puff")
	var hits := PackedVector3Array([tip + axis, tip + axis + Vector3.RIGHT])
	player.set_tool(2)
	player._game.repair_beams(player.repair_tip(), hits, false)
	fx._process(.01)
	_check(fx.gear._used == 11 and not fx.gear._main, "first area-only neighbour is secondary")
	player._game.repair_beams(player.repair_tip(), hits, true)
	fx._process(.01)
	_check(fx.gear._used == 13 and fx.gear._main, "main and secondary repair")
	fx.gear.blade(tip, axis, Vector3.RIGHT, true, true)
	fx.gear.grenade(tip, Vector3.UP, true, 4.)
	fx.hide()
	fx.show()
	fx._process(.01)
	_check(fx.gear._used == 0 and not fx.gear.repairing(), "no replay on visibility change")
	player.set_tool(1)
	fx._physics_process(.4)

func _check_cover(fx: AsterEffects, tip: Vector3, axis: Vector3) -> void:
	var cover := Node3D.new()
	root.add_child(cover)
	AsterArt.collider(cover, Vector3.ONE * .25, tip - axis * .5, AsterArt.SOLID)
	await physics_frame
	await physics_frame
	var gas := fx._next_fume
	var light := fx._next_gun_light
	var slot := fx._next
	fx.rocket_flash(tip, axis)
	fx.artillery_flash(tip, axis)
	_check(fx._next_fume == gas and fx._next_gun_light == light and fx._gas_budget._wall == 3.0,
		"solid cover blocks gas and unshadowed light for both heavy guns")
	for i in 2:
		var jet := fx._gun_jets[(slot + i) % AsterEffects.COUNT]
		var material := jet.mesh.surface_get_material(0) as StandardMaterial3D
		_check(jet.visible and not material.no_depth_test, "covered muzzle keeps depth testing")
	cover.free()
