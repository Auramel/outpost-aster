extends AsterOutpost

const TerminalPage = AsterTuningPanel.Page

const SPAWN := Vector3(0, 0.09, 7.9)
const ROCKET_LAUNCH_GAP := 0.27

var player := AsterPlayer.new()
var assault := AsterAssault.new()
var sound := AsterSound.new()
var effects := AsterEffects.new()
var bug_fx := AsterBugFX.new()
var ballistics := AsterBallistics.new()
var dust := AsterBattleDust.new()
var barrage := AsterDreadnoughtBattery.new()
var orbital := AsterOrbitalStrike.new()
var recovery_left := 0.0
var cargo_drops := AsterCargoDrops.new()
var engineering := AsterEngineering.new()
var ammo_fleet := AsterAmmoFleet.new()
var hud: AsterHUD
var points: int
var combat_points := 0
var command_points := 0
var economy_tuning: AsterEconomyTuning
var _reward_remainder := Vector2i.ZERO
var _tunings: Array[AsterTuning] = []
var kills := 0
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
var review_session := false
var audio_panel: Control
var _audio_layer: CanvasLayer
var _rocket_launch_wait := 0.0
var _audio_status_left := 0.0
var _audio_contact_left := 0.0
var _audio_giant_left := 0.0
var _audio_healing := false
var _audio_alarm_left := 0.0

func _ready() -> void:
	automated = review_session or OS.get_cmdline_user_args().has("--automated")
	points = balance.respawn_points
	_configure_input()
	_build_map()
	core.destroyed.connect(func(_structure: AsterStructure) -> void: defeat("Ворота бункера уничтожены"))
	add_child(sound)
	for structure: AsterStructure in walls + [core]:
		structure.audio = sound
	command_lift.audio = sound
	for site in turret_sites:
		site.finished.connect(_audio_construction_finished)
	barrage.setup(self, dreadnoughts)
	add_child(orbital)
	orbital.game = self
	effects.daylight = daylight
	add_child(effects)
	add_child(bug_fx)
	add_child(ballistics)
	ballistics.setup(self)
	add_child(dust)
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
	economy_tuning = AsterEconomyTuning.new(balance)
	fleet_tuning = AsterFleetTuning.new(balance)
	_tunings.assign(turret_tunings)
	_tunings.append(player.rifle_tuning)
	_tunings.append(player.operator_tuning)
	_tunings.append(player.repair_tuning)
	_tunings.append(economy_tuning)
	_tunings.append_array([warehouse, warehouse.transport, ammo_fleet.station_tuning, fleet_tuning])
	_tunings.append(engineering.robot_tuning)
	_tunings.append(engineering.station_tuning)
	_tunings.append(fortification_tuning)
	_tunings.append(drone_tuning)
	for tuning in _tunings:
		tuning.upgraded.connect(_audio_upgrade)
	warehouse.shipment_arrived.connect(_supply_arrived)
	player.sensitivity = AsterSettings.sensitivity
	daylight.setup_weather(balance)
	apply_graphics()
	assault.bug_defeated.connect(_award_kill)
	var interface := CanvasLayer.new()
	add_child(interface)
	hud = AsterHUD.new()
	hud.game = self
	interface.add_child(hud)
	if not automated and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_window().focus_exited.connect(_window_blurred)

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

