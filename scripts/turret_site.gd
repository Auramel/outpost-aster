class_name AsterTurretSite
extends Node3D

signal finished(site: AsterTurretSite)
signal state_changed(site: AsterTurretSite)

const Type = AsterTurretTuning.Type

var type: AsterTurretTuning.Type
var slot: int
var ordinal: int
var title: String
var turret: AsterTurret
var wall: AsterStructure
var direct_ramp: bool
var service_point: Vector3
var building := false
var progress := 0.0
var hp := 0.0
var max_hp := 0.0
var _balance: AsterBalance
var _frame: Node3D
var _assembly: MeshInstance3D
var _target_box: CollisionObject3D

func setup(balance: AsterBalance, kind: AsterTurretTuning.Type, number: int, index: int, owner_wall: AsterStructure, ramp: bool, service: Vector3) -> void:
	_balance = balance
	type = kind
	ordinal = number
	slot = index
	wall = owner_wall
	direct_ramp = ramp
	service_point = service
	title = "%s · %d" % [AsterTurretTuning.TITLES[type], ordinal]
	if is_instance_valid(wall):
		wall.destroyed.connect(_support_lost)
	_frame = Node3D.new()
	add_child(_frame)
	var parts: Array = AsterTurret.MODEL_PARTS[type]
	AsterModels.attach(_frame, parts[0])
	_assembly = AsterModels.attach(_frame, parts[1], Vector3.UP * 0.75, Vector3.ONE, false)
	_frame.hide()
	_target_box = AsterArt.collider(self, Vector3(1.76, 1.30, 1.60), Vector3.UP * 0.65, 0, self, true)
	if not has_manual_access():
		return
	var service_origin := Vector3(service.x, maxf(service.y, AsterTerrain.surface_height(service.x, service.z)), service.z)
	var trigger := AsterArt.collider(self, Vector3(0.94, 0.52, 0.76), Vector3.ZERO, AsterArt.SERVICE_POINT, self, true)
	trigger.name = "ServicePoint"
	trigger.global_position = service_origin + Vector3.UP * 0.26

func has_manual_access() -> bool:
	return not is_instance_valid(wall) or not wall.is_outwork

func can_build() -> bool:
	return not is_instance_valid(wall) or wall.supports_turret()

func begin() -> bool:
	if building or is_instance_valid(turret):
		return false
	building = true
	progress = 0.0
	max_hp = AsterTurret.base_health(_balance, type) * _balance.construction_initial_hp
	hp = max_hp
	_frame.show()
	_target_box.set_deferred(&"collision_layer", AsterArt.TARGET)
	_update_assembly()
	state_changed.emit(self)
	return true

func repair(amount: float) -> bool:
	if is_instance_valid(turret):
		return turret.repair(amount)
	if not building or not can_build() or amount <= 0.0:
		return false
	var before := max_hp
	progress = minf(1.0, progress + amount / _balance.construction_work[type])
	max_hp = AsterTurret.base_health(_balance, type) * maxf(_balance.construction_initial_hp, progress)
	hp = minf(max_hp, hp + max_hp - before)
	_update_assembly()
	if progress >= 1.0:
		building = false
		_frame.hide()
		_target_box.set_deferred(&"collision_layer", 0)
		state_changed.emit(self)
		finished.emit(self)
	return true

func damage(amount: float, penetration := 0.0) -> void:
	if not building or amount <= 0.0:
		return
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, 0.0, penetration))
	if hp <= 0.0:
		_cancel()

func _support_lost(_wall: AsterStructure) -> void:
	if building:
		_cancel()

func _cancel() -> void:
	building = false
	progress = 0.0
	hp = 0.0
	max_hp = 0.0
	_frame.hide()
	_target_box.set_deferred(&"collision_layer", 0)
	state_changed.emit(self)

func _update_assembly() -> void:
	_assembly.visible = progress > 0.10
	_assembly.scale.y = lerpf(0.22, 1.0, progress)
	_assembly.position.y = lerpf(0.35, 0.78, progress)

func attack_position() -> Vector3:
	return global_position + Vector3.UP * 0.55

func closest_point(point: Vector3) -> Vector3:
	var local := to_local(point).clamp(Vector3(-0.85, 0, -0.74), Vector3(0.85, 1.3, 0.74))
	return to_global(local)
