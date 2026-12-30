class_name AsterOutpost
extends Node3D

signal passenger_changed

# R4 ward, measured from the first treatment aisle behind the courtyard portal.
const HOSPITAL_INTERIOR := AABB(Vector3(-2.55, -.10, -7.30), Vector3(6.44, 2.22, 7.98))
const WAREHOUSE_LANDING := Vector3(0, 8.53, -2.80)
const WAREHOUSE_CLEARANCE := Vector3(3.35, 3.40, 1.29)
const DEPOT_COLLISIONS := [
	"R5Depot_Physics_Floor", "R5Depot_Physics_Shell", "R5Depot_Physics_Counter",
	"R5Depot_Physics_Core", "R5Depot_Physics_Carriers", "R5Depot_Physics_Rank1",
	"R5Depot_Physics_Rank2", "R5Depot_Physics_Rank3", "R5Depot_Physics_Rank4",
	"R5Depot_Physics_Rank5", "R5Depot_Physics_Automation",
]
const DEFENSE_POSITIONS := preload("res://assets/art/models/red_canyon/Positions.json")
# Main wall slots are numbered 1–7. Both bridge sockets rest on the inner gate.
const MAIN_LINE := {
	"THRESHER_09": 1, "STINGER_02": 2, "THRESHER_07": 3,
	"STINGER_01": 4, "STINGER_04": 4,
	"THRESHER_08": 5, "STINGER_03": 6, "THRESHER_10": 7,
}
# Remote maintenance contacts on the accessible side of the works.
const SERVICE_POINTS := {
	"STINGER_01": Vector3(-1.35, 7.132, -2),
	"STINGER_04": Vector3(1.35, 7.132, -2),
	"STINGER_02": Vector3(-3, 7.02, -2),
	"STINGER_03": Vector3(3, 7.132, -2),
	"DRAGONFLY_03": Vector3(-8, 7.02, -1),
	"DRAGONFLY_04": Vector3(-11, 7.02, -1),
	"DRAGONFLY_05": Vector3(6, 7.02, -4),
	"DRAGONFLY_06": Vector3(24, 7.02, -5),
	"DRAGONFLY_07": Vector3(14, 7.02, -3),
	"DRAGONFLY_08": Vector3(-8, 7.02, -3.6),
	"DRAGONFLY_09": Vector3(16.64, AsterCommandLift.FLOOR_Y, 7.30),
	"BULBA_01": Vector3(-4, 7.02, -3.8),
	"BULBA_02": Vector3(-2, 7.02, -5),
	"BULBA_03": Vector3(5, 7.02, -5),
	"BULBA_04": Vector3(11, 7.02, -5),
	"THRESHER_07": Vector3(-5, 7.02, -2),
	"THRESHER_08": Vector3(8, 7.02, -1),
	"THRESHER_09": Vector3(-10, 7.02, -3),
	"THRESHER_10": Vector3(12, 7.02, -3),
	"DREADNOUGHT_01": Vector3(10.3, AsterCommandLift.FLOOR_Y, 5.85),
	"DREADNOUGHT_02": Vector3(23.0, AsterCommandLift.FLOOR_Y, 5.85),
}
const TERMINAL_TITLES := ["Боевой терминал", "Терминал базы", "Терминал командира"]

@export var balance: AsterBalance

var walls: Array[AsterStructure] = []
var turrets: Array[AsterTurret] = []
var turret_sites: Array[AsterTurretSite] = []
var active_sites: Array[AsterTurretSite] = []
var dreadnoughts: Array[AsterDreadnought] = []
var turret_tuning: AsterTurretTuning
var turret_tunings: Array[AsterTurretTuning] = []
var drone_tuning: AsterDroneTuning
var fortification_tuning: AsterFortificationTuning
var warehouse: AsterSupply
var core: AsterStructure
var gate: AsterStructure
var outer_gate: AsterStructure
var entry_gates: Array[AsterStructure] = []
var command_lift := AsterCommandLift.new()
var supply := Node3D.new()
var depot := AsterRedCanyonDepot.new()
var weapon_rack := preload("res://scripts/weapon_rack.gd").new()
var tuning_terminal := Node3D.new()
var terminals: Array[Node3D] = [tuning_terminal, Node3D.new(), Node3D.new()]
var _command_screens: Array[AsterCommandDisplay] = []
var _command_atlas := SubViewport.new()
var _command_screen_left := 0.0
var field_hospital := Node3D.new()
var daylight := AsterDaylight.new()
var nests := PackedVector3Array()