func _configure_input() -> void:
	var bindings := {
		&"forward": KEY_W, &"left": KEY_A, &"back": KEY_S, &"right": KEY_D,
		&"jump": KEY_SPACE, &"crouch": KEY_CTRL, &"sprint": KEY_SHIFT, &"reload": KEY_R, &"rifle": KEY_1, &"repair": KEY_2, &"binoculars": KEY_5, &"interact": KEY_E,
		&"flashlight": KEY_L,
	}
	for action: StringName in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var event := InputEventKey.new()
			event.physical_keycode = bindings[action]
			InputMap.action_add_event(action, event)
	var mouse_bindings := {&"fire": MOUSE_BUTTON_LEFT, &"aim": MOUSE_BUTTON_RIGHT}
	for action: StringName in mouse_bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var click := InputEventMouseButton.new()
			click.button_index = mouse_bindings[action]
			InputMap.action_add_event(action, click)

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
		sound.announce(&"storm")
	_tick_audio(delta)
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
	ballistics.tick(delta)
	dust.march(delta, assault.enemies, player.eye.global_position)
	var weather_view := player.eye.global_position
	if AsterCommandLift.INTERIOR.has_point(weather_view):
		weather_view.z = AsterCommandLift.INTERIOR.end.z + 16.0
	dust.storm(delta, weather_view, daylight.storm_strength)
	for turret in turrets:
		turret.tick(delta, assault.enemies)
	barrage.tick(delta, assault.enemies)
	orbital.tick(delta)
	_tick_command_screens(delta)
	recovery_left = maxf(0.0, recovery_left - delta)
	var healing := player.alive and player.hp < player.max_hp and HOSPITAL_INTERIOR.has_point(field_hospital.to_local(player.global_position))
	if healing:
		if not _audio_healing:
			sound.play(&"player_heal")
		player.hp = minf(player.max_hp, player.hp + balance.hospital_heal_rate * delta)
	_audio_healing = healing
	if not player.alive and respawn_left > 0.0:
		respawn_left = maxf(0.0, respawn_left - delta)
		if respawn_left == 0.0 and not lost:
			points -= 1
			player.respawn(SPAWN)
			sound.play(&"player_respawn")
			notify("Связь восстановлена")

func audio_contact(kind: AsterBug.Kind) -> void:
	_audio_contact_left = 15.0
	sound.announce(&"contact")
	if kind == AsterBug.Kind.SUPER_TANK:
		_audio_giant_left = 22.0
		sound.announce(&"supertank")
	elif kind in [AsterBug.Kind.TANK, AsterBug.Kind.RAM, AsterBug.Kind.CATAPULT]:
		sound.announce(&"heavy")

func _audio_construction_finished(site: AsterTurretSite) -> void:
	sound.emit_event(&"work_done", site.global_position + Vector3.UP)

func _audio_upgrade(_path: int, _level: int) -> void:
	sound.play(&"upgrade_ui")
	sound.announce(&"upgrade")

func _tick_audio(delta: float) -> void:
	_audio_contact_left = maxf(0.0, _audio_contact_left - delta)
	_audio_giant_left = maxf(0.0, _audio_giant_left - delta)
	_audio_alarm_left = maxf(0.0, _audio_alarm_left - delta)
	_audio_status_left -= delta
	if _audio_status_left > 0.0:
		return
	_audio_status_left = 0.28
	var point := player.eye.global_position
	var control_room := AsterCommandLift.INTERIOR.has_point(point)
	var interior := control_room or HOSPITAL_INTERIOR.has_point(field_hospital.to_local(point))
	var shelter := 1.0 if interior else 0.46 if point.z < AsterTerrain.FRONT_Z and point.y < 3.4 else 0.0
	sound.set_environment(daylight.storm_strength, float(daylight.dark), interior, shelter)
	sound.motion(&"vent", AsterSound.emitter_key(supply, 6), supply.global_position + Vector3.UP * 1.2, 0.55, 1.0, Vector3.ZERO, 0.44)
	sound.motion(&"vent", AsterSound.emitter_key(command_lift, 6), Vector3(3.0, AsterCommandLift.FLOOR_Y + 2.35, -11.2), 0.55, 1.0, Vector3.ZERO, 0.44)
	var gate_critical := core.hp <= core.max_hp * 0.30 or gate.hp <= gate.max_hp * 0.26
	var perimeter_critical := false
	for wall in walls:
		if wall.hp <= wall.max_hp * 0.28:
			perimeter_critical = true
			break
	if gate_critical or perimeter_critical:
		sound.announce(&"gate" if gate_critical else &"perimeter")
		if _audio_alarm_left <= 0.0:
			sound.emit_event(&"siren", (core if gate_critical else gate).global_position + Vector3.UP * 3.6, 0.85)
			_audio_alarm_left = 23.0
	for ammo_type in AsterSupply.Ammo.values():
		if warehouse.is_low(ammo_type):
			sound.announce(&"low_ammo")
			break
	var state := AsterAudioScore.State.CALM
	if gate_critical or perimeter_critical:
		state = AsterAudioScore.State.CRITICAL
	elif _audio_giant_left > 0.0:
		state = AsterAudioScore.State.SUPER_TANK
	elif _audio_contact_left > 0.0:
		state = AsterAudioScore.State.SIEGE if assault.enemies.size() >= 28 else AsterAudioScore.State.CONTACT
	sound.score.set_state(state)

