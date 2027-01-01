extends AsterOutpost

const TerminalPage = AsterTuningPanel.Page

const SPAWN := Vector3(0, 7.08, 0.196)
const ROCKET_LAUNCH_GAP := 0.27

var player := AsterPlayer.new()
var garrison: Node3D
var assault := AsterAssault.new()
var effects := AsterEffects.new()
# Scripted shots without a mount have no heat, ejection history or gas to inherit.
var _stinger_flash := AsterEffects.Salvo.new(true, AsterEffects.Burst)
var _dragonfly_flash := AsterEffects.Salvo.new(false, AsterEffects.Burst)
var bug_fx := AsterBugFX.new()
var ballistics := AsterBallistics.new()
var turret_audio := AsterTurretAudio.new()
var acoustics := AsterAcoustics.new()
var impact_audio := AsterImpactAudio.new()
var bug_movement_audio := AsterBugMovementAudio.new()
var machine_audio := AsterMachineAudio.new()
var environment_audio := AsterEnvironmentAudio.new()
var dust := AsterBattleDust.new()
var exposure := preload("res://scripts/surface_exposure.gd").new()
var barrage := AsterDreadnoughtBattery.new()
var orbital := AsterOrbitalStrike.new()
var support := preload("res://scripts/field_support.gd").new()
var recon := preload("res://scripts/recon.gd").new()
var recovery_left := 0.0
var cargo_drops := AsterCargoDrops.new()
var engineering := AsterEngineering.new()
var ammo_fleet := AsterAmmoFleet.new()
var hud: AsterHUD
var film: ColorRect
var points: int
var combat_points := 0
var _reward_remainder := 0
var last_kill_income := 0
var _tunings: Array[AsterTuning] = []
var kills := 0
var _table_left := 0.0
var tuning_open := false
var terminal_page := TerminalPage.ARMORY
var _auto_supply_left := 0.0
var _auto_fleet_left := 0.0
var fleet_tuning: AsterFleetTuning
var threat := AsterThreat.new()
var respawn_left := 0.0
var lost := false
var paused := false
var loss_reason := ""
var automated := false
var _rocket_launch_wait := 0.0
var _target_scan := AsterTurret.TargetScan.new()
var _previous_occlusion := false
var _handles_close := false