func _build_map() -> void:
	warehouse = AsterSupply.new(balance)
	fortification_tuning = AsterFortificationTuning.new(balance)
	for type in range(AsterTurretTuning.TITLES.size()):
		turret_tunings.append(AsterTurretTuning.new(balance, type))
	drone_tuning = AsterDroneTuning.new(balance)
	turret_tuning = turret_tunings[AsterTurretTuning.Type.THRESHER]
	add_child(daylight)
	nests = AsterTerrain.build(self)
	add_child(command_lift)
	command_lift.build()
	_build_base()
	AsterCanyonFloodlights.install(self)
	daylight.bind_fixtures(self)

func _build_base() -> void:
	core = AsterStructure.new()
	core.position = AsterTerrain.BUNKER_GATE
	core.authored_section = "BunkerSeal"
	add_child(core)
	core.setup(balance, "Гермозатвор бункера")
	core.setup_fortification(fortification_tuning)
	for slot in range(1, 8):
		var wall := AsterStructure.new()
		var is_gate := slot == 4
		var direction := Vector3.BACK
		if is_gate:
			wall.name = "InnerGate"
			wall.position = AsterCanyonEntry.anchor(false)
		else:
			wall.name = "MainWall%02d" % slot
			wall.authored_section = wall.name
			wall.position = AsterRedCanyon.authored(AsterCanyonFortress.MAIN_BAY_CONTACTS[slot])
			wall.ceiling = (13.484 if slot < 4 else 10.184) * AsterRedCanyon.SOURCE_SCALE
			direction = Vector3.BACK.rotated(Vector3.UP, AsterCanyonFortress.MAIN_BAY_HEADINGS[slot])
		add_child(wall)
		var label := "Внутренние ворота" if is_gate else "Секция Ю-%02d" % slot
		wall.setup(balance, label, direction, is_gate)
		wall.setup_fortification(fortification_tuning)
		walls.append(wall)
		if is_gate:
			gate = wall
	_build_defenses()
	_build_outer_gate()
	_build_supply()
	command_lift.room.mount_stations(self)
	_build_field_hospital()

func _build_defenses() -> void:
	var positions: Array = DEFENSE_POSITIONS.data.duplicate()
	positions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.id < b.id if a.tier == b.tier else a.tier < b.tier)
	var counts := PackedInt32Array([0, 0, 0, 0])
	for mount: Dictionary in positions:
		var id: String = mount.id
		var point: Array = mount.godot_m
		var at := Vector3(point[0], point[1], point[2])
		var kind := (int(mount.tier) - 1) as AsterTurretTuning.Type
		var ordinal := id.get_slice("_", 1).to_int()
		var wall: AsterStructure
		if MAIN_LINE.has(id):
			wall = walls[MAIN_LINE[id] - 1]
		elif kind == AsterTurretTuning.Type.THRESHER:
			if mount.has("outwork"):
				wall = get_node(NodePath(mount.outwork)) as AsterStructure
			else:
				wall = _build_outwork(ordinal - 1, mount.wall_contact_m)
			wall.add_outwork_bearing(at)
		elif mount.has("foundation_m"):
			var post := AsterCanyonFortress.add_post($RedCanyonFortress, id, at)
			AsterTerrain._rock_collision(post, AsterArt.SOLID, &"metal")
		var site := AsterTurretSite.new()
		site.name = id
		site.position = at
		add_child(site)
		site.setup(balance, kind, ordinal, turret_sites.size(), wall, false,
			SERVICE_POINTS.get(id, Vector3.INF), fortification_tuning)
		site.finished.connect(_install_turret)
		site.state_changed.connect(_track_construction)
		turret_sites.append(site)
		# The two authored roof mounts are ordered in the construction terminal.
		if kind == AsterTurretTuning.Type.DREADNOUGHT:
			continue
		var installed: bool = mount.installed
		if kind < balance.initial_turrets.size():
			installed = counts[kind] < balance.initial_turrets[kind]
		counts[kind] += 1
		if installed:
			_install_turret(site)

