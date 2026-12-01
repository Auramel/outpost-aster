class_name AsterAudioReviewScenarios
extends Node

signal status_changed(text: String)

enum Case { SHOT, BURST, RELOAD, AIM, MULTIPLE, BATTERY, BUG, SWARM, DRONES, ENGINEERS, WALL, GATE, STORM, ORBITAL, SIEGE }
const TITLES := ["Одиночный выстрел", "Продолжительная стрельба", "Перезарядка турели", "Поворот и наведение",
	"Стрельба нескольких турелей", "Полный залп батареи «Дредноутов»", "Движение и атака жука", "Движение группы жуков",
	"Работа дронов снабжения", "Работа КСМ", "Повреждение и разрушение стены", "Открытие и закрытие ворот",
	"Песчаная буря", "Орбитальный удар", "Массовая осада"]
const BUGS := [AsterBug.Kind.GROUND, AsterBug.Kind.FLYER, AsterBug.Kind.CATAPULT, AsterBug.Kind.KAMIKAZE,
	AsterBug.Kind.RAM, AsterBug.Kind.SHOOTER, AsterBug.Kind.TANK, AsterBug.Kind.SUPER_TANK, AsterBug.Kind.TRANSPORTER]
const MIXED_GROUND := [AsterBug.Kind.GROUND, AsterBug.Kind.SHOOTER, AsterBug.Kind.RAM, AsterBug.Kind.GROUND,
	AsterBug.Kind.TANK, AsterBug.Kind.GROUND, AsterBug.Kind.CATAPULT]
const MIXED_AIR := [AsterBug.Kind.FLYER, AsterBug.Kind.KAMIKAZE, AsterBug.Kind.FLYER, AsterBug.Kind.TRANSPORTER]

var game: Node
var _camera: Camera3D
var _token := 0
var _case := Case.SHOT
var _label := ""

func start(viewport: SubViewport, scene_case: Case, type: int, overrides: Dictionary) -> void:
	stop()
	var token := _token
	_case = scene_case
	_label = TITLES[_case]
	game = (load("res://scenes/outpost.tscn") as PackedScene).instantiate()
	game.review_session = true
	game.balance = game.balance.duplicate()
	game.balance.initial_turrets = PackedInt32Array([6, 3, 6, 6])
	game.balance.first_storm_delay = Vector2(3600.0, 3600.0)
	if _case == Case.SIEGE:
		game.balance.drone_initial_count = game.balance.drone_limit
		game.balance.engineer_initial_count = game.balance.engineer_limit
	viewport.add_child(game)
	game.hud.hide()
	game.hud.set_process_input(false)
	game.assault.set_physics_process(false)
	game.player.input_enabled = false
	game.set_test_funds()
	game.daylight.set_clock(150.0)
	game.sound.apply_review_overrides(overrides)
	game.sound._debug = true
	_camera = Camera3D.new()
	_camera.far = 600.0
	game.add_child(_camera)
	_view(Vector3(0, 6.5, 15), Vector3(0, 1.65, 36))
	if _case not in [Case.MULTIPLE, Case.SIEGE]:
		for mount: AsterTurret in game.turrets:
			mount.rounds = 0
	if _case not in [Case.RELOAD, Case.DRONES, Case.SIEGE]:
		game.ammo_fleet.process_mode = Node.PROCESS_MODE_DISABLED
	status_changed.emit("Запущено · " + _label)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if token != _token:
		return
	match _case:
		Case.SHOT, Case.BURST, Case.AIM:
			if type == AsterTurretTuning.Type.DREADNOUGHT:
				await _dreadnought(token)
			else:
				_automatic(type)
		Case.RELOAD, Case.DRONES:
			var mount := _mount(mini(type, AsterTurretTuning.Type.BULBA))
			_view(mount.global_position - mount.facing * 4.5 + Vector3(2.4, 2.8, 0), mount.global_position + Vector3.UP)
			game.ammo_fleet.drones[0].dispatch(mount)
		Case.MULTIPLE:
			_clear_targets(12, false)
		Case.BATTERY:
			_clear_targets(24, false)
			if not game.barrage.start(game.combat_points):
				status_changed.emit("Батарея не готова к залпу")
		Case.BUG:
			if BUGS[type] == AsterBug.Kind.RAM:
				await _ram(token)
			else:
				_bug(type)
		Case.SWARM:
			_swarm(16, Vector3(-12, 0, AsterTerrain.FRONT_Z + 13.0))
		Case.ENGINEERS:
			var wall: AsterStructure = game.walls[2]
			_view(wall.global_position + Vector3(5, 2.8, -5), wall.global_position + Vector3.UP)
			wall.damage(wall.max_hp * 0.53, INF)
		Case.WALL:
			await _wall(token)
		Case.GATE:
			await _gate(token)
		Case.STORM:
			_view(Vector3(-2, 4, AsterTerrain.FRONT_Z + 1), Vector3(0, 1, AsterTerrain.FRONT_Z + 22))
			game.daylight._storm_wait = 0.0
		Case.ORBITAL:
			_view(Vector3(-4, 7, AsterTerrain.FRONT_Z - 3), Vector3(0, 3, AsterTerrain.FRONT_Z + 23))
			game.orbital.start(Vector2(0, AsterTerrain.FRONT_Z + 23))
		Case.SIEGE:
			_siege()

