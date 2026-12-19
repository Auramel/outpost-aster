class_name AsterRedCanyonDepot
extends RefCounted

const ISSUE_ZONE := AABB(Vector3(-0.04, 6.98, -12.27), Vector3(3.20, 1.78, 5.43))

var _warehouse: AsterSupply
var _visuals: Dictionary[String, Node3D]
var _collisions: Dictionary[String, CollisionShape3D]


func bind(warehouse: AsterSupply, visuals: Dictionary[String, Node3D],
		collisions: Dictionary[String, CollisionShape3D]) -> void:
	if _warehouse != warehouse:
		if _warehouse != null:
			_warehouse.upgraded.disconnect(_on_upgraded)
		_warehouse = warehouse
		_warehouse.upgraded.connect(_on_upgraded)
	_visuals = visuals
	_collisions = collisions
	refresh()


func refresh() -> void:
	var capacity := _warehouse.upgrade_level(AsterSupply.Path.CAPACITY)
	var price := _warehouse.upgrade_level(AsterSupply.Path.PRICE)
	var automation := _warehouse.upgrade_level(AsterSupply.Path.AUTOMATION)
	for source_name: String in _visuals:
		_visuals[source_name].visible = is_enabled(source_name, capacity, price, automation)
	for source_name: String in _collisions:
		_collisions[source_name].disabled = not is_enabled(source_name, capacity, price, automation)


func _on_upgraded(_path: int, _level: int) -> void:
	# Change the visible meshes and their physics together, outside the upgrade tick.
	refresh.call_deferred()


static func refill(feet_global: Vector3, map_root: Node3D, warehouse: AsterSupply,
		reserve: int, capacity: int, kind := AsterSupply.Ammo.RIFLE) -> int:
	if reserve >= capacity or not is_instance_valid(warehouse) or not is_instance_valid(map_root):
		return reserve
	if not ISSUE_ZONE.has_point(map_root.to_local(feet_global)):
		return reserve
	return reserve + warehouse.take(kind, capacity - reserve)


# Keys use the authored GLB names, including the names of the source collision meshes.
static func is_enabled(node_name: String, capacity_rank: int, price_rank: int, auto_rank: int) -> bool:
	if not node_name.begins_with("R5Depot_"):
		return true
	if node_name == "R5Depot_A1_Automation" or node_name == "R5Depot_Physics_Automation":
		return auto_rank >= 1
	if node_name.begins_with("R5Depot_Physics_Rank"):
		return capacity_rank >= node_name.trim_prefix("R5Depot_Physics_Rank").to_int()
	var tag := node_name.get_slice("_", 1)
	if tag.length() != 2 or not tag.substr(1).is_valid_int():
		return true
	if tag.begins_with("C"):
		return capacity_rank >= tag.substr(1).to_int()
	if tag.begins_with("D"):
		return price_rank >= tag.substr(1).to_int()
	return true