func _award_kill(point: Vector3, kind: AsterBug.Kind, source: Node3D) -> void:
	if lost:
		return
	kills += 1
	var reward := balance.kill_reward(kind)
	for currency in AsterTuning.Currency.values():
		# Keep fractions until they can be paid, including odd-numbered rifle rewards.
		var multiplier := 3 if source is AsterPlayer else 2
		var scaled: int = reward[currency] * multiplier * (100 + economy_tuning.income_bonus(currency)) + _reward_remainder[currency]
		reward[currency] = floori(scaled / 200.0)
		_reward_remainder[currency] = scaled % 200
	combat_points += reward.x
	command_points += reward.y
	var bonus := Vector2i.ZERO
	if balance.kill_bonus_interval > 0 and kills % balance.kill_bonus_interval == 0:
		bonus = Vector2i(balance.kill_bonus_combat_points, balance.kill_bonus_command_points)
		combat_points += bonus.x
		command_points += bonus.y
	hud.report_kill(reward, bonus, kind, source)
	dust.defeated(point)

func set_tuning(opening: bool, page := TerminalPage.ARMORY) -> void:
	if opening == tuning_open:
		return
	if opening and (lost or paused or not player.alive or not player.interaction.can_reach(terminals[page])):
		return
	tuning_open = opening
	terminal_page = page
	if opening:
		sound.play(&"terminal")
	else:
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
	command_points = TEST_FUNDS

func funds(currency: AsterTuning.Currency) -> int:
	return command_points if currency == AsterTuning.Currency.COMMAND else combat_points

func terminal_currency() -> AsterTuning.Currency:
	return AsterTuning.Currency.COMBAT if terminal_page == TerminalPage.ARMORY else AsterTuning.Currency.COMMAND

func purchase_tuning(target: Variant, path: int) -> bool:
	if not tuning_open or lost or not player.alive or not target is AsterTuning or not hud._tuning.accepts(target, path):
		return false
	var tuning: AsterTuning = target
	var price := tuning.upgrade_price(path)
	var currency := tuning.upgrade_currency(path)
	if currency != terminal_currency() or price <= 0 or price > funds(currency) or not tuning.queue_upgrade(path):
		sound.play(&"error")
		return false
	if currency == AsterTuning.Currency.COMMAND:
		command_points -= price
	else:
		combat_points -= price
		command_points += balance.command_points_per_combat_upgrade
	sound.play(&"purchase")
	return true

func purchase_support() -> bool:
	if not commander_open() or not barrage.start(combat_points):
		return false
	combat_points -= balance.barrage_price
	set_tuning(false)
	notify("Дредноуты · приготовиться к залпу")
	return true

func command_contacts() -> Array[AsterBug]:
	var contacts: Array[AsterBug] = []
	for bug in assault.enemies:
		if not is_instance_valid(bug) or bug.hp <= 0.0 or is_instance_valid(bug.transport):
			continue
		var point := bug.hit_point()
		var seen := false
		for turret in turrets:
			if turret.sees(point):
				seen = true
				break
		if not seen:
			for gun in dreadnoughts:
				if gun.can_hit(point):
					seen = true
					break
		if seen:
			contacts.append(bug)
	return contacts