func stop() -> void:
	_token += 1
	if is_instance_valid(game):
		game.get_parent().remove_child(game)
		game.queue_free()
	game = null
	_camera = null

func summary() -> String:
	if not is_instance_valid(game):
		return ""
	return "%s · %d жуков · %d установок · %d дронов · %d КСМ" % [_label, game.assault.enemies.size(),
		game.turrets.size() + game.dreadnoughts.size(), game.ammo_fleet.drones.size(), game.engineering.robots.size()]

func _mount(type: int) -> AsterTurret:
	for mount: AsterTurret in game.turrets:
		if mount.tuning.type == type:
			return mount
	return game.turrets[0]

func _automatic(type: int) -> void:
	var mount := _mount(type)
	_view(mount.global_position - mount.facing * 3.8 + Vector3(4.0, 2.7, 0), mount.global_position + Vector3.UP)
	var flying := type == AsterTurretTuning.Type.DRAGONFLY
	var target := Vector3(1, 0.2, AsterTerrain.FRONT_APPROACH_Z + 6.0)
	for distance: float in [22.0, 29.0, 38.0, 49.0]:
		var found := false
		for turn: float in [-0.38, 0.38, 0.0, -0.75, 0.75]:
			var point := mount.global_position + mount.facing.rotated(Vector3.UP, turn) * distance
			point.z = maxf(point.z, AsterTerrain.FRONT_APPROACH_Z + 3.8)
			point.y = AsterTerrain.surface_height(point.x, point.z) + (9.5 if flying else 0.08)
			if mount.sees(point + Vector3.UP * 0.7):
				target = point
				found = true
				break
		if found:
			break
	_held_enemy(target, AsterBug.Kind.FLYER if flying else AsterBug.Kind.GROUND)
	mount._shot_timer = 3600.0 if _case == Case.AIM else 0.22
	mount.rounds = 1 if _case == Case.SHOT else mount.capacity()

func _dreadnought(token: int) -> void:
	var gun: AsterDreadnought = game.dreadnoughts[2]
	_view(gun.global_position + Vector3(5.2, 3.1, -6.1), gun.global_position + Vector3.UP * 1.65)
	gun.aim_point = Vector3(gun.global_position.x * 0.38 + 13.0, 0.4, AsterTerrain.FRONT_Z + 38.0)
	if _case == Case.AIM:
		return
	for _attempt in 300:
		await get_tree().physics_frame
		if token != _token:
			return
		if gun.aligned():
			break
	var salvos := 1 if _case == Case.SHOT else 4
	for index in salvos:
		gun.fire_salvo()
		if index + 1 < salvos and not await _wait(game.balance.barrage_interval, token):
			return
	gun.aim_point = Vector3.INF

func _bug(type: int) -> void:
	var kind: AsterBug.Kind = BUGS[clampi(type, 0, BUGS.size() - 1)]
	var target := Vector3(-6, 0, AsterTerrain.FRONT_Z + 10)
	target.y = AsterTerrain.surface_height(target.x, target.z) + 0.05
	game.player.global_position = target
	game.player.hp = 15000.0
	var start_at := target + Vector3(1.5, 0, 11)
	if AsterAudioCatalog.WINGS.has(kind):
		start_at.y += 4.2
	var bug: AsterBug = game.assault.spawn_enemy(start_at, kind)
	if bug != null:
		bug._voice_left = 0.45
		bug.awards_kill = false
		if kind == AsterBug.Kind.TRANSPORTER:
			game.assault.spawn_enemy(start_at - Vector3.UP * 4.2)
	_view(target + Vector3(5, 3.2, -3.2), start_at + Vector3.UP * 0.25)

