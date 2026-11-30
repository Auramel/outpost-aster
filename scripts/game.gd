extends AsterOutpost

const LogisticsTab = AsterTuningPanel.LogisticsTab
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
var recovery_left := 0.0
var cargo_drops := AsterCargoDrops.new()
var engineering := AsterEngineering.new()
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
var rifle_tuning_open := false
var economy_tuning_open := false
var logistics_tab := LogisticsTab.NONE
var engineering_tab := AsterEngineeringPanel.Section.FORTIFICATIONS
var equipment_tab := AsterTuningPanel.EquipmentTab.OPERATOR
var drone_tuning_tab := AsterTurretTuning.Type.THRESHER
var _auto_supply_left := 0.0
var turret_tuning_tab := AsterTurretTuning.Type.THRESHER
var respawn_left := 0.0
var lost := false
var paused := false
var loss_reason := ""
var automated := false
var _rocket_launch_wait := 0.0

func _ready() -> void:
	automated = OS.get_cmdline_user_args().has("--automated")
	points = balance.respawn_points
	_configure_input()
	_build_map()
	core.destroyed.connect(func(_structure: AsterStructure) -> void: defeat("Ворота бункера уничтожены"))
	add_child(sound)
	barrage.setup(self, dreadnoughts)
	add_child(effects)
	add_child(bug_fx)
	add_child(ballistics)
	ballistics.setup(self)
	add_child(dust)
	add_child(engineering)
	engineering.setup(self)
	add_child(cargo_drops)
	cargo_drops.setup(self, supply, warehouse)
	add_child(assault)
	assault.setup(self)
	add_child(player)
	player.setup(self, SPAWN)
	economy_tuning = AsterEconomyTuning.new(balance)
	_tunings.assign(turret_tunings)
	_tunings.append(player.rifle_tuning)
	_tunings.append(player.operator_tuning)
	_tunings.append(player.repair_tuning)
	_tunings.append(economy_tuning)
	_tunings.append(warehouse)
	_tunings.append(engineering.robot_tuning)
	_tunings.append(engineering.station_tuning)
	_tunings.append(fortification_tuning)
	for tuning in drone_tunings:
		_tunings.append(tuning)
	warehouse.shipment_arrived.connect(_supply_arrived)
	player.sensitivity = AsterSettings.sensitivity
	daylight.setup_weather(balance)
	apply_view_distance()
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
	player.eye.far = AsterSettings.view_distance
	daylight.set_view_distance(AsterSettings.view_distance)

func apply_graphics() -> void:
	var quality := AsterGraphics.effective_quality(AsterSettings.graphics_quality)
	AsterGraphics.apply_viewport(get_viewport(), quality)
	daylight.apply_quality(quality)
	dust.quality = quality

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
	sound.set_storm(daylight.storm_strength)
	command_lift.tick(delta)
	_tick_supply(delta)
	cargo_drops.tick(delta)
	engineering.tick(delta)
	for wall in walls:
		wall.tick(delta)
	core.tick(delta)
	_rocket_launch_wait = maxf(0.0, _rocket_launch_wait - delta)
	ballistics.tick(delta)
	dust.march(delta, assault.enemies, player.eye.global_position)
	dust.storm(delta, player.eye.global_position, daylight.storm_strength)
	for turret in turrets:
		turret.tick(delta, assault.enemies)
	barrage.tick(delta, assault.enemies)
	recovery_left = maxf(0.0, recovery_left - delta)
	if player.alive and player.hp < player.max_hp and HOSPITAL_INTERIOR.has_point(field_hospital.to_local(player.global_position)):
		player.hp = minf(player.max_hp, player.hp + balance.hospital_heal_rate * delta)
	if not player.alive and respawn_left > 0.0:
		respawn_left = maxf(0.0, respawn_left - delta)
		if respawn_left == 0.0 and not lost:
			points -= 1
			player.respawn(SPAWN)
			notify("Связь восстановлена")

func _award_kill(point: Vector3, kind: AsterBug.Kind) -> void:
	if lost:
		return
	kills += 1
	var reward := balance.kill_reward(kind)
	for currency in AsterTuning.Currency.values():
		var extra: int = reward[currency] * economy_tuning.income_bonus(currency) + _reward_remainder[currency]
		reward[currency] += floori(extra / 100.0)
		_reward_remainder[currency] = extra % 100
	combat_points += reward.x
	command_points += reward.y
	var bonus := 0
	if balance.kill_bonus_interval > 0 and kills % balance.kill_bonus_interval == 0:
		bonus = balance.kill_bonus_combat_points
		combat_points += bonus
	hud.report_kill(reward, bonus)
	dust.defeated(point)

func set_tuning(opening: bool) -> void:
	if opening == tuning_open:
		return
	if opening and (lost or paused or not player.alive or not player.interaction.can_reach(tuning_terminal)):
		return
	tuning_open = opening
	terminal_page = TerminalPage.ARMORY
	rifle_tuning_open = false
	economy_tuning_open = false
	logistics_tab = LogisticsTab.NONE
	if opening:
		turret_tuning_tab = AsterTurretTuning.Type.THRESHER
	else:
		player.suppress_held_fire()
	player.clear_aim()
	if not automated:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if opening else Input.MOUSE_MODE_CAPTURED
	hud.show_tuning(opening)