func _tick_command_screens(delta: float) -> void:
	if not AsterCommandLift.INTERIOR.has_point(player.eye.global_position):
		_command_screen_left = 0.0
		return
	threat.update(self, delta)
	_command_screen_left -= delta
	if _command_screen_left > 0.0:
		return
	_command_screen_left = 0.25
	var fill := warehouse.fill_fraction()
	_command_screens[0].reading(fill, "%d%%" % roundi(fill * 100.0))
	_command_screens[1].reading(float(ammo_fleet.drones.size()) / balance.drone_limit, "%d/%d" % [ammo_fleet.drones.size(), balance.drone_limit])
	_command_screens[2].reading(float(engineering.robots.size()) / balance.engineer_limit, "%d/%d" % [engineering.robots.size(), balance.engineer_limit])
	var level := threat.value
	var warning := AsterUI.DANGER if level >= balance.threat_critical else AsterUI.WARNING if level >= balance.threat_warning else AsterUI.INK
	_command_screens[3].reading(level, "%d%%" % roundi(level * 100.0), warning)
	var storm := daylight.storm_active()
	_command_screens[4].reading(1.0, "НЕДОСТУПНА" if storm else "НА СВЯЗИ", AsterUI.DANGER if storm else AsterUI.READY)
	var weather := daylight.storm_countdown()
	_command_screens[5].reading(weather.x / maxf(0.01, weather.y), AsterUI.timer(weather.x), AsterUI.DANGER if storm else AsterUI.INK)
	var phase := daylight.phase_remaining()
	_command_screens[6].set_title("НОЧЬ" if daylight.dark else "ДЕНЬ")
	_command_screens[6].reading(phase / AsterDaylight.PHASE_LENGTH, AsterUI.timer(phase), AsterUI.DANGER if daylight.dark else AsterUI.INK)
	command_lift.room.refresh_previews()
	_command_atlas.render_target_update_mode = SubViewport.UPDATE_ONCE

func commander_open() -> bool:
	return tuning_open and terminal_page == TerminalPage.COMMANDER and player.alive and not lost and not paused

func purchase_orbital(point: Vector2) -> bool:
	if not commander_open() or combat_points < balance.orbital_price or not orbital.start(point):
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
	if not commander_open() or recovery_left > 0.0 or command_points < balance.recovery_price:
		return false
	var damaged := recovery_targets()
	if damaged.is_empty():
		return false
	command_points -= balance.recovery_price
	recovery_left = balance.recovery_cooldown
	for target in damaged:
		target.repair(target.max_hp * balance.recovery_fraction)
	sound.play(&"lock")
	notify("Аварийное восстановление · объектов: %d" % damaged.size())
	return true

func purchase_site(index: int) -> bool:
	if not base_tab_open(AsterTuningPanel.BaseTab.BUILD) or index < 0 or index >= turret_sites.size():
		return false
	var site := turret_sites[index]
	var cost: int = balance.construction_prices[site.type]
	if cost > command_points or not site.can_build() or not site.begin():
		return false
	command_points -= cost
	sound.play(&"purchase")
	sound.emit_event(&"drone_load", site.global_position + Vector3.UP * 0.6)
	return true

func base_tab_open(tab: AsterTuningPanel.BaseTab) -> bool:
	return tuning_open and terminal_page == TerminalPage.BASE and not lost and not paused and player.alive and hud._tuning.base_tab == tab

func purchase_engineer() -> bool:
	return base_tab_open(AsterTuningPanel.BaseTab.DRONES) and hud._tuning.drone_tab == AsterTuningPanel.DroneTab.TECHNICAL and _queue_robot(engineering)

func purchase_drone() -> bool:
	return base_tab_open(AsterTuningPanel.BaseTab.DRONES) and hud._tuning.drone_tab == AsterTuningPanel.DroneTab.RELOAD and _queue_robot(ammo_fleet)

func _queue_robot(fleet: Node3D) -> bool:
	if not fleet.enqueue(command_points):
		return false
	command_points -= roundi(fleet.station_tuning.stat(AsterEngineeringTuning.Station.PRICE))
	sound.play(&"lock")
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

func _order_ammo(kind: int, quantity: int, automatic := false) -> bool:
	if daylight.storm_active():
		return false
	var cost := warehouse.order(kind, quantity, command_points)
	if cost <= 0:
		return false
	command_points -= cost
	sound.play(&"supply_radio")
	notify("%s · %s · %d ед. · −%d КО" % ["Автозакупка" if automatic else "Заказ принят", AsterSupply.TITLES[kind], quantity, cost])
	return true

