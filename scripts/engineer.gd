class_name AsterEngineer
extends CharacterBody3D

signal destroyed(robot: AsterEngineer)

const RB = AsterEngineeringTuning.Robot
const MODULES := [&"turret_platform", &"stinger_barrel", &"turret_emitters", &"turret_cartridge", &"bulba_head"]
const MODULE_LOCATIONS := [Vector3(0, 0.01, 0.06), Vector3(-0.26, 0.54, -0.23),
	Vector3(0.24, 0.54, -0.22), Vector3(0, 0.41, 0.36), Vector3(0, 0.68, 0.12)]
const MODULE_SCALES := [Vector3(0.30, 0.10, 0.16), Vector3(0.20, 0.21, 0.19),
	Vector3(0.18, 0.22, 0.20), Vector3(0.69, 0.69, 0.72), Vector3(0.56, 0.35, 0.55)]

var number: int
var parking_slot: int
var title: String
var hp: float
var max_hp: float
var assignment: Node3D
var servicing := false
var working := false
var _game: Node
var _tuning: AsterEngineeringTuning
var _route := PackedVector3Array()
var _step := 0
var _operator: Node3D
var _upgrade_parts: Dictionary[int, MeshInstance3D] = {}
var _work_left := 0.0
var _rotors: Array[Node3D] = []
var _stuck := 0.0

static func build_model(parent: Node3D) -> Node3D:
	var model := Node3D.new()
	parent.add_child(model)
	AsterModels.attach(model, &"stinger_base", Vector3.UP * 0.035, Vector3(0.36, 0.32, 0.37), false)
	AsterModels.attach(model, &"bulba_head", Vector3(0, 0.50, -0.02), Vector3(0.54, 0.51, 0.58), false)
	AsterModels.attach(model, &"drone", Vector3(0, 0.71, -0.15), Vector3(0.78, 0.48, 0.75), false)
	for side: float in [-1.0, 1.0]:
		AsterModels.attach(model, &"turret_cartridge", Vector3(side * 0.31, 0.17, 0.03), Vector3(0.50, 0.72, 2.30), false)
		AsterArt.box(model, Vector3(.39, .11, .72), Vector3(side * .39, .61, 0), AsterArt.DARK)
		for end: float in [-1.0, 1.0]:
			var at := Vector3(side * .58, .64, end * .39)
			AsterArt.primitive(model, "cylinder", Vector3(.34, .11, .34), at, AsterArt.METAL)
			var rotor := Node3D.new()
			rotor.name = "Rotor"
			rotor.position = at + Vector3.UP * .079
			model.add_child(rotor, true)
			AsterArt.box(rotor, Vector3(.51, .019, .043), Vector3.ZERO, AsterArt.PALE, false)
			AsterArt.box(rotor, Vector3(.043, .019, .51), Vector3.ZERO, AsterArt.DARK)
	return model

func setup(game: Node, tuning: AsterEngineeringTuning, id: int) -> void:
	_game = game
	_tuning = tuning
	number = id
	title = "КСМ-%02d" % number
	max_hp = tuning.stat(RB.HP)
	hp = max_hp
	collision_layer = AsterArt.ENGINEER | AsterArt.TARGET
	collision_mask = AsterArt.SOLID | AsterArt.ACCESS
	motion_mode = MOTION_MODE_FLOATING
	set_meta(&"target", self)
	add_to_group(&"wall_occupants")
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.71, 0.62, 0.76)
	var body := CollisionShape3D.new()
	body.shape = shape
	body.position.y = 0.32
	add_child(body)
	_operator = build_model(self)
	for part in _operator.get_children():
		if String(part.name).begins_with("Rotor"):
			_rotors.append(part)
	var tag := AsterArt.lettering(self, title, Vector3.UP * 0.97, 24, AsterArt.CYAN, true)
	tag.visibility_range_end = 8.5
	tuning.upgraded.connect(_upgrade)
	tuning.visual_rank_changed.connect(_show_upgrade)
	for path in range(tuning.path_count()):
		var rank := tuning.visual_rank(path)
		if rank > 0.0:
			_show_upgrade(path, rank)

func _upgrade(path: int, level: int) -> void:
	if hp <= 0:
		return
	if path == RB.HP:
		var updated := _tuning.stat(RB.HP)
		hp += updated - max_hp
		max_hp = updated