func _ready() -> void:
	automated = OS.get_cmdline_user_args().has("--automated")
	points = balance.respawn_points
	AsterSettings.configure_input()
	AsterFaunaModels.request(AsterBug.Kind.GROUND)
	AsterFaunaModels.request(AsterBug.Kind.FLYER)
	var quill := AsterModels.request_quill()
	AsterTurretMeshes.request_frames()
	for mount: Dictionary in DEFENSE_POSITIONS.data:
		var kind := int(mount.tier) - 1
		if balance.starts_installed(mount, 0):
			AsterTurretMeshes.request_service(kind)
	_build_map()
	# Overlap the two opening families with the remaining match setup.
	var opening_surfaces := AsterBug.OpeningSurfaces.new()
	_previous_occlusion = get_viewport().use_occlusion_culling
	if DisplayServer.get_name() != "headless":
		var occluder := OccluderInstance3D.new()
		occluder.occluder = preload("res://assets/art/models/red_canyon/fortress_occlusion.res")
		$RedCanyonFortress.add_child(occluder)
		get_viewport().use_occlusion_culling = true
	core.destroyed.connect(func(_structure: AsterStructure) -> void: defeat("Ворота бункера уничтожены"))
	barrage.setup(self, dreadnoughts)
	add_child(orbital)
	orbital.game = self
	add_child(support)
	support.game = self
	effects.daylight = daylight
	add_child(effects)
	add_child(bug_fx)
	add_child(ballistics)
	ballistics.setup(self)
	add_child(turret_audio)
	add_child(dust)
	dust.setup(daylight, get_node("RedCanyon/Ground"))
	add_child(engineering)
	engineering.setup(self)
	add_child(ammo_fleet)
	ammo_fleet.setup(self)
	add_child(cargo_drops)
	cargo_drops.setup(self, supply, warehouse)
	add_child(assault)
	assault.setup(self)
	add_child(player)
	player.setup(self, SPAWN)
	add_child(acoustics)
	acoustics.setup(player.eye, assault)
	add_child(impact_audio)
	for emitter in [turret_audio, impact_audio, player.weapon_audio, bug_movement_audio, machine_audio]:
		emitter.acoustics = acoustics
	effects.operator = player
	add_child(bug_movement_audio)
	bug_movement_audio.setup(assault, player.eye)
	machine_audio.name = "MachineAudio"
	add_child(machine_audio)
	machine_audio.setup(self, player.eye)
	environment_audio.name = "EnvironmentAudio"
	add_child(environment_audio)
	environment_audio.setup(daylight, player)
	assault.intrusion_changed.connect(environment_audio.set_breach_alert)
	fleet_tuning = AsterFleetTuning.new(balance)
	_tunings.assign(turret_tunings)
	_tunings.append(player.repair_tuning)
	_tunings.append(economy_tuning)
	_tunings.append_array([warehouse, warehouse.transport, ammo_fleet.station_tuning, fleet_tuning])
	_tunings.append(engineering.robot_tuning)
	_tunings.append(engineering.station_tuning)
	_tunings.append(fortification_tuning)
	_tunings.append(drone_tuning)
	warehouse.shipment_arrived.connect(_supply_arrived)
	player.sensitivity = AsterSettings.sensitivity
	AsterModels.finish_quill(quill)
	daylight.setup_weather(balance)
	assault.bug_defeated.connect(_award_kill)
	var interface := CanvasLayer.new()
	add_child(interface)
	film = daylight.add_film_pass(interface, player.weapon_fill)
	apply_graphics()
	hud = AsterHUD.new()
	hud.game = self
	interface.add_child(hud)
	add_child(recon)
	recon.setup(self)
	exposure.setup(self)
	opening_surfaces.finish()
	var options := OS.get_cmdline_user_args()
	var standalone := "--swarm-battle" in options or "--hybrid-battle" in options or "--hq14-battle" in options
	if (not automated or "--native-swarm" in options) and not standalone and "--hq14" not in options and balance.horde_limit == AsterBalance.MAX_HORDE_CAP:
		var swarm: Node = load("res://scripts/swarm_match.gd").new()
		add_child(swarm)
		swarm.start_match(self)
	var crew := "--garrison" in options or "--garrison-15" in options or "--garrison-one" in options or "--garrison-sim" in options
	var verify := "--verify-match" in options and "--native-swarm" in options
	if "--no-garrison" not in options and (crew or verify or (not automated and not standalone)):
		garrison = load("res://scripts/garrison_director.gd").new()
		garrison.name = "GarrisonDirector"
		add_child(garrison)
		var count := 15 if "--garrison-15" in options else balance.garrison_size
		garrison.setup(self, 4 if "--garrison-one" in options else count, "--garrison-sim" in options)
	if get_tree().auto_accept_quit:
		_handles_close = true
		get_tree().auto_accept_quit = false
		get_tree().root.close_requested.connect(_close_match, CONNECT_ONE_SHOT)
	if not automated and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_window().focus_exited.connect(_window_blurred)

func _exit_tree() -> void:
	if _handles_close:
		get_tree().auto_accept_quit = true
		if get_tree().root.close_requested.is_connected(_close_match):
			get_tree().root.close_requested.disconnect(_close_match)
	_stop_audio()
	player.wipe_audio.stop()
	get_viewport().use_occlusion_culling = _previous_occlusion
	AsterTurretMeshes.finish_requests()

func _close_match() -> void:
	var tree := get_tree()
	tree.paused = true
	# The mixer releases playbacks after stop(). Track IDs without keeping them alive.
	var voices := PackedInt64Array()
	for kind in ["AudioStreamPlayer", "AudioStreamPlayer3D"]:
		for voice in find_children("*", kind, true, false):
			if voice.has_stream_playback():
				voices.append(voice.get_stream_playback().get_instance_id())
				voice.stop()
	var deadline := Time.get_ticks_msec() + 1000
	for id in voices:
		while is_instance_id_valid(id):
			if Time.get_ticks_msec() >= deadline:
				push_error("Audio playback still active on exit")
				tree.quit(1)
				return
			await tree.process_frame
	tree.quit()

func apply_view_distance() -> void:
	player.eye.far = AsterCargoDrops.ORBIT_DRAW_DISTANCE
	daylight.set_view_distance(AsterSettings.view_distance)

func apply_graphics() -> void:
	var graphics := AsterSettings.profile()
	AsterGraphics.apply_profile(get_viewport(), graphics)
	daylight.apply_graphics(graphics)
	apply_view_distance()
	dust.quality = graphics.particles as AsterGraphics.Quality
	effects.quality = graphics.effects as AsterGraphics.Quality

func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not player.alive or lost or tuning_open or paused:
		return
	if event is InputEventMouseMotion:
		player.look(event.relative)