func _tick_supply(delta: float) -> void:
	warehouse.fleet_ready = not daylight.storm_active()
	warehouse.advance_orders(delta)
	if not warehouse.fleet_ready:
		return
	if warehouse.upgrade_level(AsterSupply.Path.AUTOMATION) == 0:
		return
	_auto_supply_left -= delta
	if _auto_supply_left > 0.0:
		return
	_auto_supply_left = 0.5
	var order := warehouse.automatic_order(command_points)
	if order.y > 0:
		_order_ammo(order.x, order.y, true)

func _supply_arrived(kind: int, quantity: int) -> void:
	sound.announce(&"supply")
	notify("Снабжение · %s · доставлено %d ед." % [AsterSupply.TITLES[kind], quantity])

func notify(text: String) -> void:
	hud.post_notice(text)

func repair_beams(from: Vector3, hits: PackedVector3Array) -> void:
	for index in range(hits.size()):
		effects.repair_beam(from, hits[index], index > 0)
	sound.play(&"repair")

func fire_round(origin: Vector3, direction: Vector3, distance: float, damage: float, heavy: bool, port: Vector3, ejection: Vector3, type := AsterTurretTuning.Type.THRESHER, source: Node3D = null, flash_origin := Vector3.INF) -> void:
	var gauss := type == AsterTurretTuning.Type.STINGER
	const Payload = AsterTurretTuning.Payload
	var payload := turret_tunings[type].payload() if heavy else Payload.STANDARD
	var penetration := turret_tunings[type].penetration() if heavy else player.rifle_tuning.stat(AsterRifleTuning.Path.PENETRATION)
	ballistics.fire(origin, direction, distance, damage, heavy, port, ejection, 0.0, gauss, penetration, payload, source)
	var visual := flash_origin if flash_origin.is_finite() else origin
	if gauss:
		effects.stinger_flash(visual, direction, payload == Payload.PIERCING)
		sound.emit_event(&"t2_fire", visual, 1.0, 0.97 if payload == Payload.PIERCING else 1.0, direction, source)
		return
	var dragonfly := type == AsterTurretTuning.Type.DRAGONFLY
	if heavy:
		var tint: Color = AsterTurretTuning.PAYLOAD_COLORS[payload]
		if type == AsterTurretTuning.Type.THRESHER and payload == Payload.STANDARD:
			effects.thresher_flash(visual, direction, daylight.dark or daylight.storm_strength > .35)
		else:
			effects.flash(visual, direction, 0.70 if dragonfly else 1.0, tint)
	if heavy:
		sound.emit_event(AsterAudioCatalog.TURRET_FIRE[type], visual, 1.0, 1.0, direction, source)
	elif source == player:
		sound.play(&"rifle_local")
	else:
		sound.emit_event(&"rifle_remote", visual, 1.0, 1.0, direction, source)

func fire_artillery(origin: Vector3, direction: Vector3, damage: float, radius: float, distance: float, source: AsterDreadnought) -> void:
	ballistics.fire(origin, direction, distance, damage, true, Vector3.ZERO, Vector3.ZERO, radius, false, balance.turret_penetration[AsterTurretTuning.Type.DREADNOUGHT], AsterTurretTuning.Payload.STANDARD, source)
	effects.artillery_flash(origin, direction)

func fire_rocket(origin: Vector3, target: Vector3, damage: float, source: AsterTurret = null, flash_origin := Vector3.INF) -> bool:
	if _rocket_launch_wait > 0.0:
		return false
	_rocket_launch_wait = ROCKET_LAUNCH_GAP
	var type := AsterTurretTuning.Type.BULBA
	var tuning := turret_tunings[type]
	var payload := tuning.payload()
	var cluster := payload == AsterTurretTuning.Payload.CLUSTER
	var launch := ballistics.fire_rocket(origin, target, damage, tuning.rocket_radius(), balance.turret_penetration[type], payload, source)
	var visual := flash_origin if flash_origin.is_finite() else origin
	effects.rocket_flash(visual, launch.normalized(), cluster)
	sound.emit_event(&"t4_fire", visual, 1.0, 0.96 if cluster else 1.0, launch.normalized(), source)
	return true