func _show_upgrade(path: int, rank: float) -> void:
	if hp <= 0.0:
		return
	if not _upgrade_parts.has(path):
		_upgrade_parts[path] = AsterModels.attach(_operator, MODULES[path], MODULE_LOCATIONS[path], MODULE_SCALES[path], false)
	var installed := lerpf(0.78, 1.16, rank / AsterTuning.MAX_LEVEL)
	_upgrade_parts[path].scale = MODULE_SCALES[path] * lerpf(0.27, installed, smoothstep(0.0, 1.0, rank))

func set_task(target: Node3D, service: bool, route: PackedVector3Array) -> void:
	assignment = target
	servicing = service
	_route = route
	_step = 0
	_stuck = 0.0
	working = false

func damage(amount: float, penetration := 0.0) -> void:
	if hp <= 0.0 or amount <= 0.0:
		return
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, _tuning.stat(RB.ARMOR), penetration))
	if hp == 0.0:
		_game.sound.end_motion(AsterSound.emitter_key(self))
		_game.sound.end_motion(AsterSound.emitter_key(self, 1))
		_game.sound.emit_event(&"machine_break", attack_position(), 1.0, 1.0, Vector3.ZERO, self)
		set_deferred(&"collision_layer", 0)
		remove_from_group(&"wall_occupants")
		destroyed.emit(self)
		queue_free()

func repair(amount: float) -> bool:
	if hp <= 0.0 or hp >= max_hp or amount <= 0.0:
		return false
	hp = minf(max_hp, hp + amount)
	return true

func closest_point(point: Vector3) -> Vector3:
	var local := to_local(point).clamp(Vector3(-0.35, 0.08, -0.38), Vector3(0.35, 0.72, 0.38))
	return to_global(local)

func attack_position() -> Vector3:
	return global_position + Vector3.UP * 0.48

var _audible_flight := false

func tick(delta: float) -> void:
	if hp <= 0.0:
		return
	var flying := is_traveling() or working or global_position.distance_squared_to(_game.engineering._parking_spot(parking_slot)) > .05
	if flying != _audible_flight:
		_audible_flight = flying
		_game.sound.emit_event(&"drone_depart" if flying else &"drone_land", attack_position(), 0.85, 0.79, Vector3.ZERO, self)
		if not flying:
			_game.sound.end_motion(AsterSound.emitter_key(self))
	if flying:
		var load := clampf(velocity.length() / 10.0, 0.0, 1.0)
		_game.sound.motion(&"engineer_flight", AsterSound.emitter_key(self), attack_position(), 0.60 + load * 0.40, 0.91 + load * 0.18, velocity)
	for rotor in _rotors:
		if flying:
			rotor.rotate_y(delta * 22.0)
	working = false
	if _step < _route.size():
		_follow_path(delta)
		return
	if is_instance_valid(assignment) and _game.engineering.in_work_range(self, assignment):
		var rate: float = _game.balance.engineer_work if assignment is AsterTurretSite else _tuning.stat(RB.REPAIR)
		working = _game.engineering.work(assignment, rate * delta, false)
		if working:
			_game.sound.mechanism(&"engineer_tool", self, 1, attack_position(), 0.80)
			_work_left -= delta
			if _work_left <= 0.0:
				_work_left = 0.26
				_game.effects.repair_beam(attack_position(), _game.engineering.work_contact(self, assignment))
	elif servicing and global_position.distance_squared_to(_game.engineering._parking_spot(parking_slot)) < .25:
		if repair(_game.engineering.station_tuning.stat(AsterEngineeringTuning.Station.HEAL) * delta):
			_game.sound.mechanism(&"engineer_tool", self, 1, attack_position(), 0.45, 0.82)

func _follow_path(delta: float) -> void:
	var direction := _route[_step] - global_position
	var tolerance := .035 if _step == _route.size() - 1 else .18
	if direction.length_squared() < tolerance * tolerance:
		_step += 1
		velocity = Vector3.ZERO
		return
	velocity = direction.normalized() * minf(_tuning.stat(RB.SPEED), direction.length() / delta)
	if AsterArt.horizontal(velocity).length_squared() > .09:
		rotation.y = rotate_toward(rotation.y, atan2(-velocity.x, -velocity.z), delta * 7.5)
	var previous := global_position
	move_and_slide()
	if (global_position - previous).dot(direction.normalized()) > .005:
		_stuck = 0.0
	else:
		_stuck += delta

func needs_route() -> bool:
	return _stuck > 0.7

func is_traveling() -> bool:
	return _step < _route.size()
