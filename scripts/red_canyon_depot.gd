class_name AsterRedCanyonDepot
extends RefCounted

# Keep the front loading ledge clear for the two cartons handled by the
# quartermaster. R5 room meshes and their collision data share map axes.
const EAST_RECESS := .58

const ISSUE_ZONE := AABB(Vector3(-0.04, 6.98, -12.27), Vector3(3.20, 1.78, 5.43))

var _warehouse: AsterSupply
var _visuals: Dictionary[String, Node3D]
var _collisions: Dictionary[String, CollisionShape3D]

# The capacity links extend in mirrored pairs across the two mounting rails.
# Their geometry and the physical stock display share the portal's local frame.
const Hardware := preload("res://scripts/hardware_mesh.gd")
const STEEL := Color("63717a")
const GRAPHITE := Color("262c30")
const ARMOR := Color("ad957c")
const LIGHT := Color("ffa1472a")
const SEGMENTS := 16
var _links: MultiMesh
var _rail_shapes: Array[CollisionShape3D] = []
var _meter: MultiMesh
var _reading: Label3D
var _revision := -1


func _line(parent: Node3D, name: String, mesh: ArrayMesh, count: int, step: float) -> MultiMesh:
	var row := MultiMeshInstance3D.new()
	row.name = name
	var parts := MultiMesh.new()
	parts.transform_format = MultiMesh.TRANSFORM_3D
	parts.mesh = mesh
	parts.instance_count = count
	if step != 0.:
		for i in count:
			parts.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3.RIGHT*step*i))
	row.multimesh = parts
	parent.add_child(row)
	return parts


func _mount(portal: Node3D) -> void:
	var panel := MeshInstance3D.new()
	panel.name = "DepotInventory"
	panel.position = Vector3(1.56,10.52,-6.45)
	var kit := Hardware.new()
	kit.close_back = true
	# Seat the plinth on the R5 cap. The window band stays above the hood.
	kit.plate(Vector3(0,.045,0),Vector3(5.58,.11,.44),GRAPHITE,.026)
	kit.plate(Vector3(0,.263,0),Vector3(3.14,.47,.374),STEEL,.098)
	kit.plate(Vector3(0,.267,.195),Vector3(2.94,.35,.052),GRAPHITE,.052)
	kit.plate(Vector3(0,.497,.037),Vector3(2.99,.062,.5),ARMOR,.021)
	kit.plate(Vector3(0,.465,.271),Vector3(2.81,.029,.054),GRAPHITE,.01)
	# Three rounds repeat the embossed ammunition mark at the counter.
	for i in 3:
		var x := -1.329+i*.078
		kit.plate(Vector3(x,.252,.225),Vector3(.059,.133,.018),ARMOR,.011)
		kit.plate(Vector3(x,.339,.225),Vector3(.039,.062,.018),ARMOR,.021)
		kit.plate(Vector3(x,.177,.225),Vector3(.064,.021,.018),ARMOR,.006)
	for i in SEGMENTS:
		kit.plate(Vector3(.048+.084*i,.264,.224),Vector3(.071,.178,.014),STEEL,.012,.17)
	for side: float in [-1.,1.]:
		kit.plate(Vector3(side*2.15,.124,.006),Vector3(1.18,.065,.329),STEEL,.021)
		kit.plate(Vector3(side*1.52,.252,.065),Vector3(.122,.38,.284),ARMOR,.036)
		for y: float in [.131,.378]:
			kit.plate(Vector3(side*1.52,y,.213),Vector3(.049,.049,.015),GRAPHITE,.02,PI*.25)
			kit.plate(Vector3(side*1.52,y,.222),Vector3(.027,.027,.009),STEEL,.01)
	panel.mesh = kit.finish()
	portal.add_child(panel)
	var housing := AsterArt.collider(panel,Vector3(3.14,.52,.436),Vector3(0,.26,.02),AsterArt.SOLID)
	housing.set_meta(AsterArt.FOOTSTEP_SURFACE,&"metal")
	for side: float in [-1.,1.]:
		var sill := CollisionShape3D.new()
		var base := BoxShape3D.new()
		base.size = Vector3(1.22,.156,.43)
		sill.shape = base
		sill.position = Vector3(side*2.18,-.182,-.02)
		housing.add_child(sill)
		var rail := CollisionShape3D.new()
		rail.shape = BoxShape3D.new()
		housing.add_child(rail)
		_rail_shapes.append(rail)
	_reading = AsterArt.lettering(panel,"",Vector3(-.598,.267,.228),48,AsterUI.INK)
	_reading.pixel_size = .0032
	_reading.outline_size = 0
	var lamp := Hardware.new()
	lamp.plate(Vector3(.048,.264,.234),Vector3(.055,.159,.012),LIGHT,.008,.17)
	_meter = _line(panel,"Stock",lamp.finish(),SEGMENTS,.084)
	var link := Hardware.new()
	link.close_back = true
	link.plate(Vector3(0,.286,0),Vector3(.212,.306,.31),GRAPHITE,.043)
	link.plate(Vector3(0,.305,.078),Vector3(.183,.314,.204),ARMOR,.043)
	link.plate(Vector3(0,.28,.181),Vector3(.122,.158,.019),STEEL,.026)
	link.plate(Vector3(0,.31,.194),Vector3(.089,.043,.012),LIGHT,.01)
	link.plate(Vector3(0,.247,.194),Vector3(.074,.022,.012),GRAPHITE,.007)
	_links = _line(panel,"Capacity",link.finish(),AsterTuning.MAX_LEVEL*2,0.)
	for i in _links.instance_count:
		var side := 1. if i%2 else -1.
		_links.set_instance_transform(i,Transform3D(Basis.IDENTITY,Vector3.RIGHT*side*(1.71+floorf(i*.5)*.229)))


