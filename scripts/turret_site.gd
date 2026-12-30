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
var dreadnought: AsterDreadnought
var wall: AsterStructure
var direct_ramp: bool
var service_point: Vector3
var building := false
var progress := 0.0
var hp := 0.0
var max_hp := 0.0
var _balance: AsterBalance
var _fortification: AsterFortificationTuning
var _frame: Node3D
var _assembly: MeshInstance3D
var _assembly_final_height := 0.78
var _target_box: CollisionObject3D

func setup(balance: AsterBalance, kind: AsterTurretTuning.Type, number: int, index: int, owner_wall: AsterStructure, ramp: bool, service: Vector3, fortification: AsterFortificationTuning) -> void:
	_balance = balance
	_fortification = fortification
	_fortification.upgraded.connect(_upgrade_fortification)
	type = kind
	ordinal = number
	slot = index
	wall = owner_wall
	direct_ramp = ramp
	service_point = service
	title = "%s · %d" % [AsterTurretTuning.TITLES[type], ordinal]
	if is_instance_valid(wall):
		wall.destroyed.connect(_support_lost)
	if not service.is_finite():
		return
	var service_origin := Vector3(service.x, maxf(service.y, AsterTerrain.surface_height(service.x, service.z)), service.z)
	var trigger := AsterArt.collider(self, Vector3(0.94, 0.52, 0.76), Vector3.ZERO, AsterArt.SERVICE_POINT, self, true)
	trigger.name = "ServicePoint"
	trigger.global_position = service_origin + Vector3.UP * 0.26

func _make_frame() -> void:
	_frame = Node3D.new()
	if type != Type.DREADNOUGHT:
		var facing := wall.outward if is_instance_valid(wall) else Vector3.BACK
		_frame.rotation.y = atan2(-facing.x, -facing.z)
	add_child(_frame)
	if type == Type.DREADNOUGHT:
		var model := AsterDreadnoughtKit.MODEL.instantiate()
		var ring := model.get_node("FixedRing") as MeshInstance3D
		_assembly = model.get_node("FixedHead") as MeshInstance3D
		for part: MeshInstance3D in [ring, _assembly]:
			AsterTurretMeshes.apply_fortress_finish(part.mesh as ArrayMesh)
			part.owner = null
			part.reparent(_frame, false)
		_assembly.rotation.y = PI
		_assembly_final_height = .72
		model.free()
	else:
		var parts: Array = AsterTurret.MODEL_PARTS[type]
		AsterTurretMeshes.attach(_frame, type, parts[0])
		_assembly_final_height = AsterTurret.HEAD_HEIGHTS[type]
		_assembly = AsterTurretMeshes.attach(_frame, type, parts[1], Vector3.UP * 0.75, Vector3.ONE, false)
	_frame.hide()
	AsterOperatorSurface.turret_base(_frame, type)
	AsterOperatorSurface.equipment(_assembly)
	_target_box = AsterArt.collider(self, Vector3(1.76, 1.30, 1.60), Vector3.UP * 0.65, 0, self, true)

func fortified_health() -> float:
	return AsterTurret.base_health(_balance, type) * _fortification.turret_hp_factor()

func _upgrade_fortification(path: int, _level: int) -> void:
	if building and path == AsterFortificationTuning.branch(AsterFortificationTuning.Kind.TURRET, AsterFortificationTuning.Path.HP):
		_update_health()

func _update_health() -> void:
	var previous := max_hp
	max_hp = fortified_health() * maxf(_balance.construction_initial_hp, progress)
	hp = minf(max_hp, hp + max_hp - previous)

func can_build() -> bool:
	return not is_instance_valid(wall) or wall.supports_turret()

func can_order() -> bool:
	return not building and not is_instance_valid(turret) and not is_instance_valid(dreadnought) and can_build()

func complete_for_test() -> void:
	# A repaired breach cannot become solid while an actor occupies it.
	# Finish this site once, when the wall can actually support the mount.
	if not can_build():
		if not wall.foundation_ready.is_connected(complete_for_test):
			wall.foundation_ready.connect(complete_for_test, CONNECT_ONE_SHOT)
		return
	if can_order():
		begin()
	if building:
		repair(_balance.construction_work[type])
	if is_instance_valid(turret):
		turret.repair(turret.max_hp)
		turret.fill_for_test()
	elif is_instance_valid(dreadnought):
		dreadnought.fill_for_test()

func begin() -> bool:
	if not can_order():
		return false
	if not _frame:
		_make_frame()
	AsterTurretMeshes.request_service(type)
	building = true
	progress = 0.0
	max_hp = fortified_health() * _balance.construction_initial_hp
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
	progress = minf(1.0, progress + amount / _balance.construction_work[type])
	_update_health()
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
	hp = maxf(0.0, hp - AsterDamage.after_armor(amount, _fortification.turret_armor() - _balance.turret_armor, penetration))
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
	_assembly.position.y = lerpf(0.35, _assembly_final_height, progress)

func attack_position() -> Vector3:
	return global_position + Vector3.UP * 0.55

func closest_point(point: Vector3) -> Vector3:
	var local := to_local(point).clamp(Vector3(-0.85, 0, -0.74), Vector3(0.85, 1.3, 0.74))
	return to_global(local)