func _physics_process(delta: float) -> void:
	if lost:
		return
	for tuning in _tunings:
		tuning.advance_upgrades(delta)
	if daylight.advance(delta):
		assault.ground_flyers_in_storm()
		notify("Приближается песчаная буря")
	command_lift.tick(delta)
	_tick_supply(delta)
	_tick_fleet(delta)
	cargo_drops.tick(delta)
	engineering.tick(delta)
	if ammo_fleet.can_process():
		ammo_fleet.tick(delta)
	for wall in walls:
		wall.tick(delta)
	core.tick(delta)
	_rocket_launch_wait = maxf(0.0, _rocket_launch_wait - delta)
	if recon:
		recon.tick(delta)
	support.tick(delta)
	ballistics.tick(delta)
	var observer := get_viewport().get_camera_3d()
	if not observer:
		observer = player.eye
	dust.march(delta, assault.enemies, observer.global_position, assault.battle_trial)
	dust.storm(delta, observer)
	exposure.tick(self, delta)
	# All rounds fired below are resolved by ballistics on the next step.
	_target_scan.prepared = false
	for turret in turrets:
		turret.tick(delta, assault.enemies, _target_scan)
	barrage.tick(delta, assault.enemies)
	orbital.tick(delta)
	if garrison:
		garrison.tick(delta)
		garrison.command.tick(self,garrison.brain,delta)
	_tick_command_screens(delta)
	recovery_left = maxf(0.0, recovery_left - delta)
	var healing := player.alive and player.hp < player.max_hp and is_instance_valid(field_hospital) and field_hospital.is_inside_tree() and HOSPITAL_INTERIOR.has_point(field_hospital.to_local(player.global_position))
	if healing:
		player.hp = minf(player.max_hp, player.hp + balance.hospital_heal_rate * delta)
	if not player.alive and respawn_left > 0.0:
		respawn_left = maxf(0.0, respawn_left - delta)
		if respawn_left == 0.0 and not lost:
			points -= 1
			player.respawn(SPAWN)
			notify("Связь восстановлена")

func _award_kill(point: Vector3, kind: AsterBug.Kind, source: Node3D) -> void:
	if lost:
		return
	kills += 1
	# Both components contribute to the same BO balance and fractional carry.
	var parts := balance.kill_reward(kind)
	var base := parts.x * (100 + economy_tuning.income_bonus(AsterEconomyTuning.Path.BASE))
	var bounty := parts.y * (100 + economy_tuning.income_bonus(AsterEconomyTuning.Path.BOUNTY))
	var scale := balance.kill_income_scale
	var multiplier := 3 if source is AsterPlayer else 2
	var denominator := 200 * scale.y
	var scaled := (base + bounty) * multiplier * scale.x + _reward_remainder
	@warning_ignore("integer_division")
	var reward := scaled / denominator
	_reward_remainder = scaled % denominator
	var bonus := 0
	if balance.kill_bonus_interval > 0 and kills % balance.kill_bonus_interval == 0:
		bonus = balance.kill_bonus_combat_points
	last_kill_income = reward + bonus
	combat_points += last_kill_income
	hud.report_kill(reward, bonus, kind, source)
	dust.defeated(point)
	_lens_splash(point, 5.0, true)

func _lens_splash(point: Vector3, reach: float, blood: bool) -> void:
	if not player.alive:
		return
	var eye := player.eye.global_position
	var offset := point - eye
	if offset.length_squared() >= reach * reach or offset.dot(player.eye.global_basis.z) > 0.0:
		return
	if not AsterArt.ray(get_world_3d(), eye, point, AsterArt.SOLID | AsterArt.ACCESS).is_empty():
		return
	var amount := 1.0 - offset.length() / reach
	if blood:
		player.weather.soil(Vector3(0.,amount,0.))
	else:
		player.weather.soil(Vector3(0.,0.,amount))

func set_tuning(opening: bool, page := TerminalPage.ARMORY) -> void:
	if not opening and recon and recon.active:
		recon.close(false)
	if opening == tuning_open:
		return
	if opening:
		if player.weapons.throw_left > 0.0:
			return
		var station: Node3D
		match page:
			TerminalPage.RACK: station = weapon_rack
			TerminalPage.MAP: station = command_lift.room.table
			_: station = terminals[page]
		if lost or paused or not player.alive or not player.interaction.can_reach(station):
			return
	if opening:
		player.cancel_hand_action()
	tuning_open = opening
	terminal_page = page
	if not opening:
		player.suppress_held_fire()
	player.clear_aim()
	if not automated:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if opening else Input.MOUSE_MODE_CAPTURED
	hud.show_tuning(opening)

