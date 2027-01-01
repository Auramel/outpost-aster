class_name AsterPlayer
extends CharacterBody3D

const EYE_FOV := 56.
const HIP_POSITION := Vector3(0.309, -0.326, -0.57)
const REPAIR_POSITION := Vector3(0.30, -0.30, -0.53)
const FIRING_GRIP := Vector3(0.025, -0.135, 0.060)
const CARBINE_GRIP := Vector3(.025, -.116, -.0028)
const SUPPORT_GRIP := Vector3(-.033, -.048, -.5475)
const MAGAZINE_SEAT := Vector3(0, -.017269, -.236867)
const RELOAD_GRIP := Vector3(-.069, -.195, -.282)
const SIGHT_HEIGHT := 0.211
const CARBINE_SIGHT_LIFT := 0.054
const AIM_POSITION := Vector3(0, -SIGHT_HEIGHT, -0.61)
const MUZZLE := Vector3(0, 0.027, -0.998)
const BOLT_SEAT := Vector3(.071056, .062702, -.183868)
const BOLT_CYCLE := 0.092
const HIP_FLASH_SIZE := Vector3(1.42, 1.46, 1.32)
const Burst = preload("res://assets/fx01/kit/burst.gd")
const REPAIR_TIP := Vector3(0, 0.028, -0.53)
const WORLD_RUN_LEAD := .31
const RIFLE_RUN_LEAD := .46
const JOG_BLEND := .57
const WEAPON_CLEARANCE := .13
const WEAPON_COVER := AsterArt.SOLID | AsterArt.ACCESS
const TOOL_TIP_MARGIN := Vector3.FORWARD * .065
const AIM_TRANSITION := 0.16
const WALK_PHASE_PER_METRE := 1.25
const BINOCULAR_SLOT := 5
const KNIFE_SLOT := 6
const Catalog = preload("res://scripts/weapon_tuning.gd")
const Kind = Catalog.Kind
const BINOCULAR_ZOOMS := [1, 2, 4, 8, 16]
const BINOCULAR_POSITION := Vector3(0, -.177, -.326)
const STAND_HEIGHT := 1.69
const CROUCH_HEIGHT := 1.08
const PRONE_HEIGHT := .68
const PRONE_EYE := .50
const BODY_RADIUS := 0.33
const STAND_EYE := 1.55
const CROUCH_EYE := 0.96
const RiflePath = AsterRifleTuning.Path
const RepairPath = AsterRepairTuning.Path

const Config := preload("res://scripts/operator_config.gd")
const HMG := preload("res://scripts/manual_hmg.gd")
var emplacements: Array[Node3D] = []
var mounted: Node3D
var view := preload("res://scripts/operator_view.gd").new()
var motion := preload("res://scripts/weapon_motion.gd").new()
var shot_age := INF
var zoom := 0.
var bipod := preload("res://scripts/operator_bipod.gd").new()
var weather := preload("res://scripts/operator_weather.gd").new()
var eye := Camera3D.new()
var movement_audio := AsterPlayerMovementAudio.new()
var weapon_audio := AsterWeaponAudio.new()
var hp: float
var max_hp: float
var magazine: int
var reserve: int
var alive := true
var tool := 1
var _binocular_step := 0
var sensitivity := 0.00255
var aim_amount := 0.0
var crouching := false
var prone := false
var effort := preload("res://scripts/operator_effort.gd").new()
var _prone_shape := CapsuleShape3D.new()
var _legs_shape := CapsuleShape3D.new()
var trigger_pull := 0.
var carbine_grasp := 0.
var gesture_progress := 0.
const GESTURE_SECONDS := 1.18
var _gesture_left := 0.
var _wipe_left := 0.
var wipe_audio := preload("res://scripts/visor_audio.gd").new()
var sprinting := false
var gait := &"idle"
const Fault := preload("res://scripts/sand_fault.gd")
var feed_faults := [Fault.new(), Fault.new(), Fault.new(), Fault.new(), Fault.new()]
var fault: Fault:
	get:
		return feed_faults[weapons.primary]

var reload_left := 0.0
var damage_flash := 0.0
var hit_flash := 0.0
var hit_armored := false
var input_enabled := true
var interaction: AsterInteraction
var rifle_tuning := AsterRifleTuning.new()
var weapons := preload("res://scripts/operator_weapons.gd").new()
var weapon_view := preload("res://scripts/weapon_view.gd").new()
var repair_tuning := AsterRepairTuning.new()
var _game: Node
var _balance: AsterBalance
var _body_collision := CollisionShape3D.new()
var _rider := AsterOperatorSurface.Rider.new()
var _stand_shape := CapsuleShape3D.new()
var _crouch_shape := CapsuleShape3D.new()
var _head_clearance := CapsuleShape3D.new()
var _sprint_blend := 0.0
var _weapon_slot := Node3D.new()
var _weapon_sweep := PhysicsShapeQueryParameters3D.new()
var _weapon_retract := 0.0
var _fire_depth := 1.
var _display_depth := 1.
var _rifle := Node3D.new()
var _rifle_visual := Node3D.new()
var _carbine := AsterCarbineModel.new()
var _repair_tool := Node3D.new()
var _binoculars: Node3D
var _bolt := Node3D.new()
var _bolt_left := 0.0
var _flash_size := Vector3.ONE
var _flash_duration := .052
var _flash_energy := 3.6
var _barrel := Burst.Barrel.new()
var _fire_fx_visible := true
var _rifle_magazine := Node3D.new()
var _support_hand: MeshInstance3D
var _gun_flash: MeshInstance3D
var _flash_light: OmniLight3D
var thermal_enabled := false
var flashlight := SpotLight3D.new()
var weapon_fill := OmniLight3D.new()
var _shot_timer := 0.0
var _reload_duration := 1.0
var _reload_capacity := 0
var _draw_left := 0.
var _repair_effect_left := 0.0
var _recoil := 0.0
var _view_kick := 0.0
var deck_motion := 0.0
var _jolt := 0.0
var _jolt_phase := 0.0
var _walk_phase := 0.0
var _firing_visual := 0.0
var _await_fire_release := false
var _await_stab_release := false
var _native_mouse := false

func setup(game: Node, spawn: Vector3) -> void:
	_game = game
	_balance = game.balance
	_native_mouse = OS.has_feature("macos") and not game.automated
	collision_layer = AsterArt.PLAYER
	collision_mask = AsterArt.SOLID | AsterArt.ACCESS | AsterArt.TANK | AsterArt.OPERATOR_BARRIER
	var clearance := SphereShape3D.new()
	clearance.radius = WEAPON_CLEARANCE
	_weapon_sweep.shape = clearance
	_weapon_sweep.collision_mask = WEAPON_COVER
	_weapon_sweep.margin = .012
	floor_snap_length = 0.45
	# Ride moving platforms without inheriting a departing cargo drone's launch speed.
	platform_on_leave = PLATFORM_ON_LEAVE_DO_NOTHING
	_stand_shape.radius = BODY_RADIUS
	_stand_shape.height = STAND_HEIGHT
	_crouch_shape.radius = BODY_RADIUS
	_crouch_shape.height = CROUCH_HEIGHT
	_prone_shape.radius = BODY_RADIUS
	_prone_shape.height = PRONE_HEIGHT
	_legs_shape.radius = .232
	_legs_shape.height = 1.38
	_head_clearance.radius = BODY_RADIUS
	_head_clearance.height = STAND_HEIGHT - CROUCH_HEIGHT + 0.30
	_set_stance(false)
	add_child(_body_collision)
	eye.position.y = STAND_EYE
	eye.fov = _balance.hip_fov
	eye.near = 0.055
	add_child(eye)
	eye.make_current()
	flashlight.name = "Flashlight"
	# Keep the spotlight's tip beyond the camera's near plane for clustered light culling.
	flashlight.position.z = -0.16
	flashlight.light_color = Color("#ecf3ff")
	flashlight.light_energy = 9.2
	flashlight.spot_range = 34.0
	flashlight.spot_angle = 35.0
	flashlight.spot_angle_attenuation = 1.45
	flashlight.light_cull_mask &= ~AsterModels.VIEWMODEL_LAYER
	flashlight.shadow_caster_mask &= ~AsterModels.VIEWMODEL_LAYER
	flashlight.shadow_enabled = true
	flashlight.shadow_bias = 0.06
	flashlight.hide()
	eye.add_child(flashlight)
	view.setup(self)
	eye.add_child(view.carry)
	view.carry.add_child(_weapon_slot)
	_weapon_slot.position = HIP_POSITION
	_build_tools()
	interaction = AsterInteraction.new()
	interaction.game = game
	interaction.player = self
	add_child(interaction)
	add_child(movement_audio)
	add_child(wipe_audio)
	add_child(weapon_audio)
	weapon_audio.setup(eye)
	bipod.setup(_weapon_slot)
	respawn(spawn, true)
	for socket: Vector3 in Config.HMG_SOCKETS:
		var mount_point := HMG.new()
		game.add_child(mount_point)
		emplacements.append(mount_point)
		mount_point.setup(game, self, socket)

