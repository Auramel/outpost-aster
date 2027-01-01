class_name AsterInteraction
extends Node

const Products := preload("res://scripts/products.gd")
const Operator := preload("res://scripts/operator_config.gd")

var aimed: Node
var aimed_point := Vector3.ZERO
var usable: Node
var _look_timer := 0.0
var _pending: Node3D
var access_left := 0.0
var game: Node
var player: AsterPlayer

func tick(delta: float) -> void:
	_look_timer -= delta
	if _look_timer <= 0.0 or Input.is_action_just_pressed(&"interact"):
		refresh()
		_look_timer = 0.045
	if is_instance_valid(_pending):
		if not can_reach(_pending):
			cancel()
		else:
			access_left = maxf(0.0, access_left - delta)
			if access_left <= 0.00001:
				_finish()
	if Input.is_action_just_pressed(&"interact"):
		start()

func refresh() -> void:
	var from := player.eye.global_position
	var to := from - player.eye.global_basis.z * player.repair_tuning.stat(AsterRepairTuning.Path.RANGE)
	var mask := AsterArt.SOLID | AsterArt.TARGET | AsterArt.ACCESS
	if player.tool == 2:
		mask |= AsterArt.SERVICE_POINT
	var hit := AsterArt.ray(player.get_world_3d(), from, to, mask, true)
	aimed = null
	if not hit.is_empty() and hit.collider.has_meta(&"target"):
		aimed = hit.collider.get_meta(&"target")
		aimed_point = hit.position
	usable = null
	if game.weapon_rack.can_use(player.eye, game.balance.use_range):
		usable = game.weapon_rack
		return
	var candidates: Array[Node3D] = [game.command_lift.lower_door, game.command_lift.upper_door]
	candidates.append_array(game.entry_gates)
	candidates.append_array(game.terminals)
	candidates.append(game.command_lift.room.table)
	if game.recon and is_instance_valid(game.recon.station):
		candidates.append(game.recon.station)
	for gun in player.emplacements:
		if is_instance_valid(gun) and gun.supported and not gun.rebuilding:
			candidates.append(gun)
	if aimed in candidates and can_reach(aimed):
		usable = aimed
		return
	var nearest: float = game.balance.use_range
	for candidate in candidates:
		if not can_reach(candidate):
			continue
		var offset := anchor(candidate) - from
		var distance := offset.length()
		if _is_entry(candidate) and -player.eye.global_basis.z.dot(offset.normalized()) > .48:
			distance -= game.balance.use_range
		if distance < nearest:
			nearest = distance
			usable = candidate

func anchor(node: Node3D) -> Vector3:
	if node == game.weapon_rack:
		return game.weapon_rack.anchor()
	if node is AsterTurret:
		return node.service_position()
	if node == game.command_lift.lower_door or node == game.command_lift.upper_door:
		return node.to_global(AsterCommandLift.DOOR_CENTER)
	if node == game.command_lift.room.table or (game.recon and node == game.recon.station):
		return node.global_position
	if node in player.emplacements:
		return node.to_global(Vector3(0, 1.075, .87))
	if node in game.terminals:
		return node.to_global(Vector3(0, 1.12, 0.46))
	return node.global_position + Vector3.UP * 1.08

func _is_entry(node: Node3D) -> bool:
	return node is AsterStructure and node in game.entry_gates

func can_reach(node: Node3D) -> bool:
	if not is_instance_valid(node):
		return false
	if node == game.weapon_rack:
		return game.weapon_rack.can_use(player.eye, game.balance.use_range)
	var from := player.eye.global_position
	var point := anchor(node)
	if point.distance_to(from) > game.balance.use_range:
		return false
	if node in player.emplacements:
		if not node.supported or node.rebuilding or absf(player.global_position.y - node.global_position.y) > .51:
			return false
		if point.distance_to(from) > 2.26 or -player.eye.global_basis.z.dot(from.direction_to(point)) < .27:
			return false
	if node is AsterTurret and absf(player.global_position.y - node.global_position.y) > 1.52:
		return false
	var obstruction := AsterArt.ray(player.get_world_3d(), from, point, AsterArt.SOLID)
	return obstruction.is_empty() or ((_is_entry(node) or node == game.core or node in player.emplacements) and obstruction.collider.get_meta(&"target", false) == node)

