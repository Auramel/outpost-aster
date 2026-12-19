extends SceneTree

const GAME := preload("res://scenes/outpost.tscn")
const Burst = preload("res://assets/fx01/kit/burst.gd")
const Flash = AsterEffects.Flash
const Salvo = AsterEffects.Salvo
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
		fx.rocket_trail(tip)
	_check(first.sprite.texture == Burst.ATLAS and fx._next_fume == 2, "wrap keeps live operator gas")
	fx._process(.18)
	fx._next_fume = 0
	fx.rocket_trail(tip)
	_check(first.sprite.texture == AsterBattleDust.puff_texture() and first.sprite.frame == 0
		and first.sprite.hframes == 1 and first.sprite.vframes == 1 and first.peak == .62
		and not first.operator_gas, "ordinary dust restored")
	fx._physics_process(.3)
	_check(not limiter.request(true, 400, true) and not limiter.request(true, 1, false), "far and hidden excluded")
	_check_salvo_slots(fx, tip, axis)
	for rank in 6:
		if rank > 0:
			player.rifle_tuning.apply_upgrade(AsterRifleTuning.Path.DAMAGE)
		player._carbine.update_heat(1.0, true)
		for skin in player._carbine._skins:
			_check(skin.piece.visible == skin.piece.get_parent_node_3d().visible
				and skin.piece.layers == AsterModels.VIEWMODEL_LAYER, "heat follows rank %d" % rank)
	_check(player._carbine.muzzle_offset.position.z < -.029 and player._gun_flash.position == player.MUZZLE,
		"R5 muzzle extension")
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
	fx.rocket_trail(tip)
	_check(fume.sprite.texture == AsterBattleDust.puff_texture() and fume.sprite.hframes == 1
		and fume.peak == .62 and fume.duration == 1.25 and fume.age == 0.0, "rocket restores dust after T-3")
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