func _build_tools() -> void:
	_weapon_slot.add_child(_rifle)
	_weapon_slot.add_child(_repair_tool)
	_rifle_visual.name = "CarbineVisual"
	_rifle.add_child(_rifle_visual)
	_bolt.name = "carbine_bolt"
	_bolt.position = BOLT_SEAT
	_rifle_visual.add_child(_bolt)
	_rifle_magazine.name = "carbine_magazine"
	_rifle_magazine.position = MAGAZINE_SEAT
	_rifle_visual.add_child(_rifle_magazine)
	rifle_tuning.setup(_balance)
	weapons.setup(self, _game)
	motion.equip(weapons.primary)
	_weapon_slot.add_child(weapon_view)
	weapon_view.hide()
	_carbine.attach(_rifle_visual, _rifle_magazine, _bolt, rifle_tuning)
	_support_hand = MeshInstance3D.new()
	_support_hand.name = "SupportSocket"
	_support_hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_support_hand.position = SUPPORT_GRIP
	_support_hand.layers = AsterModels.VIEWMODEL_LAYER
	_rifle_visual.add_child(_support_hand)
	var tool_body := AsterModels.attach(_repair_tool, &"repair", Vector3.ZERO, Vector3.ONE, false)
	tool_body.layers = AsterModels.VIEWMODEL_LAYER
	preload("res://scripts/factory_marks.gd").repair(tool_body)
	repair_tuning.setup(_balance, _repair_tool)
	max_hp = _balance.player_hp
	var fill := weapon_fill
	fill.position = Vector3(-0.35, 0.24, -0.35)
	fill.light_color = Color("#c9d8eb")
	fill.light_energy = 0.66
	fill.omni_range = 2.4
	fill.light_cull_mask = AsterModels.VIEWMODEL_LAYER | view.body.SLEEVE_LAYER
	eye.add_child(fill)
	Burst.prepare()
	_gun_flash = AsterEffects.rifle_flash(_carbine.muzzle_offset, MUZZLE)
	_gun_flash.mesh = Burst.select(0)
	_gun_flash.layers = AsterModels.VIEWMODEL_LAYER | 1
	_gun_flash.hide()
	_flash_light = OmniLight3D.new()
	_flash_light.position = MUZZLE + Vector3.FORWARD * .14
	_flash_light.light_color = Color("#ffc18a")
	_flash_light.light_energy = 1.8
	_flash_light.omni_range = 1.65
	_flash_light.light_cull_mask = AsterModels.VIEWMODEL_LAYER
	_carbine.muzzle_offset.add_child(_flash_light)
	_flash_light.hide()
	_repair_tool.hide()

func set_remote(enabled: bool) -> void:
	if enabled:
		_cancel_wipe()
	if enabled and mounted:
		mounted.leave()
	view.set_remote(enabled)


func _process(delta: float) -> void:
	if _game and alive:
		view.tick(delta)


func mount(gun: Node3D, at: Vector3) -> void:
	fault.cancel()
	view.body.jam_progress = 0.
	interaction.cancel()
	_cancel_wipe()
	effort.discontinuity()
	clear_aim()
	view.reset()
	gait = &"idle"
	_sprint_blend = 0.
	_rider.reset()
	_set_stance(false)
	eye.position.y = STAND_EYE
	reload_left = 0.
	weapon_audio.cancel_reload()
	suppress_held_fire()
	movement_audio.reset()
	_game.effects.gear.release()
	_game.effects.clear_operator_gas()
	_weapon_slot.hide()
	flashlight.hide()
	global_position = at
	rotation.y = gun.global_rotation.y
	eye.rotation.x = 0.
	velocity = Vector3.ZERO
	mounted = gun


func dismount(at: Vector3) -> void:
	if at.is_finite():
		global_position = at
	mounted = null
	view.reset()
	eye.make_current()
	_weapon_slot.visible = alive
	weapon_audio.cancel_reload()
	weapon_audio.release_trigger()
	interaction.cancel()
	suppress_held_fire()


func look(relative: Vector2) -> void:
	if view.remote:
		return
	if mounted:
		mounted.look(relative, sensitivity)
		return
	if view.inspecting and aim_amount < .9:
		view.orbit(relative, sensitivity)
		return
	var scale := sensitivity * lerpf(1.0, _balance.aim_sensitivity_factor, aim_amount)
	if tool == BINOCULAR_SLOT:
		scale /= binocular_magnification()
	elif tool == 1 and weapons.primary == Kind.SNIPER:
		if not view.third:
			scale = sensitivity*tan(deg_to_rad(eye.fov*.5))/tan(deg_to_rad(EYE_FOV*.5))
	var old := global_transform
	rotate_y(-relative.x * scale)
	eye.rotation.x = clampf(eye.rotation.x - relative.y * scale, -1.51, 1.51)
	bipod.constrain(self)
	if prone or bipod.active:
		var target := global_transform
		var pivot := bipod.active and bipod.feet.size() == 2
		if pivot:
			var joint := bipod._pivot
			target.origin += joint - target * (old.affine_inverse() * joint)
		global_transform = old
		if (_turn_clear(old, target) if prone else not test_move(old,target.origin-old.origin)):
			global_transform = target
			if pivot:
				bipod._anchor = global_position
				bipod.follow_eye(self)

func move_speed() -> float:
	if prone:
		return _balance.player_speed * Config.CRAWL_SPEED
	var stance_factor := _balance.crouch_speed_factor if crouching else (_balance.sprint_speed_factor if sprinting else 1.0)
	return _balance.player_speed * stance_factor * lerpf(1.0, _balance.aim_speed_factor, aim_amount)

func magazine_capacity() -> int:
	return roundi(weapons.active().stat(RiflePath.MAGAZINE))

func _visual_heat() -> float:
	return _barrel.heat * lerpf(.94, 1.0, _game.daylight.sky_brightness)

func set_fire_fx_visible(active: bool) -> void:
	_fire_fx_visible = active
	weapon_view.set_fire_fx_visible(active and alive and not scoped(), _game.daylight.sky_brightness)
	if not active or not alive:
		_firing_visual = 0.0
		_game.effects.clear_operator_gas()
		_game.effects.gear.reset()
	_carbine.update_heat(_visual_heat(), active and _rifle.visible and alive)
	_gun_flash.visible = active and _firing_visual > 0.0
	_flash_light.visible = _gun_flash.visible

func _muzzle_visible() -> bool:
	return AsterArt.ray(get_world_3d(), eye.global_position, _gun_flash.global_position, WEAPON_COVER).is_empty()