func set_test_funds() -> void:
	if lost:
		return
	const TEST_FUNDS := 500_000
	combat_points = TEST_FUNDS

func set_test_base() -> void:
	if lost or paused or tuning_open or not player.alive:
		return
	# Rank changes drive both the visuals and the incremental HP increases.
	# Complete directly so neither payments nor rebates are triggered.
	for tuning in _tunings:
		tuning.advance_upgrades(INF)
		for path in tuning.path_count():
			for rank in range(tuning.upgrade_level(path), tuning.level_cap(path)):
				tuning.apply_upgrade(path)
	for structure: AsterStructure in [core] + walls:
		structure.repair(structure.max_hp)
		if not structure.blocking:
			# Restore the foundation only when its collision volume is clear.
			structure.tick(0.0)
	for site in turret_sites:
		site.complete_for_test()
	for gun in player.emplacements:
		gun.fill_for_test()
	player.hp = player.max_hp
	for id in AsterPlayer.Kind.KNIFE:
		player.weapons.enhance(id)
	player.weapons.fill_for_test()
	engineering.complete_for_test()
	ammo_fleet.complete_for_test()
	# Installations and deliveries can draw stock. Fill last so automation
	# does not immediately spend points replenishing the new equipment.
	cargo_drops.fill_for_test()
	notify("Форпост улучшен до максимума · Без затрат")

func purchase_personal_ammo(id: int) -> bool:
	if not tuning_open or terminal_page != TerminalPage.ARMORY or lost or paused or not player.alive:
		return false
	if hud._tuning.armory_tab != AsterTuningPanel.AMMO_TAB or hud._tuning.ammo_tab != AsterTuningPanel.AmmoTab.WEAPONS:
		return false
	if not player.interaction.can_reach(terminals[terminal_page]):
		return false
	var price: int = player.weapons.Ammo.PRICE
	if combat_points < price or not player.weapons.enhance(id):
		return false
	combat_points -= price
	return true

func purchase_weapon(id: int) -> bool:
	if not tuning_open or terminal_page != TerminalPage.RACK or lost or paused or not player.alive:
		return false
	if not player.interaction.can_reach(weapon_rack) or not player.weapons.unavailable(id).is_empty():
		return false
	var price: int = AsterPlayer.Catalog.PRICES[id]
	combat_points -= price
	player.weapons.issue(id)
	if id < AsterPlayer.Kind.FRAG:
		set_tuning(false)
		notify("Выбрано · %s" % AsterPlayer.Catalog.NAMES[id])
	return true

func purchase_tuning(target: Variant, path: int) -> bool:
	if not tuning_open or lost or not player.alive or not target is AsterTuning or not hud._tuning.accepts(target, path):
		return false
	return _pay_upgrade(target, terminal_page == TerminalPage.ARMORY, path)

func _pay_upgrade(tuning: AsterTuning, armory: bool, path: int) -> bool:
	var price := tuning.upgrade_price(path)
	if price <= 0 or price > combat_points or not tuning.queue_upgrade(path):
		return false
	combat_points -= price
	if armory:
		combat_points += clampi(balance.combat_upgrade_rebate, 0, price)
	return true

func command_contacts() -> Array:
	var contacts := []
	var ranges := PackedFloat64Array()
	for turret in turrets:
		ranges.append(turret.detection_range() ** 2)
	for bug in assault.enemies:
		if not is_instance_valid(bug) or bug.hp <= 0.0 or is_instance_valid(bug.transport) or not bug.turret_visible():
			continue
		if _command_sees(bug.hit_point(), ranges):
			contacts.append(bug)
	var trial := assault.battle_trial
	if trial != null and trial.full_native:
		var batch: Array = trial.pool.contacts(true)
		var ids: PackedInt64Array = batch[0]
		var points: PackedVector3Array = batch[1]
		for index in ids.size():
			if _command_sees(points[index], ranges):
				contacts.append(ids[index])
	return contacts

func _command_sees(point: Vector3, ranges: PackedFloat64Array) -> bool:
	for index in turrets.size():
		if turrets[index].sees(point, ranges[index]):
			return true
	for gun in dreadnoughts:
		if gun.can_hit(point):
			return true
	return false