func start() -> void:
	if not player.alive or game.tuning_open or is_instance_valid(_pending) or not (usable is Node3D and can_reach(usable)):
		return
	_pending = usable
	if _pending in player.emplacements:
		_pending.claim_for_player()
	var base: float = game.balance.gate_access_time if _is_entry(usable) else game.balance.terminal_access_time
	access_left = base

func cancel() -> void:
	_pending = null
	access_left = 0.0

func _finish() -> void:
	var target := _pending
	cancel()
	if target in player.emplacements:
		if player.weapons.throw_left <= 0.:
			target.board()
	elif game.recon and target == game.recon.station:
		game.recon.open_station()
	elif target == game.weapon_rack:
		game.set_tuning(true, AsterTuningPanel.Page.RACK)
	elif target == game.command_lift.room.table:
		game.set_tuning(true, AsterTuningPanel.Page.MAP)
	elif target in game.terminals:
		game.set_tuning(true, game.terminals.find(target))
	elif _is_entry(target):
		(target as AsterStructure).toggle_gate()
	elif target == game.command_lift.lower_door or target == game.command_lift.upper_door:
		game.command_lift.travel(player, target == game.command_lift.lower_door)

func action_hint() -> String:
	var use := AsterSettings.binding_name(&"interact")
	var repair := AsterSettings.binding_name(&"repair")
	if is_instance_valid(aimed) and aimed in player.emplacements and aimed.assigned and (aimed.rebuilding or player.tool == 2 and aimed.hp < aimed.max_hp):
		return "%s  ·  Прочность %d/%d  ·  %s · Ремкомплект" % [Products.title(&"hmg"), ceili(aimed.hp), ceili(aimed.max_hp), repair]
	if usable in player.emplacements:
		return "%s · Занять %s %s   /   Лента %d   ·   Резерв %s" % [use, Products.title(&"hmg"),
			Operator.HMG_OPTIC, usable.rounds, AsterUI.count(usable.reserve)]
	if game.recon and usable != null and usable == game.recon.station:
		return "%s · Открыть камеры" % use
	if usable == game.weapon_rack:
		return "%s · Арсенал   /   Сменить оружие и купить гранаты" % use
	if aimed is AsterTurretSite:
		if is_instance_valid(aimed.dreadnought) and aimed.dreadnought.fault.severity:
			return "%s · Клин · РМ-4" % aimed.title
		if is_instance_valid(aimed.turret):
			return "%s  ·  %s · Ремкомплект" % [aimed.title, repair]
		return aimed.title
	if aimed is AsterEngineer or aimed is AsterAmmoDrone or (game.recon and aimed == game.recon.flight):
		if aimed.sand.down:
			return "%s · Аварийная посадка · РМ-4" % aimed.title
		return "%s  ·  Прочность %d/%d" % [aimed.title, ceili(aimed.hp), ceili(aimed.max_hp)]
	if aimed == game.supply:
		var kind := player.weapons.ammo_kind()
		return "Склад · %s · %d шт." % [AsterSupply.TITLES[kind], game.warehouse.stock(kind)]
	if usable == game.command_lift.room.table:
		return "%s · Тактическая карта" % use
	if usable in game.terminals:
		return "%s · %s" % [use, game.TERMINAL_TITLES[game.terminals.find(usable)]]
	if _is_entry(usable):
		return "%s · %s" % [use, (usable as AsterStructure).title]
	if usable == game.command_lift.lower_door:
		return "%s · Лифт в командный пункт" % use
	if usable == game.command_lift.upper_door:
		return "%s · Лифт во двор" % use
	if aimed is AsterTurret:
		var condition := ""
		if aimed.reload_left > 0.0:
			condition = "  ·  Перезарядка %.1f с" % aimed.reload_left
		elif aimed.hp < aimed.max_hp and player.tool != 2:
			condition = "  ·  %s · Ремкомплект" % repair
		elif game.warehouse.stock(aimed.tuning.type) == 0:
			condition = "  ·  Склад пуст"
		return "%s  ·  Боезапас %d/%d%s" % [aimed.title, aimed.rounds, aimed.capacity(), condition]
	return ""