func _physics_process(delta: float) -> void:
	if not alive or not input_enabled or _game.lost or mounted or view.remote:
		gait = &"idle"
	if alive and not _game.lost and (input_enabled or view.remote):
		weather.tick(self, delta, _game.daylight.storm_active())
	weapon_view.advance_fx(delta)
	if _barrel.heat > 0.0:
		var tail := _barrel.tick(delta)
		var allowed: bool = alive and input_enabled and not _game.lost and _rifle.is_visible_in_tree() and _fire_fx_visible
		_carbine.update_heat(_visual_heat(), allowed)
		if tail and allowed and reload_left <= 0.0 and _muzzle_visible():
			_game.effects.rifle_gas(_barrel, _gun_flash.global_position, -_rifle_visual.global_basis.z, aim_amount > .5, true)
	if not alive or not input_enabled or _game.lost:
		weapon_view.set_fire_fx_visible(false, _game.daylight.sky_brightness)
		_firing_visual = 0.0
		_gun_flash.hide()
		_flash_light.hide()
		_game.effects.gear.release()
		_rider.reset()
		effort.discontinuity()
		_cancel_wipe()
		_set_trigger(0.)
		if alive and not _game.lost:
			effort.update(self, delta, Vector3.ZERO, false)
		movement_audio.reset()
		return
	var using_terminal: bool = _game.tuning_open
	var continuous_motion := not using_terminal and movement_audio.continuous_from(global_position)
	effort.begin_motion(self)
	_rider.carry(self)
	var buttons := DisplayServer.mouse_get_button_state() if _native_mouse else 0
	var firing := _combat_pressed(&"fire", buttons)
	var aiming := _combat_pressed(&"aim", buttons)
	if using_terminal or mounted or view.remote:
		_cancel_wipe()
		_set_trigger(0.)
	elif trigger_pull > 0. and (not firing or _await_fire_release or reload_left > 0. or fault.severity > 0):
		_set_trigger(move_toward(trigger_pull, 0., delta * 16.))
	if not using_terminal and not view.remote and Input.is_action_just_pressed(&"thermal"):
		thermal_enabled = not thermal_enabled
	if mounted:
		effort.update(self, delta, Vector3.ZERO, false)
		effort.discontinuity()
		damage_flash = maxf(0., damage_flash - delta * 1.65)
		hit_flash = maxf(0., hit_flash - delta)
		if Input.is_action_just_pressed(&"interact") or using_terminal or not mounted.supported:
			mounted.leave()
			return
		if Input.is_action_just_pressed(&"reload"):
			mounted.load_from_stock()
		if not firing:
			_await_fire_release = false
		mounted.trigger(firing and not _await_fire_release)
		return
	if not using_terminal and not view.remote:
		view.handle_input(firing, aiming)
	var axis := Vector2.ZERO
	if using_terminal:
		sprinting = false
		movement_audio.reset()
	else:
		axis = Input.get_vector(&"left", &"right", &"forward", &"back")
		_update_stance(axis, firing or aiming)
	eye.position.x = 0.
	eye.position.z = 0.
	view.body.advance_stance(self, delta)
	var direction := global_basis * Vector3(axis.x, 0, axis.y)
	var speed := move_speed()
	velocity.x = move_toward(velocity.x, direction.x * speed, 34.0 * delta)
	velocity.z = move_toward(velocity.z, direction.z * speed, 34.0 * delta)
	if prone and (velocity.x != 0. or velocity.z != 0.):
		var shift := AsterArt.horizontal(velocity) * delta
		if eye.position.y > PRONE_EYE + .05 or not _legs_clear(global_transform, shift):
			velocity.x = 0.
			velocity.z = 0.
	var was_grounded := is_on_floor()
	var platform_motion := get_platform_velocity() * delta if was_grounded and not using_terminal else Vector3.ZERO
	var launch_surface := &""
	var jumping := not using_terminal and Input.is_action_just_pressed(&"jump") and was_grounded and not crouching and not prone and effort.can_jump()
	if jumping:
		if continuous_motion:
			launch_surface = AsterPlayerMovementAudio.support_surface(self)
		velocity.y = _balance.jump_speed
	elif not is_on_floor():
		velocity.y -= 18.0 * delta
	_guard_weapon_step(delta)
	var vertical := velocity.y
	var trial: Node = _game.assault.battle_trial
	if trial != null and trial.full_native and delta > 0.:
		var body := _body_collision.shape as CapsuleShape3D
		var goal := global_position + velocity * delta
		var allowed: Vector3 = trial.pool.block_player(global_position, goal, body.radius, body.height, _body_collision.position.y)
		if allowed != goal:
			velocity = (allowed - global_position) / delta
	move_and_slide()
	_rider.track(self)
	var fall_speed := effort.finish_motion(self, was_grounded, vertical, delta)
	if not alive:
		return
	if jumping and get_position_delta().y - platform_motion.y > .004:
		effort.spend(Config.JUMP_COST)
	var travel := AsterArt.horizontal(get_position_delta() - platform_motion)
	var running := sprinting and was_grounded and is_on_floor() and travel.dot(direction) > delta * .25
	effort.update(self, delta, travel, running)
	var walking := not using_terminal and was_grounded and is_on_floor() and travel.length_squared() > delta * delta * .0225
	if prone:
		gait = &"crawl" if walking else &"prone"
	elif crouching:
		gait = &"crouch"
	elif running and walking and not effort.exhausted and travel.length() > delta * _balance.player_speed:
		gait = &"sprint"
	else:
		gait = &"walk" if walking else &"idle"
	_sprint_blend = move_toward(_sprint_blend, 1.0 if gait == &"sprint" else 0.0, delta * 7.0)
	if not using_terminal:
		var step_sound := &"sneak" if crouching or prone else &"run" if gait == &"sprint" else &"walk"
		movement_audio.update_contact(self, delta, continuous_motion, was_grounded, fall_speed,
			view.body._step, step_sound if walking and axis != Vector2.ZERO else &"", launch_surface)
	damage_flash = maxf(0.0, damage_flash - delta * 1.65)
	hit_flash = maxf(0.0, hit_flash - delta)
	# DK-12 uses an exact number of ticks per shell. An idle tick must
	# not shorten the first cycle, or round-off lengthen the next one.
	if tool == 1 and weapons.primary == Kind.SHOTGUN:
		_shot_timer = Catalog.reload_remaining(_shot_timer, delta)
	else:
		_shot_timer = maxf(-delta, _shot_timer - delta)
	_repair_effect_left = maxf(0.0, _repair_effect_left - delta)
	_firing_visual = maxf(0.0, _firing_visual - delta)
	_gun_flash.visible = _fire_fx_visible and _firing_visual > 0.0
	_flash_light.visible = _gun_flash.visible
	if _gun_flash.visible:
		var flash_strength := _firing_visual / _flash_duration
		_gun_flash.scale = _flash_size * lerpf(0.62, 1.0, flash_strength)
		_flash_light.light_energy = _flash_energy * flash_strength * flash_strength
	_bolt_left = maxf(0.0, _bolt_left - delta)
	_advance_recoil(delta)
	_jolt = move_toward(_jolt, 0.0, delta * 0.12)
	_jolt_phase += delta * 54.0
	eye.h_offset = _jolt * cos(_jolt_phase * 1.53) * 0.63
	eye.v_offset = _jolt * sin(_jolt_phase) - .105 * sin(PI * effort.landing)
	if deck_motion > 0.0:
		eye.h_offset += deck_motion * .48 * sin(_jolt_phase * .73)
		eye.v_offset += deck_motion * sin(_jolt_phase * 1.17)
	_walk_phase += delta * AsterArt.horizontal(velocity).length() * WALK_PHASE_PER_METRE
	var was_empty := reserve == 0
	reserve = AsterRedCanyonDepot.refill(global_position, _game as Node3D, _game.warehouse, reserve, reserve_capacity(), weapons.ammo_kind())
	if was_empty and reserve > 0:
		_reload_empty()
	if tool == 1 and fault.remaining > 0.:
		fault.advance(delta)
		view.body.jam_severity = fault.severity
		view.body.jam_progress = fault.progress()
	if reload_left > 0.0:
		_advance_reload(delta)
	_update_bolt()
	if weapons.throw_left > 0.0:
		weapons.advance_throw(delta)
	if using_terminal:
		_cancel_wipe()
		_game.effects.gear.release()
		return
	if Input.is_action_just_pressed(&"flashlight"):
		flashlight.visible = not flashlight.visible
	if Input.is_action_just_pressed(&"rifle"):
		set_tool(1)
	if Input.is_action_just_pressed(&"repair"):
		set_tool(2)
	if Input.is_action_just_pressed(&"knife"):
		set_tool(KNIFE_SLOT)
	if Input.is_action_just_pressed(&"binoculars"):
		set_tool(BINOCULAR_SLOT if tool != BINOCULAR_SLOT else 1)
	if Input.is_action_just_pressed(&"grenade"):
		weapons.select_grenade()
	if not view.inspecting:
		interaction.tick(delta)
	if mounted or _game.tuning_open:
		_cancel_wipe()
		_game.effects.gear.release()
		return
	if Input.is_action_just_pressed(&"reload") and tool == 1:
		reload_rifle()
	_wipe(delta, firing or aiming or reload_left > 0. or view.body.jam_progress > 0. or view.remote or binoculars_raised() or weapons.throw_left > 0. or fault.severity > 0)
	if firing or aiming or reload_left > 0.:
		_draw_left = 0.
	var ads := tool == 1 and reload_left <= 0.0 and fault.remaining <= 0. and aiming
	var moving := axis != Vector2.ZERO or Input.is_action_just_pressed(&"jump")
	bipod.prepare(self, delta, aiming, moving, aim_amount + delta / AIM_TRANSITION if ads else 0.)
	_update_aim(delta, ads, false)
	bipod.solve(self)
	if tool == 2 and (not firing or _await_fire_release):
		_game.effects.gear.release()
	if not firing:
		_await_fire_release = false
		weapon_audio.release_trigger()
	if not aiming:
		_await_stab_release = false
	if tool == KNIFE_SLOT:
		var cut := firing and not _await_fire_release
		var stab := aiming and not _await_stab_release
		if _shot_timer <= 0.0 and (cut or stab):
			weapons.strike(not cut)
	elif firing and not _await_fire_release:
		if tool == 1:
			# Consume even an early pull. Holding through a cycle or reload
			# must never queue the next SV-12 shot.
			if weapons.primary == Kind.SNIPER:
				_await_fire_release = true
			fire_rifle()
		elif tool == 2:
			repair_target(delta)
		elif tool in [3, 4]:
			weapons.throw_grenade()
			_await_fire_release = true
		elif tool == BINOCULAR_SLOT:
			_binocular_step = (_binocular_step + 1) % BINOCULAR_ZOOMS.size()
			_update_binocular_fov()
			_await_fire_release = true