func artillery_impact(point: Vector3, normal: Vector3, damage: float, radius: float, rocket := false, penetration := 0.0, payload := AsterTurretTuning.Payload.STANDARD, source: Node3D = null) -> void:
	if rocket:
		effects.rocket_impact(point, normal, radius)
		if payload == AsterTurretTuning.Payload.CLUSTER:
			effects.cluster_impact(point, normal, radius)
			sound.special_impact(payload, point)
		else:
			sound.emit_event(&"rocket_impact", point + normal * 0.14, 1.0, 1.0, Vector3.ZERO, source)
	else:
		effects.barrage_impact(point, normal, radius)
		sound.emit_event(&"shell_impact", point + normal * 0.14, 1.0, 1.0, Vector3.ZERO, source)
	dust.artillery(point)
	for bug: AsterBug in assault.enemies.duplicate():
		var distance := bug.hit_point().distance_to(point)
		if distance < radius and AsterArt.ray(get_world_3d(), point + normal * 0.08, bug.hit_point(), AsterArt.SOLID).is_empty():
			var outward := (bug.hit_point() - point).normalized()
			bug.damage(damage * lerpf(1.0, 0.36, distance / radius), bug.hit_point(), -outward, penetration, -1, true, source)

func special_round_impact(payload: AsterTurretTuning.Payload, point: Vector3, normal: Vector3, damage: float, penetration: float, direct: AsterBug, glanced: bool, source: Node3D) -> void:
	const Payload = AsterTurretTuning.Payload
	match payload:
		Payload.INCENDIARY:
			if is_instance_valid(direct) and not glanced and direct.hp > 0.0:
				direct.ignite(source)
				effects.burning_chitin(point + normal * 0.06, direct.velocity)
		Payload.PIERCING:
			effects.piercing_impact(point, normal)
		Payload.FRAGMENTATION:
			effects.fragmentation_impact(point, normal)
			var radius := balance.fragmentation_radius
			for bug in assault.enemies.duplicate():
				if bug == direct or not bug.is_airborne() or bug.hp <= 0.0:
					continue
				var contact: Vector3 = bug.hit_point()
				var distance := point.distance_to(contact)
				if distance < radius and AsterArt.ray(get_world_3d(), point + normal * 0.08, contact, AsterArt.SOLID).is_empty():
					var amount := damage * balance.fragmentation_damage_fraction * lerpf(1.0, 0.45, distance / radius)
					bug.damage(amount, contact, point.direction_to(contact), penetration, -1, true, source)
	sound.special_impact(payload, point)

func projectile_impact(point: Vector3, normal: Vector3, collider: CollisionObject3D = null, audible := true) -> void:
	effects.impact(point, normal)
	dust.impact(point)
	if audible:
		var material := AsterSound.surface(collider)
		var cues := [&"impact_sand", &"impact_concrete", &"impact_metal"]
		sound.emit_event(cues[material], point + normal * 0.10)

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
	for building: Node3D in [core] + walls + turrets + active_sites + engineering.robots + ammo_fleet.drones:
		var distance := point.distance_to(building.closest_point(point))
		if building.hp > 0.0 and distance < radius:
			building.damage(amount * lerpf(1.0, 0.42, distance / radius), penetration)
	if hurts_bugs:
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

func defeat(reason: String) -> void:
	command_lift.stop()
	if lost:
		return
	set_tuning(false)
	lost = true
	sound.defeat()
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

func toggle_audio_diagnostics() -> bool:
	if is_instance_valid(audio_panel):
		close_audio_diagnostics()
		return true
	if not AsterAudioReviewCatalog.enabled() or paused or tuning_open or lost:
		return false
	_audio_layer = CanvasLayer.new()
	_audio_layer.layer = 15
	_audio_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_audio_layer)
	audio_panel = load("res://scripts/audio_live_panel.gd").new()
	audio_panel.sound = sound
	audio_panel.close_requested.connect(close_audio_diagnostics)
	_audio_layer.add_child(audio_panel)
	player.clear_aim()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	return true

func close_audio_diagnostics() -> void:
	if not is_instance_valid(audio_panel):
		return
	remove_child(_audio_layer)
	_audio_layer.queue_free()
	_audio_layer = null
	audio_panel = null
	player.suppress_held_fire()
	if not automated and not (paused or tuning_open or lost):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func return_to_main_menu() -> void:
	AsterSettings.save()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