func update_stock() -> void:
	if _meter == null or _revision == _warehouse.stock_revision:
		return
	_revision = _warehouse.stock_revision
	var fill := _warehouse.fill_fraction()
	_meter.visible_instance_count = roundi(SEGMENTS*fill)
	_reading.text = "ЗАПАС  %d%%" % roundi(fill*100.)


func bind(warehouse: AsterSupply, visuals: Dictionary[String, Node3D],
		collisions: Dictionary[String, CollisionShape3D]) -> void:
	if _warehouse != warehouse:
		if _warehouse != null:
			_warehouse.upgraded.disconnect(_on_upgraded)
		_warehouse = warehouse
		_warehouse.upgraded.connect(_on_upgraded)
	_visuals = visuals
	_collisions = collisions
	for rank in [2,4]:
		var cassette := "R5Depot_C%d_Carousel" % rank
		var shape := "R5Depot_Physics_Rank%d" % rank
		if _visuals.has(cassette):
			_visuals[cassette].position.x = EAST_RECESS
		if _collisions.has(shape):
			_collisions[shape].position.x = EAST_RECESS
	if _meter == null and _visuals.has("R5Depot_Portal"):
		_mount(_visuals["R5Depot_Portal"])
	refresh()


func refresh() -> void:
	var capacity := _warehouse.upgrade_level(AsterSupply.Path.CAPACITY)
	var price := _warehouse.upgrade_level(AsterSupply.Path.PRICE)
	var automation := _warehouse.upgrade_level(AsterSupply.Path.AUTOMATION)
	if _meter != null:
		_links.visible_instance_count = 2*capacity
		for i in _rail_shapes.size():
			var rail := _rail_shapes[i]
			rail.disabled = capacity == 0
			if capacity:
				var width := .229*capacity
				(rail.shape as BoxShape3D).size = Vector3(width,.304,.35)
				rail.position = Vector3((2*i-1)*(1.595+width*.5),.049,0.)
		_revision = -1
		update_stock()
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