func _combat_pressed(action: StringName, buttons: int) -> bool:
	# On macOS Control + left click may be reported as a right click in Input.
	if _native_mouse:
		var mask := AsterSettings.mouse_mask(action)
		if mask:
			return (buttons & mask) != 0
	return Input.is_action_pressed(action)

func suppress_held_fire() -> void:
	var buttons := DisplayServer.mouse_get_button_state() if _native_mouse else 0
	_await_fire_release = _combat_pressed(&"fire", buttons)
	_await_stab_release = _combat_pressed(&"aim", buttons)

func _update_stance(axis: Vector2, using_mouse: bool) -> void:
	if Input.is_action_just_pressed(&"prone") and not view.remote:
		if prone and _can_stand():
			_set_stance(false)
			bipod.release(true)
		elif not prone and is_on_floor() and _legs_clear(global_transform):
			_set_stance(false, true)
	var wants_crouch := Input.is_action_pressed(&"crouch") and not prone
	if wants_crouch and not crouching:
		_set_stance(true)
		movement_audio.stance(true)
	elif crouching and not wants_crouch and _can_stand():
		_set_stance(false)
		movement_audio.stance(false)
	sprinting = not prone and not effort.exhausted and Input.is_action_pressed(&"sprint") and axis.y < -0.15 and not crouching and tool != BINOCULAR_SLOT and aim_amount < 0.05 and not using_mouse

func _set_stance(crouched: bool, lying := false) -> void:
	prone = lying
	crouching = crouched
	_body_collision.shape = _prone_shape if prone else _crouch_shape if crouched else _stand_shape
	_body_collision.position.y = _capsule_center(PRONE_HEIGHT if prone else CROUCH_HEIGHT if crouched else STAND_HEIGHT)

func _swarm_clear(pose: Transform3D, shape: CapsuleShape3D, motion := Vector3.ZERO) -> bool:
	var trial: Node = _game.assault.battle_trial
	return trial == null or not trial.full_native or trial.pool.stance_clear(pose, shape.radius, shape.height, motion)

func _legs_clear(pose: Transform3D, motion := Vector3.ZERO) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _legs_shape
	query.transform = pose * Transform3D(Basis(Vector3.RIGHT, PI * .5), Vector3(0, .318, .78))
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	var space := get_world_3d().direct_space_state
	if not _swarm_clear(query.transform, _legs_shape, motion) or not space.intersect_shape(query, 1).is_empty():
		return false
	if motion.is_zero_approx():
		return true
	query.motion = motion
	var safe := space.cast_motion(query)
	return safe.is_empty() or safe[0] >= 1.

func _turn_clear(old: Transform3D, target: Transform3D) -> bool:
	var steps := maxi(1, ceili(old.basis.get_rotation_quaternion().angle_to(target.basis.get_rotation_quaternion()) / .12))
	for i in range(1, steps + 1):
		var pose := old.interpolate_with(target, float(i) / steps)
		if not _legs_clear(pose):
			return false
	return target.origin.is_equal_approx(old.origin) or not test_move(old, target.origin - old.origin)

func trigger_pad() -> Node3D:
	if tool != 1:
		return null
	return _carbine.pad if weapons.primary == Kind.RIFLE else weapon_view.pad

func _set_trigger(value: float) -> void:
	trigger_pull = value
	_carbine.pull(value if tool == 1 and weapons.primary == Kind.RIFLE else 0.)
	weapon_view.pull(value if tool == 1 and weapons.primary != Kind.RIFLE else 0.)

# Before the common skeleton, F1 used an enlarged render rig. Keep the
# original collision ray and spawn point independent of presentation scale.
func firing_transform() -> Transform3D:
	# Compose the original scene chain from its root, in the engine's order.
	# Applying the same matrices in reverse to a point can perturb a distant hit.
	# While the legs move the eye follows the receiver. Use the actual
	# muzzle continuously through touchdown and lift as well as on rest.
	if view.third or bipod._tracking or bipod._seat > 0.:
		return _weapon_slot.global_transform
	if _fire_depth < 1.:
		return eye.global_transform * _weapon_slot.transform.scaled(Vector3.ONE * _fire_depth)
	return eye.global_transform * _weapon_slot.transform

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		cancel_hand_action()

func cancel_hand_action() -> void:
	_cancel_wipe()
	_set_trigger(0.)

func _cancel_wipe() -> void:
	_gesture_left = 0.
	gesture_progress = 0.
	if _wipe_left > 0.:
		_wipe_left = 0.
		wipe_audio.cancel()
		weather.wipe_lens(0.)
		view.body.wipe_progress = 0.

func _wipe(delta: float, blocked: bool) -> void:
	if blocked:
		_cancel_wipe()
		return
	if _wipe_left == 0. and _gesture_left == 0.:
		if Input.is_action_just_pressed(&"wipe") or Input.is_action_just_pressed(&"wipe_alt"):
			_wipe_left = Config.WIPE_TIME
			wipe_audio.begin(weather)
		elif Input.is_action_just_pressed(&"gesture"):
			_gesture_left = GESTURE_SECONDS
	if _gesture_left > 0.:
		_gesture_left = maxf(0., _gesture_left - delta)
		gesture_progress = 1. - _gesture_left / GESTURE_SECONDS if _gesture_left > 0. else 0.
	if _wipe_left > 0.:
		_wipe_left = maxf(0., _wipe_left - delta)
		var progress := 1. - _wipe_left / Config.WIPE_TIME
		view.body.wipe_progress = progress if _wipe_left > 0. else 0.
		weather.wipe_lens(progress)
		if _wipe_left == 0.:
			wipe_audio.cancel()

func _capsule_center(height: float) -> float:
	return height * 0.5 + 0.016

func _can_stand() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _stand_shape if prone else _head_clearance
	var height := _capsule_center(STAND_HEIGHT) if prone else STAND_HEIGHT + 0.016 - _head_clearance.height * 0.5
	query.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * height)
	query.exclude = [get_rid()]
	query.collision_mask = collision_mask
	return _swarm_clear(query.transform, query.shape as CapsuleShape3D) and get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

func has_window() -> bool:
	return tool == 1 and weapons.primary == Kind.RIFLE and roundi(rifle_tuning.visual_rank(RiflePath.ACCURACY)) >= AsterCarbineModel.WINDOW_RANK

func window_mark_alpha() -> float:
	if aim_amount <= .92 or not has_window() or reload_left > 0.0 or _weapon_retract > 0.0:
		return 0.0
	# Camera shake, recoil and sprint recovery can still move a rim over the centre.
	if not _carbine.window_clear(eye, roundi(rifle_tuning.visual_rank(RiflePath.ACCURACY))):
		return 0.0
	return smoothstep(.92, 1.0, aim_amount)

func window_lower_edge() -> float:
	return _carbine.lower_edge(eye)

func scoped() -> bool:
	return weapons.primary == Kind.SNIPER and through_optic()

func through_optic() -> bool:
	return tool == 1 and not view.third and not mounted and not view.remote and zoom > .18

func resting_fov() -> float:
	return _balance.hip_fov if view.third else EYE_FOV


# Smaller lateral offsets keep the grips in frame in the 56-degree F1 camera.
# Adjust the held object before the hand IK and the wall sweep use it.
func _tool_hold(pose: Vector3) -> Vector3:
	if view.third:
		return pose
	match tool:
		2: return Vector3(.233,-.194,-.53)
		BINOCULAR_SLOT: return Vector3(0,-.187,-.397)
		KNIFE_SLOT: return Vector3(.295,-.214,-.525)
		3,4: return Vector3(.214,-.155,-.435)
	return pose