func _swarm(count: int, center: Vector3) -> void:
	_view(center + Vector3(7, 4.2, -8), center + Vector3(0, 0, 5))
	for index in count:
		var at := center + Vector3((index % 8) * 1.55 - 5.4, 0, (index / 8) * 2.5)
		var bug: AsterBug = game.assault.spawn_enemy(at, AsterBug.Kind.GROUND)
		if bug != null:
			bug.set_entry_path(PackedVector3Array([at + Vector3.LEFT * 2.0, at + Vector3.FORWARD * 4.5]))

func _ram(token: int) -> void:
	var gate: AsterStructure = game.gate
	game.player.alive = false
	_view(gate.global_position + Vector3(4.5, 2.8, 8.5), gate.global_position + Vector3.UP)
	gate.toggle_gate()
	if not await _wait(1.2, token):
		return
	var warrior: AsterBug = game.assault.spawn_enemy(Vector3(0.85, 0.045, 16.5), AsterBug.Kind.RAM)
	warrior._voice_left = 0.45

func _wall(token: int) -> void:
	var wall: AsterStructure = game.walls[2]
	_view(wall.global_position + Vector3(3.2, 2.9, 6.1), wall.global_position + Vector3.UP * 1.1)
	if not await _wait(0.65, token):
		return
	wall.damage(wall.max_hp * 0.49, INF)
	if await _wait(1.8, token):
		wall.damage(wall.max_hp, INF)

func _gate(token: int) -> void:
	var gate: AsterStructure = game.gate
	_view(gate.global_position + Vector3(1.3, 2.1, -6.2), gate.global_position + Vector3.UP)
	if not await _wait(0.65, token):
		return
	gate.toggle_gate()
	if await _wait(3.4, token):
		gate.toggle_gate()

func _clear_targets(count: int, siege: bool) -> void:
	var ground_cap: int = game.assault.ground_cap()
	for index in count:
		var flying := index >= ground_cap if siege else index >= count - 4
		var slot := index - ground_cap if flying and siege else index
		var lane := slot % 18
		var row := floori(float(slot) / 18.0)
		var angle := lerpf(-0.99, 0.99, (lane + 0.5) / 18.0)
		var radius := (15.8 if siege else 35.0) + row * 4.1
		var at := Vector3(sin(angle) * radius, 6.8 + row * 0.9 if flying else 0.06,
			AsterTerrain.FRONT_Z + cos(angle) * radius * 0.84 + 4.35)
		var kind: AsterBug.Kind = MIXED_AIR[slot % MIXED_AIR.size()] if flying else MIXED_GROUND[slot % MIXED_GROUND.size()]
		if siege:
			if index == ground_cap - 1:
				kind = AsterBug.Kind.SUPER_TANK
			var bug: AsterBug = game.assault.spawn_enemy(at, kind)
			if bug != null:
				bug.hp = maxf(bug.hp, 6000.0)
		else:
			_held_enemy(at, AsterBug.Kind.FLYER if flying else AsterBug.Kind.GROUND)

func _held_enemy(at: Vector3, kind: AsterBug.Kind) -> void:
	var bug: AsterBug = game.assault.spawn_enemy(at, kind)
	if bug:
		bug.set_physics_process(false)
		bug.hp = 15000.0

func _siege() -> void:
	_view(Vector3(2, 6.8, AsterTerrain.FRONT_Z - 2.8), Vector3(0, 2, AsterTerrain.FRONT_Z + 20))
	for wall: AsterStructure in game.walls + [game.core]:
		wall.max_hp = 30000.0
		wall.hp = 30000.0
	game.player.hp = 30000.0
	_clear_targets(game.assault.active_cap(), true)
	for index in game.ammo_fleet.drones.size():
		var mount: AsterTurret = game.turrets[index]
		mount.rounds = mini(mount.rounds, roundi(mount.capacity() * 0.25))
		game.ammo_fleet.drones[index].dispatch(mount)
	for index in game.engineering.robots.size():
		var wall: AsterStructure = game.walls[index]
		wall.damage(wall.max_hp * 0.25, INF)
	game.barrage.start(game.combat_points)
	status_changed.emit(summary())

func _view(at: Vector3, target: Vector3) -> void:
	_camera.global_position = at
	_camera.look_at(target, Vector3.UP)
	_camera.make_current()

func _wait(seconds: float, token: int) -> bool:
	await get_tree().create_timer(seconds).timeout
	return token == _token
