class_name AsterEngineer
extends CharacterBody3D

signal destroyed(robot: AsterEngineer)

const RB = AsterEngineeringTuning.Robot
const Config := preload("res://scripts/fleet_config.gd")
const Models := preload("res://scripts/fleet_models.gd")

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
var _boom: Node3D
var _claw: Node3D
var _work_left := 0.0
var _reach := 0.0
var _stuck := 0.0

static func build_model(parent: Node3D) -> Node3D:
	var model := Node3D.new()
	parent.add_child(model)
	var rig := Models.build(model, Models.Kind.KSM)
	rig.position.y = .48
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
	AsterOperatorSurface.engineer(_operator)
	var rig := _operator.get_child(0) as Node3D
	_boom = rig.get_node("Boom")
	_claw = _boom.get_node("Claw")
	Models.bind(rig, Models.Kind.KSM, tuning)
	tuning.upgraded.connect(_upgrade)

func _upgrade(path: int, level: int) -> void:
	if hp <= 0:
		return
	if path == RB.HP:
		var updated := _tuning.stat(RB.HP)
		hp += updated - max_hp
		max_hp = updated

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
	var previous := hp
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, _tuning.stat(RB.ARMOR), penetration))
	if hp < previous:
		_game.machine_audio.damage(self, hp == 0.0)
	if hp == 0.0:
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


func tick(delta: float) -> void:
	if hp <= 0.0:
		return
	_reach = move_toward(_reach, 1.0 if working else 0.0, delta * 4.0)
	_boom.rotation.x = -.87 * _reach
	_claw.rotation.x = .99 * _reach
	_operator.position.y = .29 * _reach
	working = false
	if _step < _route.size():
		_follow_path(delta)
		return
	if is_instance_valid(assignment) and _game.engineering.in_work_range(self, assignment):
		var rate: float = _game.balance.engineer_work if assignment is AsterTurretSite else _tuning.stat(RB.REPAIR)
		working = _game.engineering.work(assignment, rate * delta, false)
		if working:
			var contact: Vector3 = _game.engineering.work_contact(self, assignment)
			var direction := contact - global_position
			if AsterArt.horizontal(direction).length_squared() > .001:
				rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), delta * 6.0)
			_work_left -= delta
			if _work_left <= 0.0:
				_work_left = 0.26
				_game.effects.repair_beam(_claw.to_global(Vector3(0, -.16, .594)), contact)
	elif servicing and global_position.distance_squared_to(_game.engineering._parking_spot(parking_slot)) < .25:
		repair(_game.engineering.station_tuning.stat(AsterEngineeringTuning.Station.HEAL) * delta)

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