func _update_aim(delta: float, aiming: bool, advance_clock := true) -> void:
	if advance_clock:
		weapon_view.advance_fx(delta)
	_draw_left = maxf(0., _draw_left - delta)
	zoom = 0.
	if tool == 1:
		shot_age += delta
		var speed := 1. / AIM_TRANSITION
		if not view.third and aiming:
			if weapons.primary == Kind.SNIPER:
				speed = 3.4
			elif weapons.primary == Kind.LMG:
				speed = 4.6
		aim_amount = move_toward(aim_amount,1. if aiming else 0.,delta*speed)
		_primary_pose(delta)
		return
	var draw := smoothstep(.0, .24, _draw_left)
	if tool == BINOCULAR_SLOT:
		if _binocular_step == 0:
			eye.fov = resting_fov()
			var hold := _tool_hold(BINOCULAR_POSITION)
			var overlap := 1.0 - _tool_clear_fraction(hold + Vector3.FORWARD * .14)
			_weapon_retract = maxf(overlap, move_toward(_weapon_retract, 0.0, delta * 5.5))
			_weapon_slot.position = hold + Vector3(0, -.10, .22) * _weapon_retract
			_weapon_slot.position.y += sin(_walk_phase) * .007 - draw*.245
		return
	aim_amount = move_toward(aim_amount, 1.0 if aiming else 0.0, delta / AIM_TRANSITION)
	var blend := smoothstep(0.0, 1.0, bipod.sight(aim_amount))
	var sway := lerpf(1.0, 0.07, blend)
	var hip_position := HIP_POSITION if tool == 1 else REPAIR_POSITION
	var custom := weapons.item(tool) > Kind.RIFLE
	var pose := weapon_view.hip.lerp(weapon_view.ads, blend) if custom else hip_position.lerp(AIM_POSITION, blend)
	if bipod.active:
		sway = 0.
	pose = _tool_hold(pose)
	pose.y += _recoil * .22 * sway
	pose.y += .017 * effort.breath * sin(effort.phase) * sway
	pose.z += _recoil * lerpf(1.0, 0.52, blend)
	var rotation := Vector3(_recoil * .41, 0, _recoil * .12)
	if draw > 0.:
		pose += Vector3(.06, -.275, .08) * draw
		rotation += Vector3(-.26, -.05, -.32) * draw
	var handling := view.handling(blend,draw,0.)
	_place_tool(pose+handling.origin,rotation+handling.basis.get_euler(),delta)
	if custom:
		weapon_view.animate(delta,blend,1.,false)
	eye.fov = resting_fov()


func _primary_pose(delta: float) -> void:
	var sight := bipod.sight(aim_amount)
	var blend := smoothstep(0., 1., sight)
	var kind := weapons.primary
	if kind==Kind.SNIPER and not view.third:
		blend = smoothstep(0.,.67,sight)
	var hip := HIP_POSITION if kind == Kind.RIFLE else weapon_view.hip
	var ads := AIM_POSITION if kind == Kind.RIFLE else weapon_view.ads
	var pose := hip.lerp(ads,blend)
	var rotation := Vector3.ZERO
	zoom = 0.
	eye.near = lerpf(.025,.146,bipod._seat)
	eye.fov = lerpf(resting_fov(),48.,blend)
	if not view.third:
		if kind==Kind.SNIPER:
			zoom = smoothstep(.47,1.,minf(sight,aim_amount))
			var lens := rad_to_deg(2.*atan(tan(deg_to_rad(EYE_FOV*.5))/Catalog.SNIPER_POWER))
			eye.fov = lerpf(lerpf(EYE_FOV,37.,blend),lens,zoom)
		elif kind==Kind.LAUNCHER:
			var field := rad_to_deg(2.*atan(tan(deg_to_rad(EYE_FOV*.5))/Catalog.LAUNCHER_POWER))
			eye.fov = lerpf(EYE_FOV,field,blend)
		elif kind==Kind.RIFLE:
			zoom = smoothstep(.55,1.,minf(sight,aim_amount))
		elif kind==Kind.LMG:
			zoom = smoothstep(.54,1.,minf(sight,aim_amount))
			var lens := rad_to_deg(2.*atan(tan(deg_to_rad(EYE_FOV*.5))/Catalog.LMG_POWER))
			eye.fov = lerpf(eye.fov,lens,zoom)
		var ready := (1.-blend)*(1.-bipod._blend)
		pose += (view.REST[kind] - hip) * ready
		rotation += view.CANT[kind] * ready
		pose.z += view.RELIEF[kind]*blend*(1.-bipod._blend)
	elif kind == Kind.LAUNCHER:
		pose += Vector3(.117+.255*blend,.014-.022*blend,-.148+.09*blend)
	if kind==Kind.LMG:
		pose += Vector3(-.263,.043,-.055)*bipod._seat*(1.-blend)
	var jam := Vector3.ZERO
	if tool == 1 and view.body.jam_progress > 0.:
		jam = view.jam_motion()
		pose += Vector3(-.08, .045, -.06)*jam.x + Vector3(.02*jam.z, 0, .061*jam.y)
		rotation += Vector3(.19*jam.y, .26*jam.x, .51*jam.x + .21*jam.z)
		if view.body.jam_severity == 3 and view.body.prone_amount < .1 and not crouching:
			var brace := smoothstep(.34, .52, view.body.jam_progress) * (1. - smoothstep(.65, .82, view.body.jam_progress))
			pose.y -= .387 * brace
			rotation.x -= .57 * brace
	var sampled := motion.sample(self,delta,blend)
	var weight := 1.-bipod._blend
	if view.body.wipe_progress > 0. or gesture_progress > 0.:
		var low := maxf(view.body.wipe_progress,gesture_progress)
		pose.y -= .16*smoothstep(.02,.23,low)*(1.-smoothstep(.72,.99,low))
	if view.third and kind != Kind.LAUNCHER:
		# The world stock is behind the first-person mount. Keep the rear
		# grip ahead of the chest as the sprint leans the whole rig forward.
		var run := view.body._sprint
		var forward := -RIFLE_RUN_LEAD if kind == Kind.RIFLE else -WORLD_RUN_LEAD
		pose += Vector3(.085,-.14,forward)*(run+JOG_BLEND*view._jog*(1.-run))*(1.-blend)
		if kind == Kind.RIFLE:
			# The external gun pivots below the eye, at the shoulder.
			# Compensate for the travel of the stock as the ribs pitch.
			var pitch := eye.rotation.x
			var shift := Vector3(0.,-(.13 if pitch>0. else .26)*(1.-cos(pitch)),.31*sin(pitch))
			var planted := smoothstep(.0,.68,view.body.prone_amount)
			pose += view.carry.basis.inverse() * (eye.basis.inverse()*shift) * (1.-planted)
	var base := Transform3D(Basis.from_euler(rotation+bipod.tilt),pose+bipod.offset)
	if motion.loading:
		var t := 1.-reload_left/_reload_duration
		var envelope := smoothstep(0.,.135,t)*smoothstep(0.,.145,1.-t)
		var offset: Vector3 = motion.PRESENT[kind]
		if view.third:
			offset *= Vector3(.45,.32,.6)
		base.origin += offset*envelope*weight
		if not view.third and (kind == Kind.SNIPER or kind == Kind.SHOTGUN):
			# The longer stocks need clearance to the right of the eye.
			var turn := Basis(Vector3.UP,(.33 if kind == Kind.SNIPER else .15)*envelope*weight)
			base.basis = turn*base.basis
	_weapon_slot.transform = base * Transform3D.IDENTITY.interpolate_with(sampled,weight)
	if kind==Kind.LAUNCHER and not view.third:
		if not motion.loading:
			var post := _weapon_slot.transform*weapon_view.post
			var align := smoothstep(.6,1.,blend)*smoothstep(0.,motion.shot_time,shot_age)
			_weapon_slot.position -= Vector3(post.x,post.y,0)*align
		# Let the empty tube settle below the flight path after launch.
		var dip := smoothstep(0.,.078,shot_age)*(1.-smoothstep(.27,.79,shot_age))
		var settle := Basis(Vector3.RIGHT,-.096*dip*blend)
		_weapon_slot.transform = Transform3D(settle,Vector3.ZERO)*_weapon_slot.transform
	if kind==Kind.LMG and motion.loading and not view.third:
		var frame: float = motion._time/motion._clip.step
		var stage := frame if magazine else frame-25.
		var show := smoothstep(82.,109.,stage)*(1.-smoothstep(198.,221.,stage))*weight
		var pivot := weapon_view._model.transform * Vector3(-.15,.053,0)
		var point := _weapon_slot.transform * pivot
		var offset := Vector3(-.122,-.056,.122)
		var turn := Basis(Vector3.RIGHT,-.285*show)*Basis(Vector3.UP,-.25*show)*Basis(Vector3.BACK,.08*show)
		_weapon_slot.basis = turn*_weapon_slot.basis
		_weapon_slot.position = point+offset*show-_weapon_slot.basis*pivot
	motion.transfer.apply(self)
	if kind == Kind.RIFLE:
		_rifle_visual.position.y = _carbine.optic_lift(SIGHT_HEIGHT)*blend
		_rifle_magazine.transform = motion.magazine
		_rifle_magazine.position += MAGAZINE_SEAT
		_bolt.position.z = BOLT_SEAT.z + motion.action.x*.092
		_support_hand.transform = Transform3D(Basis(Vector3.RIGHT,.40),SUPPORT_GRIP)
		bipod.guide(_support_hand)
		if jam.x > 0.:
			_support_hand.position = _support_hand.position.lerp(BOLT_SEAT + Vector3(-.08,0.,jam.y*.022),jam.x)
			_support_hand.rotation.z += .83 * jam.x
			_bolt.position.z = BOLT_SEAT.z + jam.y*.022
	else:
		if weapon_view.visible and scoped():
			_game.effects.clear_operator_gas()
		weapon_view.visible = not scoped()
		var previous_age := weapon_view._age
		weapon_view.animate(delta, blend, 1.-reload_left/_reload_duration, false, bipod, magazine > 0, jam, motion)
		weapon_audio.cycle(Catalog.IDS[weapons.primary], previous_age, weapon_view._age)
		var permitted := _fire_fx_visible and alive and weapon_view.visible
		if permitted and weapon_view.salvo != null and weapon_view.salvo.visible:
			permitted = AsterArt.ray(get_world_3d(), eye.global_position, weapon_view._flash.global_position, WEAPON_COVER).is_empty()
		weapon_view.set_fire_fx_visible(permitted, _game.daylight.sky_brightness)

	_guard_primary_pose()