func terminal_allows(rifle: bool, economy: bool, logistics: LogisticsTab) -> bool:
	if not tuning_open or lost or not player.alive:
		return false
	if terminal_page == TerminalPage.ARMORY:
		return not economy and (logistics == LogisticsTab.NONE or (not rifle and logistics == LogisticsTab.EQUIPMENT))
	return not rifle and (logistics == LogisticsTab.NONE if economy else
		logistics in [LogisticsTab.ENGINEERING, LogisticsTab.DRONES, LogisticsTab.SUPPLY, LogisticsTab.BUILD])

func selected_tuning() -> AsterTuning:
	if not terminal_allows(rifle_tuning_open, economy_tuning_open, logistics_tab) or logistics_tab == LogisticsTab.BUILD:
		return null
	if logistics_tab == LogisticsTab.EQUIPMENT:
		return player.repair_tuning if equipment_tab == AsterTuningPanel.EquipmentTab.REPAIR else player.operator_tuning
	if logistics_tab == LogisticsTab.ENGINEERING:
		if engineering_tab == AsterEngineeringPanel.Section.FORTIFICATIONS:
			return fortification_tuning
		return engineering.station_tuning if engineering_tab == AsterEngineeringPanel.Section.STATION else engineering.robot_tuning
	if logistics_tab == LogisticsTab.SUPPLY:
		return warehouse
	if logistics_tab == LogisticsTab.DRONES:
		return drone_tunings[drone_tuning_tab]
	if economy_tuning_open:
		return economy_tuning
	if rifle_tuning_open:
		return player.rifle_tuning
	return turret_tunings[turret_tuning_tab]

func funds(currency: AsterTuning.Currency) -> int:
	return command_points if currency == AsterTuning.Currency.COMMAND else combat_points

func terminal_currency() -> AsterTuning.Currency:
	return AsterTuning.Currency.COMBAT if terminal_page == TerminalPage.ARMORY else AsterTuning.Currency.COMMAND

func purchase_tuning(target: Variant, path: int) -> bool:
	if not tuning_open or lost or not player.alive or not target is AsterTuning or target != selected_tuning():
		return false
	var tuning: AsterTuning = target
	var price := tuning.upgrade_price(path)
	var currency := tuning.upgrade_currency(path)
	if currency != terminal_currency() or price <= 0 or price > funds(currency) or not tuning.queue_upgrade(path):
		return false
	if currency == AsterTuning.Currency.COMMAND:
		command_points -= price
	else:
		combat_points -= price
		command_points += balance.command_points_per_combat_upgrade
	sound.play(&"lock")
	return true

func purchase_support() -> bool:
	if not terminal_allows(false, false, LogisticsTab.NONE) or not barrage.start(combat_points):
		return false
	combat_points -= balance.barrage_price
	set_tuning(false)
	notify("Дредноуты · приготовиться к залпу")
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
	if not terminal_allows(false, false, LogisticsTab.ENGINEERING) or recovery_left > 0.0 or command_points < balance.recovery_price:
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
	if not terminal_allows(false, false, LogisticsTab.BUILD) or logistics_tab != LogisticsTab.BUILD or index < 0 or index >= turret_sites.size():
		return false
	var site := turret_sites[index]
	var cost: int = balance.construction_prices[site.type]
	if cost > command_points or not site.begin():
		return false
	command_points -= cost
	sound.play(&"lock")
	return true

func purchase_engineer() -> bool:
	return terminal_allows(false, false, LogisticsTab.ENGINEERING) and logistics_tab == LogisticsTab.ENGINEERING and buy_engineer_order(0)

func buy_engineer_order(reserve: int) -> bool:
	if lost or not engineering.enqueue(command_points - reserve):
		return false
	command_points -= roundi(engineering.station_tuning.stat(AsterEngineeringTuning.Station.PRICE))
	sound.play(&"lock")
	return true

func closest_engineer(point: Vector3, radius: float) -> AsterEngineer:
	var closest: AsterEngineer
	var distance_limit := radius * radius
	for robot in engineering.robots:
		if robot.hp <= 0.0:
			continue
		var distance := robot.global_position.distance_squared_to(point)
		if distance < distance_limit:
			distance_limit = distance
			closest = robot
	return closest

func purchase_ammo(kind: int, quantity: int) -> bool:
	if not terminal_allows(false, false, LogisticsTab.SUPPLY) or logistics_tab != LogisticsTab.SUPPLY:
		return false
	return _order_ammo(kind, quantity)

func _order_ammo(kind: int, quantity: int, automatic := false) -> bool:
	var cost := warehouse.order(kind, quantity, command_points)
	if cost <= 0:
		return false
	command_points -= cost
	sound.play(&"supply_radio")
	notify("%s · %s · %d ед. · −%d КО" % ["Автозакупка" if automatic else "Заказ принят", AsterSupply.TITLES[kind], quantity, cost])
	return true