func _tick_command_screens(delta: float) -> void:
	if not AsterCommandLift.INTERIOR.has_point(player.eye.global_position):
		_command_screen_left = 0.0
		_table_left = 0.0
		return
	_table_left -= delta
	if _table_left <= 0.0:
		_table_left = .125
		command_lift.room.update_table(command_contacts(), orbital.point)
		if map_open():
			hud._command_panel.refresh_map()
	threat.update(self, delta)
	_command_screen_left -= delta
	if _command_screen_left > 0.0:
		return
	_command_screen_left = 0.25
	var fill := warehouse.fill_fraction()
	_command_screens[0].reading(fill, "%d%%" % roundi(fill * 100.0))
	_command_screens[1].reading(float(ammo_fleet.drones.size()) / balance.drone_limit, "%d/%d" % [ammo_fleet.drones.size(), balance.drone_limit])
	_command_screens[2].reading(float(engineering.robots.size()) / balance.engineer_limit, "%d/%d" % [engineering.robots.size(), balance.engineer_limit])
	_command_screens[3].reading(0.0, AsterUI.defense_time(assault.elapsed))
	var storm := daylight.storm_active()
	var link := "НЕДОСТУПНА" if storm else "ПОМЕХИ" if warehouse.interdicted else "НА СВЯЗИ"
	_command_screens[4].reading(1.0, link, AsterUI.DANGER if storm or warehouse.interdicted else AsterUI.READY)
	var weather := daylight.storm_countdown()
	_command_screens[5].reading(weather.x / maxf(0.01, weather.y), AsterUI.timer(weather.x), AsterUI.DANGER if storm else AsterUI.INK)
	var phase := daylight.phase_remaining()
	_command_screens[6].set_title(daylight.phase_title())
	_command_screens[6].reading(phase / daylight.phase_length(), AsterUI.timer(phase), AsterUI.DANGER if daylight.dark else AsterUI.INK)
	command_lift.room.refresh_previews()
	_command_atlas.render_target_update_mode = SubViewport.UPDATE_ONCE

func map_open() -> bool:
	return tuning_open and terminal_page == TerminalPage.MAP and player.alive and not lost and not paused

func commander_open() -> bool:
	return tuning_open and terminal_page == TerminalPage.COMMANDER and player.alive and not lost and not paused

func purchase_orbital(point: Vector2) -> bool:
	if not map_open() or combat_points < balance.orbital_price or not orbital.start(point):
		return false
	combat_points -= balance.orbital_price
	set_tuning(false)
	notify("Флотилия · орбитальный удар в пути")
	return true

func recovery_targets() -> Array[Node3D]:
	var damaged: Array[Node3D] = []
	for structure: AsterStructure in [core] + walls:
		if not structure.restoring and structure.hp > 0.0 and structure.hp < structure.max_hp:
			damaged.append(structure)
	for turret in turrets:
		if not turret.rebuilding and turret.hp > 0.0 and turret.hp < turret.max_hp:
			damaged.append(turret)
	return damaged

func purchase_recovery() -> bool:
	if not map_open() or recovery_left > 0.0 or combat_points < balance.recovery_price:
		return false
	var damaged := recovery_targets()
	if damaged.is_empty():
		return false
	combat_points -= balance.recovery_price
	recovery_left = balance.recovery_cooldown
	for target in damaged:
		target.repair(target.max_hp * balance.recovery_fraction)
	notify("Аварийное восстановление · объектов: %d" % damaged.size())
	return true

func base_tab_open(tab: AsterTuningPanel.BaseTab) -> bool:
	return tuning_open and terminal_page == TerminalPage.BASE and not lost and not paused and player.alive and hud._tuning.base_tab == tab

func purchase_engineer() -> bool:
	return base_tab_open(AsterTuningPanel.BaseTab.DRONES) and hud._tuning.drone_tab == AsterTuningPanel.DroneTab.TECHNICAL and _queue_robot(engineering)

func purchase_drone() -> bool:
	return base_tab_open(AsterTuningPanel.BaseTab.DRONES) and hud._tuning.drone_tab == AsterTuningPanel.DroneTab.RELOAD and _queue_robot(ammo_fleet)

func _queue_robot(fleet: Node3D) -> bool:
	if not fleet.enqueue(combat_points):
		return false
	combat_points -= roundi(fleet.station_tuning.stat(AsterEngineeringTuning.Station.PRICE))
	return true

func _tick_fleet(delta: float) -> void:
	if fleet_tuning.upgrade_level(0) == 0:
		return
	_auto_fleet_left -= delta
	if _auto_fleet_left > 0.0:
		return
	_auto_fleet_left = 0.5
	_queue_robot(engineering)
	_queue_robot(ammo_fleet)

func closest_support(point: Vector3, radius: float, include_engineers := true) -> Node3D:
	var closest: Node3D
	var distance_limit := radius * radius
	var support: Array = engineering.robots + ammo_fleet.drones if include_engineers else ammo_fleet.drones
	for robot: Node3D in support:
		if robot.hp <= 0.0:
			continue
		var distance := robot.global_position.distance_squared_to(point)
		if distance < distance_limit:
			distance_limit = distance
			closest = robot
	return closest