# Reserve the longer of the standing and aiming holds, even while the
# weapon swings on a running step. Slide on the contact plane, so looking
# at a wall never locks movement along it or away from it.
func _guard_weapon_step(delta: float) -> void:
	var step := AsterArt.horizontal(velocity) * delta
	if step.is_zero_approx() or tool != 1 or view.remote:
		return
	var kind := weapons.primary
	var tip := _primary_tip() + TOOL_TIP_MARGIN
	var rest := HIP_POSITION if kind == Kind.RIFLE else weapon_view.hip
	var ads := AIM_POSITION if kind == Kind.RIFLE else weapon_view.ads
	if not view.third:
		rest = view.REST[kind]
		ads.z += view.RELIEF[kind]
	elif kind == Kind.LAUNCHER:
		rest += Vector3(.117,.014,-.148)
		ads += Vector3(.372,-.008,-.058)
	else:
		var lead := RIFLE_RUN_LEAD if kind == Kind.RIFLE else WORLD_RUN_LEAD
		rest.z -= lead * (1. if sprinting else JOG_BLEND) * (1.-aim_amount)
	var reach := minf(ads.z, rest.z) + tip.z
	# Both camera mounts share a physical scale. Leave room for the
	# envelope, including the sideways offset of a hip hold.
	var end := view.carry.transform * Vector3((rest.x+ads.x)*.5+tip.x, (ads.y+rest.y)*.5+tip.y, reach-.095)
	var sweep := eye.global_basis * end
	var origin := eye.global_position + step
	_weapon_sweep.transform = Transform3D(Basis.IDENTITY, origin)
	_weapon_sweep.motion = sweep
	var space := get_world_3d().direct_space_state
	var fractions := space.cast_motion(_weapon_sweep)
	if fractions.is_empty() or fractions[0] >= 1.:
		return
	_weapon_sweep.motion = Vector3.ZERO
	_weapon_sweep.transform.origin = origin + sweep * fractions[1] + sweep.normalized() * .004
	var contact := space.get_rest_info(_weapon_sweep)
	if contact.is_empty():
		return
	var normal: Vector3 = contact.normal
	if absf(normal.y) > .67:
		return
	var wall := AsterArt.horizontal(normal).normalized()
	var inward := -step.dot(wall)
	if inward > 0.:
		var depth := maxf(0., -sweep.dot(wall) * (1.-fractions[0]))
		velocity += wall * (minf(inward, depth+.001) / delta)


func _primary_tip() -> Vector3:
	if weapons.primary == Kind.RIFLE:
		return _rifle.transform * _rifle_visual.transform * _carbine.muzzle_offset.transform * MUZZLE
	return weapon_view.muzzle()


# A turn, a moving door or a tool change can place a stationary operator
# inside the clearance distance. Only the depth of the F1 projection needs
# adjustment. Keep the screen position of the authored grips and sights.
func _guard_primary_pose() -> void:
	_weapon_retract = 0.
	_fire_depth = 1.
	_display_depth = 1.
	if bipod._tracking or bipod._seat > 0.:
		return
	var tip := _primary_tip() + TOOL_TIP_MARGIN
	var pose := _weapon_slot.transform
	var end := pose * tip
	var safe := _tool_clear_fraction(end)
	if safe >= 1.:
		return
	if not view.third:
		_fire_depth = safe
		var display := clampf(safe / view.EYE_GRIP.basis.x.x, .04, 1.)
		if display < 1.:
			_weapon_slot.transform = pose.scaled(Vector3.ONE * display)
			_display_depth = display
			_fire_depth /= display
			eye.near *= display
		return
	# External view keeps the weapon at full size. Turn the muzzle down
	# beside the obstacle or up off the ground in the prone position.
	# Pivot at the stock below the eye, so the wrist stays forward of
	# the armour as the muzzle passes beside the chest.
	var pivot := Vector3(0.,-.235,-.055)
	var down := 1. if prone or eye.rotation.x < -.45 else -1.
	var best := safe
	var candidate := pose
	for sign_y: float in [down, -down]:
		var limit := sign_y * 1.55 - eye.rotation.x
		var turn := Basis(Vector3.RIGHT, limit)
		var room := _tool_clear_fraction(pivot + turn * (end-pivot))
		if room > best:
			best = room
			candidate = Transform3D(turn, pivot - turn*pivot) * pose
		if room < 1.:
			continue
		var low := 0.
		for i in 6:
			var middle := (limit + low) * .5
			if _tool_clear_fraction(pivot + Basis(Vector3.RIGHT,middle) * (end-pivot)) < 1.:
				low = middle
			else:
				limit = middle
		turn = Basis(Vector3.RIGHT,limit)
		_weapon_slot.transform = Transform3D(turn,pivot-turn*pivot) * pose
		return
	# Boxed in on both sides, slide along the remaining clear segment.
	var carry := view.carry.transform
	candidate.origin -= carry.basis.inverse() * (carry * (candidate * tip)) * (1.-best)
	_weapon_slot.transform = candidate

func _place_tool(pose: Vector3, rotation: Vector3, delta: float) -> void:
	var tip := REPAIR_TIP + TOOL_TIP_MARGIN
	if tool == KNIFE_SLOT:
		tip = weapon_view.blade_pose(delta) * weapon_view.tip + TOOL_TIP_MARGIN
	elif weapons.item(tool) > Kind.RIFLE:
		tip = weapon_view.tip + TOOL_TIP_MARGIN
	var nominal_tip := pose + Basis.from_euler(rotation) * tip
	var overlap := 1.0 - _tool_clear_fraction(nominal_tip)
	# Tuck the weapon immediately on contact and ease it back when there is room.
	_weapon_retract = maxf(overlap, move_toward(_weapon_retract, 0.0, delta * 5.5))
	if _weapon_retract > 0.0:
		pose += Vector3(.065, -.23, .90) * _weapon_retract
		rotation.x -= .35 * _weapon_retract
		var adjusted_tip := pose + Basis.from_euler(rotation) * tip
		var safe := _tool_clear_fraction(adjusted_tip)
		if safe < 1.0:
			pose -= adjusted_tip * (1.0 - safe)
	_weapon_slot.position = pose
	_weapon_slot.rotation = rotation

func _tool_clear_fraction(local_tip: Vector3) -> float:
	_weapon_sweep.transform = Transform3D(Basis.IDENTITY, eye.global_position)
	# F1 sweeps the virtual muzzle first. The projection only needs
	# shortening when the physical model would also touch the wall.
	var end := view.carry.transform * local_tip if view.third or bipod.active else local_tip
	_weapon_sweep.motion = eye.global_basis * end
	var fractions := get_world_3d().direct_space_state.cast_motion(_weapon_sweep)
	return fractions[0] if not fractions.is_empty() else 1.0

func _reload_tilt(progress: float) -> float:
	return smoothstep(0.0, 0.21, progress) * (1.0 - smoothstep(0.73, 1.0, progress))