func _build_outwork(index: int, contact: Array) -> AsterStructure:
	var wall := AsterStructure.new()
	wall.name = "Outwork%02d" % AsterCanyonFortress.THRESHER_BAYS[index]
	wall.authored_section = wall.name
	# The combat contact stays on the outer face, independent of the gun socket.
	wall.position = Vector3(contact[0], contact[1], contact[2])
	wall.ceiling = 2.444
	add_child(wall)
	var outward := Vector3.BACK.rotated(Vector3.UP, AsterCanyonFortress.THRESHER_HEADINGS[index])
	wall.setup(balance, "Внешняя секция %02d" % (index + 1), outward, false, false, false, true)
	wall.setup_fortification(fortification_tuning)
	walls.append(wall)
	return wall

func _build_outer_gate() -> void:
	outer_gate = AsterStructure.new()
	outer_gate.name = "OuterGate"
	outer_gate.position = AsterCanyonEntry.anchor(true)
	add_child(outer_gate)
	outer_gate.setup(balance, "Наружные ворота", Vector3.BACK, true, false, false, true)
	outer_gate.setup_fortification(fortification_tuning)
	walls.append(outer_gate)
	entry_gates.assign([outer_gate, gate])

func _track_construction(site: AsterTurretSite) -> void:
	if site.building:
		active_sites.append(site)
	else:
		active_sites.erase(site)

func _install_turret(site: AsterTurretSite) -> void:
	if site.type == AsterTurretTuning.Type.DREADNOUGHT:
		var artillery := AsterDreadnought.new()
		artillery.name = String(site.name) + "_Installed"
		artillery.ordinal = site.ordinal
		artillery.position = site.position
		add_child(artillery)
		artillery.setup(self, turret_tunings[site.type])
		dreadnoughts.append(artillery)
		site.dreadnought = artillery
		artillery.fault.terminal = site.get_node("ServicePoint")
		var service := site.get_node("ServicePoint") as CollisionObject3D
		service.set_deferred(&"collision_layer", 0)
		daylight.add_fixtures(artillery)
		return
	var turret := AsterTurret.new()
	turret.name = String(site.name) + "_Installed"
	turret.position = site.position
	add_child(turret)
	turret.site = site
	turret.setup(self, site.title, site.wall, site.direct_ramp, turret_tunings[site.type])
	if site.progress >= 1.0:
		turret.hp = maxf(1.0, site.hp)
	turrets.append(turret)
	site.turret = turret
	if site.progress >= 1.0:
		daylight.add_fixtures(turret)

func _build_supply() -> void:
	supply.name = "Supply"
	supply.position = Vector3(1.56, 7.02, -7.193)
	add_child(supply)
	var visuals: Dictionary[String, Node3D] = {}
	for part in get_node("RedCanyonFortress/R5").get_children():
		if part is MeshInstance3D and part.name.begins_with("R5Depot_"):
			visuals[String(part.name)] = part
	var collisions: Dictionary[String, CollisionShape3D] = {}
	for key in DEPOT_COLLISIONS:
		var is_counter_or_shell: bool = key in ["R5Depot_Physics_Counter", "R5Depot_Physics_Shell"]
		var target := supply if is_counter_or_shell else null
		var surface := &"concrete" if key.ends_with("_Floor") or key.ends_with("_Shell") else &"metal"
		var body := AsterCanyonFortress.add_r5_collision(supply, key, surface, target)
		collisions[key] = body.get_child(0) as CollisionShape3D
	depot.bind(warehouse, visuals, collisions)
	weapon_rack.mount(self)

func path_past_warehouse(from: Vector3, destination: Vector3) -> Vector3:
	var middle := supply.global_position
	var bypass := AABB(middle - WAREHOUSE_CLEARANCE, WAREHOUSE_CLEARANCE * 2.0)
	if from.z <= bypass.position.z or bypass.intersects_segment(from, destination) == null:
		return destination
	var direction := -1.0 if from.x < middle.x else 1.0
	var lane := middle.x + direction * (WAREHOUSE_CLEARANCE.x + 0.27)
	var z := bypass.end.z + 0.26 if absf(from.x - middle.x) < WAREHOUSE_CLEARANCE.x else bypass.position.z - 0.34
	return Vector3(lane, from.y, z)

func _build_field_hospital() -> void:
	field_hospital.name = "FieldHospital"
	field_hospital.position = Vector3(-7.64, 7.02, -7.12)
	add_child(field_hospital)