func purchase_ammo(kind: int, quantity: int) -> bool:
	if not commander_open() or hud._command_panel.current_tab != AsterCommandPanel.Tab.STOCK:
		return false
	return _order_ammo(kind, quantity)

func _order_ammo(kind: int, quantity: int, automatic := false, officer := false) -> bool:
	if daylight.storm_active():
		return false
	var cost := warehouse.order(kind, quantity, combat_points)
	if cost <= 0:
		return false
	combat_points -= cost
	notify("%s · %s · %d ед. · −%d" % ["Заказ КП" if officer else ("Автозакупка" if automatic else "Заказ принят"), AsterSupply.TITLES[kind], quantity, cost])
	return true

func _tick_supply(delta: float) -> void:
	warehouse.interdicted = assault.supply_jammed and not daylight.storm_active()
	warehouse.fleet_ready = not daylight.storm_active() and not warehouse.interdicted
	warehouse.advance_orders(delta)
	if not warehouse.fleet_ready:
		return
	if warehouse.upgrade_level(AsterSupply.Path.AUTOMATION) == 0:
		return
	_auto_supply_left -= delta
	if _auto_supply_left > 0.0:
		return
	_auto_supply_left = 0.5
	var order := warehouse.automatic_order(combat_points)
	if order.y > 0:
		_order_ammo(order.x, order.y, true)

func _supply_arrived(kind: int, quantity: int) -> void:
	notify("Снабжение · %s · доставлено %d ед." % [AsterSupply.TITLES[kind], quantity])

func notify(text: String) -> void:
	hud.post_notice(text)

func repair_beams(from: Vector3, hits: PackedVector3Array, primary_worked: bool) -> void:
	if player.gear_visible():
		effects.gear.repair(from, hits, primary_worked)

func fire_round(origin: Vector3, direction: Vector3, distance: float, damage: float, heavy: bool, port: Vector3, ejection: Vector3, type := AsterTurretTuning.Type.THRESHER, source: Node3D = null, flash_origin := Vector3.INF,
		barrel: AsterEffects.Burst.Barrel = null, salvo: AsterEffects.Salvo = null, case_axis := Vector3.ZERO,
		operator_id: StringName = &"") -> void:
	var gauss := type == AsterTurretTuning.Type.STINGER
	var dragonfly := heavy and type == AsterTurretTuning.Type.DRAGONFLY
	const Payload = AsterTurretTuning.Payload
	var payload := turret_tunings[type].payload() if heavy else Payload.STANDARD
	var penetration := turret_tunings[type].penetration() if heavy else player.rifle_tuning.stat(AsterRifleTuning.Path.PENETRATION)
	var visual := flash_origin if flash_origin.is_finite() else origin
	ballistics.fire(origin, direction, distance, damage, heavy, port, ejection, 0.0, gauss, penetration, payload, source,
		true, dragonfly, visual if operator_id == &"" else flash_origin, case_axis, operator_id)
	if source is AsterTurret and source.tuning.type == type \
			and type in [AsterTurretTuning.Type.THRESHER, AsterTurretTuning.Type.STINGER, AsterTurretTuning.Type.DRAGONFLY]:
		turret_audio.play_shot(type, source, visual)
	if gauss or dragonfly:
		if salvo == null:
			salvo = _stinger_flash if gauss else _dragonfly_flash
		var permitted: bool = not (source is AsterTurret) or source._fire_fx_visible
		effects.salvo_flash(visual, direction, salvo, payload != Payload.STANDARD, permitted)
		return
	if heavy:
		var tint: Color = AsterTurretTuning.PAYLOAD_COLORS[payload]
		if type == AsterTurretTuning.Type.THRESHER and (barrel != null or payload == Payload.STANDARD):
			effects.thresher_flash(visual, direction, daylight.dark or daylight.storm_strength > .35,
				barrel, payload != Payload.STANDARD)
		else:
			effects.flash(visual, direction, 1.0, tint)

func fire_artillery(origin: Vector3, direction: Vector3, damage: float, radius: float, distance: float,
		source: AsterDreadnought, flash_origin: Vector3) -> void:
	var payload := source.tuning.payload()
	ballistics.fire(origin, direction, distance, damage, true, Vector3.ZERO, Vector3.ZERO, radius, false,
		source.tuning.penetration(), payload, source)
	source.charge.fired(source.shots_fired)
	effects.artillery_flash(flash_origin, direction, payload == AsterTurretTuning.Payload.HIGH_EXPLOSIVE,
		source.charge, source._fire_fx_visible)