func _pose_reload(progress: float) -> float:
	view.carbine_reload(progress)
	return _reload_tilt(progress)

func _update_bolt() -> void:
	var age := BOLT_CYCLE - _bolt_left
	var stroke := smoothstep(0.0, .013, age) * (1.0 - smoothstep(.024, BOLT_CYCLE, age))
	if reload_left > 0.0:
		var progress := 1.0 - reload_left / _reload_duration
		if magazine == 0:
			stroke = maxf(stroke, smoothstep(.80, .86, progress) * (1.0 - smoothstep(.87, .94, progress)))
	_bolt.position.z = BOLT_SEAT.z + stroke * .022

func _advance_recoil(delta: float) -> void:
	if _view_kick == 0.0 and _recoil == 0.0:
		return
	var weapon := move_toward(_recoil, 0.0, delta * 0.64)
	var pitch := move_toward(_view_kick, 0.0, delta * 0.24)
	if aim_amount > 0.0:
		# The sights settle after the gun. Offset exponentials reach zero in
		# finite time, leaving a controlled climb between automatic shots.
		var blend := smoothstep(0.0, 1.0, aim_amount)
		var stock := (_recoil + .012) * exp(-Catalog.ADS_WEAPON_RETURN * delta) - .012
		weapon = lerpf(weapon, maxf(0.0, stock), blend)
		pitch = lerpf(pitch, Catalog.sight_return(_view_kick, delta), blend)
	_recoil = weapon
	_set_view_kick(pitch)

func _set_view_kick(value: float) -> void:
	var resting_pitch := clampf(eye.rotation.x - _view_kick, -1.51, 1.51)
	_view_kick = clampf(value, 0.0, 1.51 - resting_pitch)
	eye.rotation.x = resting_pitch + _view_kick

func barrage_jolt(strength: float) -> void:
	_jolt = maxf(_jolt, strength * 0.18 * AsterSettings.barrage_shake)
	_jolt_phase = 0.0

func clear_aim() -> void:
	zoom = 0.
	eye.near = .055
	motion.transfer.reset()
	eye.position.x = 0.
	eye.position.z = 0.
	view.carry.show()
	shot_age = INF
	_draw_left = 0.
	bipod.reset()
	if not view.third:
		view.carry.position = Vector3.ZERO
	_set_view_kick(0.0)
	_jolt = 0.0
	eye.h_offset = 0.0
	eye.v_offset = 0.0
	_recoil = 0.0
	sprinting = false
	_sprint_blend = 0.0
	aim_amount = 0.0
	_weapon_retract = 0.0
	_fire_depth = 1.
	_display_depth = 1.
	_weapon_slot.scale = Vector3.ONE
	eye.fov = resting_fov()
	_weapon_slot.position = HIP_POSITION if tool == 1 else REPAIR_POSITION
	if weapons.item(tool) > Kind.RIFLE:
		_weapon_slot.position = weapon_view.hip
		weapon_view.show()
	if tool == BINOCULAR_SLOT:
		_weapon_slot.position = BINOCULAR_POSITION
		_update_binocular_fov()
	_weapon_slot.position = _tool_hold(_weapon_slot.position)
	_weapon_slot.rotation = Vector3.ZERO
	_rifle_visual.position.y = 0.0
	_pose_reload(1.0)
	if tool == 1 and not view.third:
		_weapon_slot.position = view.REST[weapons.primary]
		_weapon_slot.rotation = view.CANT[weapons.primary]

func _build_binoculars() -> void:
	_binoculars = Node3D.new()
	_binoculars.rotation.x = -.30
	_weapon_slot.add_child(_binoculars)
	AsterModels.attach(_binoculars, &"binoculars", Vector3.ZERO, Vector3.ONE, false).layers = AsterModels.VIEWMODEL_LAYER

func binoculars_raised() -> bool:
	return tool == BINOCULAR_SLOT and _binocular_step != 0

func binocular_magnification() -> int:
	return BINOCULAR_ZOOMS[_binocular_step]

func _update_binocular_fov() -> void:
	_binoculars.visible = not binoculars_raised()
	if _binoculars.visible:
		eye.fov = resting_fov()
		return
	eye.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(resting_fov() * 0.5)) / binocular_magnification()))

func set_tool(slot: int, exchange := false) -> void:
	if mounted or view.remote or weapons.throw_left > 0.0 or slot < 1 or slot > KNIFE_SLOT:
		return
	if slot in [3, 4] and weapons.grenades[slot - 3] <= 0:
		_game.notify("%s · Купите гранату у стойки на складе" % Catalog.NAMES[weapons.item(slot)])
		return
	if slot != tool or exchange:
		motion.equip(weapons.primary)
		for mechanism: Fault in feed_faults:
			mechanism.cancel()
		_game.effects.gear.release()
		reload_left = 0.0
		weapon_audio.cancel_reload()
		if tool >= 3 or slot >= 3 or exchange or (slot == 1 and weapons.primary == Kind.SNIPER):
			suppress_held_fire()
		if slot == BINOCULAR_SLOT:
			if _binoculars == null:
				_build_binoculars()
			_binocular_step = 0
		elif _binoculars != null:
			_binoculars.hide()
		tool = slot
		var id := weapons.item(slot)
		weapon_view.equip(weapons.view_item(slot), weapons.tunings[id] if id > Kind.RIFLE else null)
		_set_trigger(0.)
		_firing_visual = 0.0
		set_fire_fx_visible(_fire_fx_visible)
		clear_aim()
		_draw_left = motion.draw_time if tool == 1 else .24
		view.body.jam_progress = 0.
		_cancel_wipe()
		view.body.wipe_progress = 0.
	_rifle.visible = slot == 1 and weapons.primary == Kind.RIFLE
	_repair_tool.visible = slot == 2

func reserve_capacity() -> int:
	return roundi(weapons.active().stat(RiflePath.RESERVE))

# Start once on the final round or on a real depot handoff. The normal
# reload owns the clock, the animation and the debit at seating.
func _reload_empty() -> void:
	if magazine == 0 and reserve > 0 and tool == 1 and alive and not mounted and not view.remote:
		reload_rifle()

func reload_rifle() -> void:
	if fault.severity:
		if tool == 1 and not mounted and alive:
			if fault.severity == 3:
				bipod.release(true)
			fault.begin()
		return
	var capacity := magazine_capacity()
	if reload_left <= 0.0 and magazine < capacity and reserve > 0:
		if not bipod.active or (weapons.primary != Kind.LMG and not (prone and _combat_pressed(&"aim", DisplayServer.mouse_get_button_state() if _native_mouse else 0))):
			bipod.release(true)
		_reload_capacity = capacity
		_reload_duration = Catalog.reload_duration(weapons.primary, _balance, magazine > 0)
		reload_left = _reload_duration
		motion.reload_time(magazine==0)
		if weapons.has_ammo_upgrade(weapons.primary):
			weapon_view.mark_load(weapons.primary, _rifle_magazine)
		weapon_audio.release_trigger()

func _advance_reload(delta: float) -> void:
	var previous := 1.0 - reload_left / _reload_duration
	reload_left = Catalog.reload_remaining(reload_left, delta)
	weapon_audio.reload_progress(previous, 1.0 - reload_left / _reload_duration, Catalog.IDS[weapons.primary], magazine > 0, _reload_duration)
	if reload_left == 0.0:
		var amount := mini(_reload_capacity - magazine, reserve)
		magazine += amount
		reserve -= amount

func fire_rifle() -> void:
	if mounted or view.remote or _shot_timer > 0.0 or reload_left > 0.0:
		return
	if magazine == 0:
		if reserve > 0:
			_reload_empty()
		elif not weapon_audio._dry_trigger:
			_shot_timer = 0.3
			_set_trigger(1.)
			weapon_audio.empty()
		return
	if not fault.attempt(_game.daylight.storm_strength, Fault.PERSONAL[weapons.primary]):
		if fault.severity == 3 and weapons.primary == Kind.LMG:
			bipod.release(true)
		_set_trigger(0.)
		weapon_audio.release_trigger()
		return
	_cancel_wipe()
	_set_trigger(1.)
	magazine -= 1
	_draw_left = 0.
	shot_age = 0.
	if weapons.primary == Kind.RIFLE:
		_fire_carbine()
	else:
		weapons.fire()
	# Resolve bracing on the firing tick, before any reload transition.
	var braced := bipod.active
	_reload_empty()
	var kick_scale: float = Catalog.KICK[weapons.primary] * (1.0 - weapons.active().stat(RiflePath.RECOIL))
	if braced:
		# The stock still compresses against the shoulder. Keep the eye on target.
		if weapons.primary == Kind.LMG:
			_recoil = .036 * kick_scale
			bipod.impulse()
		return
	_recoil = minf(_recoil + .068 * kick_scale, .14 * kick_scale)
	_set_view_kick(Catalog.sight_rise(_view_kick, kick_scale, aim_amount))

