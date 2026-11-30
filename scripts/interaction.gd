class_name AsterInteraction
extends Node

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
	var candidates: Array[Node3D] = [game.tuning_terminal, game.gate, game.core, game.command_lift.upper_door]
	if aimed in candidates and can_reach(aimed):
		usable = aimed
		return
	var nearest: float = game.balance.use_range
	for candidate in candidates:
		if not can_reach(candidate):
			continue
		var distance := from.distance_to(anchor(candidate))
		if distance < nearest:
			nearest = distance
			usable = candidate

func anchor(node: Node3D) -> Vector3:
	if node is AsterTurret:
		return node.service_position()
	if node == game.tuning_terminal:
		return node.to_global(Vector3(0, 1.12, 0.46))
	return node.global_position + Vector3.UP * 1.08

func can_reach(node: Node3D) -> bool:
	if not is_instance_valid(node):
		return false
	var from := player.eye.global_position
	var point := anchor(node)
	if point.distance_to(from) > game.balance.use_range:
		return false
	if node is AsterTurret:
		if not node.site.has_manual_access() or absf(player.global_position.y - node.global_position.y) > 1.52:
			return false
	var obstruction := AsterArt.ray(player.get_world_3d(), from, point, AsterArt.SOLID)
	return obstruction.is_empty() or ((node == game.gate or node == game.core) and obstruction.collider.get_meta(&"target", false) == node)

func start() -> void:
	if not player.alive or game.tuning_open or is_instance_valid(_pending) or not (usable is Node3D and can_reach(usable)):
		return
	_pending = usable
	var base: float = game.balance.gate_access_time if usable == game.gate else game.balance.terminal_access_time
	access_left = base * player.operator_tuning.stat(AsterPlayerTuning.Path.INTERACTION)

func cancel() -> void:
	_pending = null
	access_left = 0.0

func _finish() -> void:
	var target := _pending
	cancel()
	if target == game.tuning_terminal:
		game.set_tuning(true)
	elif target == game.gate and game.gate.toggle_gate():
		game.sound.play(&"lock")
	elif target == game.core or target == game.command_lift.upper_door:
		if game.command_lift.travel(player, target == game.core):
			game.sound.play(&"lock")

func action_hint() -> String:
	if aimed is AsterTurretSite:
		if is_instance_valid(aimed.turret):
			return "%s  ·  Обслуживают КСМ" % aimed.title if not aimed.has_manual_access() else "%s  ·  ЛКМ (ремкомплект) · Обслуживание" % aimed.title
		if aimed.building:
			var action := "Ожидает восстановления опоры"
			if aimed.can_build():
				action = "ЛКМ (ремкомплект) · Строить" if aimed.has_manual_access() else "Строят КСМ"
			return "%s  ·  %d%%  ·  %s" % [aimed.title, floori(aimed.progress * 100.0), action]
		return "%s  ·  База → Строительство" % aimed.title
	if aimed is AsterEngineer:
		return "%s  ·  Прочность %d/%d" % [aimed.title, ceili(aimed.hp), ceili(aimed.max_hp)]
	if aimed == game.supply:
		var stock: int = game.warehouse.stock(AsterSupply.Ammo.RIFLE)
		return "Склад · Патроны автомата: %d" % stock if stock > 0 else "Склад · Патроны автомата закончились"
	if usable == game.tuning_terminal:
		return "E · Терминал управления"
	if usable == game.gate:
		return "E · Управление воротами"
	if usable == game.core:
		return "E · Лифт на командный балкон"
	if usable == game.command_lift.upper_door:
		return "E · Лифт во двор"
	if aimed is AsterTurret:
		var condition := ""
		if aimed.reload_left > 0.0:
			condition = "  ·  Перезарядка %.1f с" % aimed.reload_left
		elif game.warehouse.stock(aimed.tuning.type) == 0:
			condition = "  ·  Склад пуст"
		return "%s  ·  Боезапас %d/%d%s" % [aimed.title, aimed.rounds, aimed.capacity(), condition]
	return ""