func fire_rocket(origin: Vector3, target: Vector3, damage: float,
		source: AsterTurret = null, marker_axis := Vector3.ZERO, air_id := 0) -> bool:
	if source == null or not source.air_pod:
		if air_id or _rocket_launch_wait > 0.0:
			return false
		_rocket_launch_wait = ROCKET_LAUNCH_GAP
	var type := AsterTurretTuning.Type.BULBA
	var tuning := turret_tunings[type]
	var payload := AsterTurretTuning.Payload.STANDARD if air_id else tuning.payload()
	var cluster := payload == AsterTurretTuning.Payload.CLUSTER
	var radius := tuning.stat(AsterTurretTuning.BulbaPath.BLAST_RADIUS) if air_id else tuning.rocket_radius()
	var launch := ballistics.fire_rocket(origin, target, damage, radius,
		balance.turret_penetration[type], payload, source, marker_axis, air_id)
	var axis := launch.normalized() if marker_axis.is_zero_approx() else marker_axis
	if source != null and source.tuning.type == type:
		var bore := source.shots_fired
		if source.air_pod:
			bore = AsterBulbaKit.port(1., source.air_pod.air_port) if air_id else AsterBulbaKit.port(-1., source.air_pod.ground_port)
		source.charge.fired(bore)
		effects.rocket_flash(origin, axis, cluster, source.charge, source._fire_fx_visible)
		turret_audio.play_shot(type, source, origin)
	else:
		effects.rocket_flash(origin, axis, cluster)
	return true

func artillery_impact(point: Vector3, normal: Vector3, damage: float, radius: float, rocket := false, penetration := 0.0, payload := AsterTurretTuning.Payload.STANDARD, source: Node3D = null) -> void:
	if rocket:
		effects.rocket_impact(point, normal, radius)
		if payload == AsterTurretTuning.Payload.CLUSTER:
			effects.cluster_impact(point, normal, radius)
	else:
		effects.barrage_impact(point, normal, radius)
		if payload == AsterTurretTuning.Payload.HIGH_EXPLOSIVE:
			effects.fragmentation_impact(point, normal)
	if assault.battle_trial != null:
		assault.battle_trial.splash(point, normal, damage, radius, penetration, source)
	dust.artillery(point, radius)
	_lens_splash(point + normal * .08, minf(radius, 12.0), false)
	for bug: AsterBug in assault.enemies.duplicate():
		var contact := bug.hit_point()
		var distance := contact.distance_to(point)
		if distance < radius and AsterArt.ray(get_world_3d(), point + normal * 0.08, contact, AsterArt.SOLID).is_empty():
			var outward := (contact - point).normalized()
			var previous_hp := bug.hp
			bug.damage(damage * lerpf(1.0, 0.36, distance / radius), contact, -outward, penetration, -1, true, source)
			if source == player and player.alive and bug.hp < previous_hp:
				player.hit_armored = false
				player.hit_flash = .16

func special_round_impact(payload: AsterTurretTuning.Payload, point: Vector3, normal: Vector3, damage: float, penetration: float, direct: AsterBug, glanced: bool, source: Node3D, swarm_direct := 0) -> void:
	const Payload = AsterTurretTuning.Payload
	match payload:
		Payload.INCENDIARY:
			if is_instance_valid(direct) and not glanced and direct.hp > 0.0:
				direct.ignite(source)
				effects.payload_fx.ignite(direct, point, normal)
				effects.burning_chitin(point + normal * 0.06, direct.velocity)
		Payload.PIERCING:
			effects.piercing_impact(point, normal)
		Payload.FRAGMENTATION:
			effects.fragmentation_impact(point, normal)
			effects.payload_fx.spray(point, normal, 16, balance.fragmentation_radius * 3., .118, Color("#ffe4ac"), 3.)
			var radius := balance.fragmentation_radius
			air_burst(point, normal, damage * balance.fragmentation_damage_fraction, radius, penetration, source, direct, swarm_direct)