func _fire_carbine() -> void:
	_barrel.fired()
	_carbine.update_heat(_visual_heat(), _fire_fx_visible)
	weapon_audio.shot(&"rifle")
	_bolt_left = BOLT_CYCLE
	_shot_timer += 1.0 / rifle_tuning.stat(AsterRifleTuning.Path.RATE)
	var from := eye.global_position
	var origin := firing_transform() * _rifle.transform * _rifle_visual.transform * _carbine.muzzle_offset.transform * MUZZLE
	var obstruction := AsterArt.ray(get_world_3d(), from, origin, WEAPON_COVER)
	var muzzle_clear := obstruction.is_empty()
	# Preserve the legacy random draw before spread even when the visible lip is blocked.
	if muzzle_clear:
		_flash_size = (Vector3.ONE if aim_amount > .5 else HIP_FLASH_SIZE) * randf_range(.86, 1.14)
	var lip_clear := muzzle_clear and _muzzle_visible()
	if lip_clear and _fire_fx_visible:
		var aimed := aim_amount > .5
		_flash_duration = .032 if aimed else .052
		_flash_energy = 1.8 if aimed else 3.6
		_firing_visual = _flash_duration
		_gun_flash.mesh = Burst.select(_barrel.variant, false, aimed)
		_gun_flash.scale = _flash_size
		_flash_light.light_energy = _flash_energy
		_gun_flash.show()
		_flash_light.show()
		_game.effects.rifle_gas(_barrel, _gun_flash.global_position, -_rifle_visual.global_basis.z, aimed)
	else:
		_firing_visual = 0.0
		_gun_flash.hide()
		_flash_light.hide()
	var spread := Catalog.spread_cone(Kind.RIFLE, rifle_tuning, aim_amount)
	var disk := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * spread
	var view_direction := (-eye.global_basis.z + eye.global_basis.x * disk.x + eye.global_basis.y * disk.y).normalized()
	var reach := rifle_tuning.stat(RiflePath.RANGE)
	var end := from + view_direction * reach
	var hit := AsterBallistics.trace(get_world_3d(), from, end, WEAPON_COVER | AsterArt.ENEMY)
	if not hit.is_empty():
		end = hit.position
	var direction := (end - origin).normalized()
	if not muzzle_clear:
		# Keep the shot on the player's side of the obstruction. The offset
		# camera never supplies a launch position, even during retraction.
		direction = from.direction_to(origin)
		origin = obstruction.position - direction * .016
	elif from.distance_squared_to(end) <= from.distance_squared_to(origin):
		origin = from
		direction = view_direction
	var port := _carbine.ejection_port()
	var lip := _gun_flash.global_position if origin != from and lip_clear else Vector3.INF
	_game.fire_round(origin, direction, reach, rifle_tuning.stat(RiflePath.DAMAGE), false, port,
		_rifle.global_basis.x.normalized(), AsterTurretTuning.Type.THRESHER, self, lip, null, null, Vector3.ZERO, &"rifle")

func gear_visible() -> bool:
	return _fire_fx_visible and alive and not _game.lost and _game.effects.is_visible_in_tree()

func repair_tip() -> Vector3:
	if tool == 2 and gear_visible() and not _game.tuning_open and _repair_tool.is_visible_in_tree():
		return _repair_tool.to_global(REPAIR_TIP)
	return Vector3.INF

func repair_target(delta: float) -> void:
	interaction.refresh()
	var target := interaction.aimed as Node3D
	if not is_instance_valid(target):
		_game.effects.gear.release()
		return
	var work := repair_tuning.stat(RepairPath.RATE) * delta
	var contact := interaction.aimed_point
	var beams: Array[Vector3] = []
	var radius := repair_tuning.stat(RepairPath.AREA)
	var area_target: Node3D
	if radius > 0.0:
		area_target = _game.engineering.work_nearby(target, contact, eye.global_position, repair_tuning.stat(RepairPath.RANGE), radius, work, beams)
	var job: Node3D = target.turret if target is AsterTurretSite and is_instance_valid(target.turret) else target
	var jam: Fault
	if job is AsterTurretSite and job.dreadnought:
		jam = job.dreadnought.fault
	elif job is AsterTurret and not job.rebuilding:
		jam = job.fault
	var clearing := jam != null and jam.severity != 0
	var primary_worked: bool = _game.engineering.work(target, work, true)
	if primary_worked:
		beams.insert(0, contact)
		if clearing:
			_game.hud.show_work(1. if not jam.severity else jam.work / Fault.SERVICE, false, true)
		elif not job is AsterTurretSite:
			_game.hud.show_work(job.hp / job.max_hp, false)
	elif area_target != null:
		_game.hud.show_work(area_target.hp / area_target.max_hp, true)
	if beams.is_empty():
		_game.effects.gear.release()
	elif _repair_effect_left <= 0.0:
		_repair_effect_left = 0.13
		_game.repair_beams(repair_tip(), PackedVector3Array(beams), primary_worked)
	elif _game.effects.gear.repairing():
		_game.effects.gear.track(PackedVector3Array(beams), primary_worked)

func reticle_gap() -> float:
	if tool != 1:
		return 9.0
	var motion := clampf(AsterArt.horizontal(velocity).length() / move_speed(), 0.0, 1.0)
	var settled := 10.5 if crouching else 13.0
	settled *= 1.0 - 0.34 * weapons.active().stat(RiflePath.ACCURACY)
	return settled + 7.0 * motion + 5.0 * _sprint_blend + 75.0 * _recoil

func damage(amount: float, penetration := 0.0, show_flash := true) -> void:
	if not alive or _game.lost or amount <= 0.0:
		return
	var armor := _balance.player_armor
	var received := AsterDamage.after_armor(amount, armor, penetration)
	hp = maxf(0.0, hp - received)
	if show_flash:
		damage_flash = maxf(damage_flash, lerpf(0.64, 1.0, clampf(received / 30.0, 0.0, 1.0)))
	if hp <= 0.0:
		alive = false
		fault.cancel()
		_cancel_wipe()
		weather.reset()
		if mounted:
			mounted.leave()
		view.reset()
		set_fire_fx_visible(_fire_fx_visible)
		weapons.throw_left = 0.0
		movement_audio.reset()
		weapon_audio.stop_all()
		clear_aim()
		interaction.cancel()
		reload_left = 0.0
		remove_from_group(&"wall_occupants")
		set_deferred(&"collision_layer", 0)
		_weapon_slot.hide()
		flashlight.hide()
		thermal_enabled = false
		_game.player_died()

func respawn(spawn: Vector3, initial := false) -> void:
	motion.equip(weapons.primary)
	if mounted:
		mounted.leave()
	weather.reset()
	_cancel_wipe()
	_set_trigger(0.)
	weather.reset_lens()
	effort.reset()
	_wipe_left = 0.
	view.reset()
	gait = &"idle"
	_sprint_blend = 0.
	_rider.reset()
	movement_audio.reset()
	weapon_audio.stop_all()
	_set_stance(false)
	eye.position.y = STAND_EYE
	global_position = spawn
	velocity = Vector3.ZERO
	rotation.y = 0.0
	eye.rotation.x = 0.0
	_view_kick = 0.0
	hp = max_hp
	interaction.cancel()
	if initial:
		magazine = magazine_capacity()
		reserve = reserve_capacity()
	else:
		magazine = _game.warehouse.take(weapons.ammo_kind(), magazine_capacity())
		reserve = _game.warehouse.take(weapons.ammo_kind(), reserve_capacity())
	alive = true
	reload_left = 0.0
	_shot_timer = 0.0
	_recoil = 0.0
	_firing_visual = 0.0
	_barrel.reset()
	_repair_effect_left = 0.0
	_game.effects.gear.reset()
	weapon_view.reset_fx()
	set_fire_fx_visible(_fire_fx_visible)
	_bolt_left = 0.0
	_update_bolt()
	clear_aim()
	damage_flash = 0.0
	hit_flash = 0.0
	_weapon_slot.show()
	if not initial:
		_carbine.sync(rifle_tuning)
	set_tool(1)
	_draw_left = 0.
	set_deferred(&"collision_layer", AsterArt.PLAYER)
	if not is_in_group(&"wall_occupants"):
		add_to_group(&"wall_occupants")