func _tick_supply(delta: float) -> void:
	warehouse.advance_orders(delta)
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
	notify("Снабжение · %s · доставлено %d ед." % [AsterSupply.TITLES[kind], quantity])

func notify(text: String) -> void:
	hud.post_notice(text)

func repair_beams(from: Vector3, hits: PackedVector3Array) -> void:
	for index in range(hits.size()):
		effects.repair_beam(from, hits[index], index > 0)
	sound.play(&"repair")

func fire_round(origin: Vector3, direction: Vector3, distance: float, damage: float, heavy: bool, port: Vector3, ejection: Vector3, type := AsterTurretTuning.Type.THRESHER) -> void:
	var gauss := type == AsterTurretTuning.Type.STINGER
	const Payload = AsterTurretTuning.Payload
	var payload := turret_tunings[type].payload() if heavy else Payload.STANDARD
	var penetration := turret_tunings[type].penetration() if heavy else player.rifle_tuning.stat(AsterRifleTuning.Path.PENETRATION)
	ballistics.fire(origin, direction, distance, damage, heavy, port, ejection, 0.0, gauss, penetration, payload)
	if gauss:
		effects.gauss_flash(origin, direction, payload == Payload.PIERCING)
		sound.gauss(origin, 0.83 if payload == Payload.PIERCING else 1.0)
		return
	var dragonfly := type == AsterTurretTuning.Type.DRAGONFLY
	if heavy:
		var tint: Color = AsterTurretTuning.PAYLOAD_COLORS[payload]
		effects.flash(origin, direction, 0.70 if dragonfly else 1.0, tint)
	var pitch := 1.29 if dragonfly else 1.0
	if payload == Payload.FRAGMENTATION:
		pitch = 1.16
	elif payload == Payload.INCENDIARY:
		pitch = 0.90
	sound.fire_at(heavy, origin, pitch)

func fire_artillery(origin: Vector3, direction: Vector3, damage: float, radius: float, distance: float) -> void:
	ballistics.fire(origin, direction, distance, damage, true, Vector3.ZERO, Vector3.ZERO, radius, false, balance.turret_penetration[AsterTurretTuning.Type.DREADNOUGHT])
	effects.artillery_flash(origin, direction)

func fire_rocket(origin: Vector3, target: Vector3, damage: float) -> bool:
	if _rocket_launch_wait > 0.0:
		return false
	_rocket_launch_wait = ROCKET_LAUNCH_GAP
	var type := AsterTurretTuning.Type.BULBA
	var tuning := turret_tunings[type]
	var payload := tuning.payload()
	var cluster := payload == AsterTurretTuning.Payload.CLUSTER
	var launch := ballistics.fire_rocket(origin, target, damage, tuning.rocket_radius(), balance.turret_penetration[type], payload)
	effects.rocket_flash(origin, launch.normalized(), cluster)
	sound.artillery(origin, 1.19 if cluster else 1.38)
	return true

func artillery_impact(point: Vector3, normal: Vector3, damage: float, radius: float, rocket := false, penetration := 0.0, payload := AsterTurretTuning.Payload.STANDARD) -> void:
	if rocket:
		effects.rocket_impact(point, normal, radius)
		if payload == AsterTurretTuning.Payload.CLUSTER:
			effects.cluster_impact(point, normal, radius)
			sound.special_impact(payload, point)
		else:
			sound.artillery(point, 0.96)
	else:
		effects.barrage_impact(point, normal, radius)
		sound.artillery(point, 0.67, true)
	dust.artillery(point)
	for bug: AsterBug in assault.enemies.duplicate():
		var distance := bug.hit_point().distance_to(point)
		if distance < radius and AsterArt.ray(get_world_3d(), point + normal * 0.08, bug.hit_point(), AsterArt.SOLID).is_empty():
			var outward := (bug.hit_point() - point).normalized()
			bug.damage(damage * lerpf(1.0, 0.36, distance / radius), bug.hit_point(), -outward, penetration, -1, true)

func special_round_impact(payload: AsterTurretTuning.Payload, point: Vector3, normal: Vector3, damage: float, penetration: float, direct: AsterBug, glanced: bool) -> void:
	const Payload = AsterTurretTuning.Payload
	match payload:
		Payload.INCENDIARY:
			if is_instance_valid(direct) and not glanced and direct.hp > 0.0:
				direct.ignite()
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
					bug.damage(amount, contact, point.direction_to(contact), penetration, -1, true)
	sound.special_impact(payload, point)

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
	for building: Node3D in [core] + walls + turrets + active_sites + engineering.robots.duplicate():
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
		sound.play(&"hit")

func defeat(reason: String) -> void:
	command_lift.stop()
	if lost:
		return
	set_tuning(false)
	lost = true
	sound.set_storm(0.0)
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

func restart() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func return_to_main_menu() -> void:
	AsterSettings.save()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