func air_burst(point: Vector3, normal: Vector3, damage: float, radius: float, penetration: float, source: Node3D,
		direct: AsterBug = null, swarm_direct := 0) -> void:
	if assault.battle_trial != null and assault.battle_trial.full_native:
		assault.battle_trial.splash(point, normal, damage,
			radius, penetration, source, false, true, swarm_direct)
	for bug in assault.enemies.duplicate():
		if bug == direct or not bug.is_airborne() or bug.hp <= 0.0:
			continue
		var contact: Vector3 = bug.hit_point()
		var distance := point.distance_to(contact)
		if distance < radius and AsterArt.ray(get_world_3d(), point + normal * 0.08, contact, AsterArt.SOLID).is_empty():
			var amount := damage * lerpf(1.0, 0.45, distance / radius)
			var before: float = bug.hp
			bug.damage(amount, contact, point.direction_to(contact), penetration, -1, true, source)
			if bug.hp < before:
				effects.payload_fx.spray(contact, point.direction_to(contact), 4, 3.2, .085, Color("#ffdea2"))

func projectile_impact(point: Vector3, normal: Vector3) -> void:
	effects.impact(point, normal)
	dust.impact(point)

func nearest_building(point: Vector3, include_core := true, from_ground := false) -> Node3D:
	var chosen: Node3D
	var nearest := INF
	for building: Node3D in [core] + walls + turrets + active_sites:
		if (not include_core and building == core) or building.hp <= 0.0 or (building is AsterTurret and building.rebuilding):
			continue
		var distance := point.distance_squared_to(building.closest_point(point))
		if from_ground and building is AsterTurret:
			var rise := maxf(0.0, building.global_position.y - point.y)
			distance += rise * rise * 2.0
		if distance < nearest:
			nearest = distance
			chosen = building
	return chosen

func bug_blast(point: Vector3, amount: float, radius: float, hurts_bugs: bool, penetration := 0.0) -> void:
	var player_distance := (player.global_position + Vector3.UP * 0.8).distance_to(point)
	if player.alive and player_distance < radius:
		player.damage(amount * lerpf(1.0, 0.42, player_distance / radius), penetration)
	if garrison:
		garrison.blast(point, amount, radius, penetration)
		for mount in player.emplacements:
			if not is_instance_valid(mount) or mount.hp <= 0.:
				continue
			var reach := point.distance_to(mount.closest_point(point))
			if reach < radius:
				mount.damage(amount * lerpf(1., .42, reach / radius), penetration)
	for building: Node3D in [core] + walls + turrets + active_sites + engineering.robots + ammo_fleet.drones:
		var distance := point.distance_to(building.closest_point(point))
		if building.hp > 0.0 and distance < radius:
			building.damage(amount * lerpf(1.0, 0.42, distance / radius), penetration)
	if hurts_bugs:
		if assault.battle_trial != null:
			assault.battle_trial.splash(point, Vector3.ZERO, amount, radius, penetration, null, true)
		for bug: AsterBug in assault.enemies.duplicate():
			var contact := bug.hit_point()
			var distance := point.distance_to(contact)
			if distance < radius:
				bug.damage(amount * lerpf(1.0, 0.42, distance / radius), contact, (contact - point).normalized(), penetration, -1, true)

func throw_rock(origin: Vector3, target: Vector3, source: AsterBug) -> void:
	var rock := AsterBugProjectile.new()
	add_child(rock)
	rock.launch_rock(self, source, origin, target)

func fire_quill(origin: Vector3, target: Vector3, source: AsterBug) -> void:
	var quill := AsterBugProjectile.new()
	add_child(quill)
	quill.launch_quill(self, source, origin, target)

func player_died() -> void:
	set_tuning(false)
	if points <= 0:
		defeat("Очки возрождения исчерпаны")
	else:
		respawn_left = balance.respawn_delay

func _stop_audio() -> void:
	if garrison:
		garrison.stop()
	turret_audio.stop_all()
	impact_audio.stop_all()
	bug_movement_audio.stop_all()
	machine_audio.stop_all()
	environment_audio.stop_all()
	player.weapon_audio.stop_all()
	player.movement_audio.reset()

func defeat(reason: String) -> void:
	command_lift.stop()
	if lost:
		return
	set_tuning(false)
	lost = true
	_stop_audio()
	turret_audio.process_mode = Node.PROCESS_MODE_DISABLED
	impact_audio.process_mode = Node.PROCESS_MODE_DISABLED
	loss_reason = reason
	respawn_left = 0.0
	player.clear_aim()
	if not automated:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_loss()

func set_paused(value: bool) -> void:
	if lost or tuning_open or paused == value:
		return
	paused = value
	if value:
		player.cancel_hand_action()
		player.clear_aim()
	get_tree().paused = value
	if not value:
		player.suppress_held_fire()
		AsterSettings.save()
	if not automated:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	hud.show_pause(value)

func _window_blurred() -> void:
	if not automated and not lost:
		set_tuning(false)
		set_paused(true)

func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func return_to_main_menu() -> void:
	AsterSettings.save()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
