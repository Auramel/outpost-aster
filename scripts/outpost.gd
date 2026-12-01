class_name AsterOutpost
extends Node3D

const HOSPITAL_INTERIOR := AABB(Vector3(-1.10, -0.15, -1.0), Vector3(2.20, 2.05, 2.10))
const WAREHOUSE_LANDING := Vector3(0, 0.020, 2.43)
const WAREHOUSE_CLEARANCE := Vector3(1.96, 2.0, 1.42)
const OBSERVATION_BAYS := [0, 1, 5, 6]
const STINGER_SECTIONS := [3, 1, 5]
const TERMINAL_TITLES := ["Боевой терминал", "Командный терминал", "Командирский терминал"]
const THRESHER_POSITIONS := [-8.0, 8.0, -12.0, 12.0, -4.0, 4.0]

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
var command_lift := AsterCommandLift.new()
var supply := Node3D.new()
var tuning_terminal := Node3D.new()
var terminals: Array[Node3D] = [tuning_terminal, Node3D.new(), Node3D.new()]
var _command_screens: Array[Label3D] = []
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
	var mounts := AsterTerrain.TurretMounts.new()
	nests = AsterTerrain.build(self, mounts)
	add_child(command_lift)
	command_lift.build()
	_build_base(mounts)
	for anchor in AsterTerrain.bastion_anchors():
		var artillery := AsterDreadnought.new()
		artillery.ordinal = dreadnoughts.size() + 1
		artillery.position = anchor + Vector3(0, AsterTerrain.BASTION_DECK, -1.38)
		add_child(artillery)
		artillery.setup(self, turret_tunings[AsterTurretTuning.Type.DREADNOUGHT])
		dreadnoughts.append(artillery)
	daylight.bind_fixtures(self)

func _build_base(mounts: AsterTerrain.TurretMounts) -> void:
	core = AsterStructure.new()
	core.position = AsterTerrain.BUNKER_GATE
	add_child(core)
	core.setup(balance, "Ворота бункера")
	core.setup_fortification(fortification_tuning)
	var section_count := roundi(AsterTerrain.FRONT_HALF_WIDTH * 2.0 / AsterStructure.WALL_LENGTH)
	for slot in range(section_count):
		var lateral := (slot + 0.5) * AsterStructure.WALL_LENGTH - AsterTerrain.FRONT_HALF_WIDTH
		var wall := AsterStructure.new()
		wall.position = Vector3(lateral, 0, AsterTerrain.FRONT_Z)
		add_child(wall)
		var is_gate := slot == 3
		var label := "Ворота периметра" if is_gate else "Секция Ю-%02d" % (slot + 1)
		wall.setup(balance, label, Vector3.BACK, is_gate, is_gate or slot in OBSERVATION_BAYS, slot in [2, 4])
		wall.setup_fortification(fortification_tuning)
		walls.append(wall)
		if is_gate:
			gate = wall
		if slot in [1, 5]:
			AsterTerrain.service_platform(self, wall)
	_build_outworks()
	AsterTerrain.mark_gate(self, gate.global_position)
	_build_supply()
	_build_specialized_defenses(mounts)
	for site in turret_sites:
		if site.ordinal <= balance.initial_turrets[site.type]:
			_install_turret(site)
	_mount_command_terminal()
	_build_field_hospital()

func _build_outworks() -> void:
	for x: float in THRESHER_POSITIONS:
		var wall := AsterStructure.new()
		wall.position = Vector3(x, 0, AsterTerrain.OUTWORK_Z)
		add_child(wall)
		wall.setup(balance, "Внешняя секция %02d" % (walls.size() - 6), Vector3.BACK, false, true, false, true)
		wall.setup_fortification(fortification_tuning)
		walls.append(wall)
		var at := wall.position + Vector3(0, wall.ceiling + AsterStructure.OUTWORK_PLINTH, AsterStructure.TURRET_BAY_Z)
		_add_turret_site(at, Vector3.INF, AsterTurretTuning.Type.THRESHER, wall)
	AsterTerrain.seal_outwork_ends(self)

func _build_specialized_defenses(mounts: AsterTerrain.TurretMounts) -> void:
	for slot in STINGER_SECTIONS:
		var wall := walls[slot]
		var at := wall.position + AsterStructure.STINGER_DECK
		var service := Vector3(.9, 0, 7.70)
		if not wall.is_gate:
			at.z += .52
			service = wall.position + Vector3(0, wall.ceiling, -.92)
		_add_turret_site(at, service, AsterTurretTuning.Type.STINGER, wall)
	for at in mounts.dragonflies:
		var service := Vector3(signf(at.x) * 12.6, 0, 2.10)
		_add_turret_site(at, service, AsterTurretTuning.Type.DRAGONFLY)
	for at in mounts.bulbas:
		var service := Vector3(clampf(at.x, -12.42, 12.42), 0, -4.70 - 0.82 * (1.0 if absf(at.x) > 12 else 0.0))
		_add_turret_site(at, service, AsterTurretTuning.Type.BULBA)
	for index in range(mounts.flank_dragonflies.size()):
		var at := mounts.flank_dragonflies[index]
		var station_z := -0.62 if index % 2 == 0 else 5.32
		_add_turret_site(at, Vector3(signf(at.x) * 12.55, 0, station_z), AsterTurretTuning.Type.DRAGONFLY)

func _add_turret_site(at: Vector3, service: Vector3, kind: AsterTurretTuning.Type, wall: AsterStructure = null, ramp := false) -> void:
	var ordinal := 1
	for site in turret_sites:
		if site.type == kind:
			ordinal += 1
	var site := AsterTurretSite.new()
	site.position = at
	add_child(site)
	site.setup(balance, kind, ordinal, turret_sites.size(), wall, ramp, service, fortification_tuning)
	site.finished.connect(_install_turret)
	site.state_changed.connect(_track_construction)
	turret_sites.append(site)

func _track_construction(site: AsterTurretSite) -> void:
	if site.building:
		active_sites.append(site)
	else:
		active_sites.erase(site)

func _install_turret(site: AsterTurretSite) -> void:
	var turret := AsterTurret.new()
	turret.position = site.position
	add_child(turret)
	turret.site = site
	turret.setup(self, site.title, site.wall, site.direct_ramp, turret_tunings[site.type])
	if site.progress >= 1.0:
		turret.hp = maxf(1.0, site.hp)
	turrets.append(turret)
	site.turret = turret
	if site.progress >= 1.0:
		daylight.bind_fixtures(self)

func _build_supply() -> void:
	supply.name = "Supply"
	supply.position = Vector3(0.85, 0.018, -2.30)
	add_child(supply)
	AsterArt.collider(supply, Vector3(2.45, 1.30, 1.48), Vector3(0, 0.65, 0), AsterArt.ACCESS | AsterArt.SOLID | AsterArt.TARGET, supply)
	AsterModels.attach(supply, &"supply")
	AsterTerrain.task_light(supply, Vector3(0, 1.49, .55), 1.12, 6.2, 2.45)
	var landing := AsterModels.attach(supply, &"warehouse_pad", WAREHOUSE_LANDING - Vector3.UP * 0.168)
	landing.name = "CargoLandingPad"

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
	field_hospital.position = Vector3(-5.35, 0.018, -9.65)
	add_child(field_hospital)
	AsterModels.attach(field_hospital, &"hospital")
	AsterTerrain.task_light(field_hospital, Vector3(0, 2.16, .1), 1.46, 5.7, 3.25, true)
	for side: float in [-1, 1]:
		AsterArt.collider(field_hospital, Vector3(0.77, 2.30, 2.61), Vector3(side * 1.51, 1.15, -0.01), AsterArt.SOLID)
	AsterArt.collider(field_hospital, Vector3(3.7, 2.26, 0.31), Vector3(0, 1.13, -1.20), AsterArt.SOLID)
	AsterArt.collider(field_hospital, Vector3(3.87, 0.34, 2.87), Vector3(0, 2.42, 0), AsterArt.SOLID)

func _mount_command_terminal() -> void:
	var desk := Node3D.new()
	desk.name = "CommandDesk"
	desk.position = Vector3(0, AsterCommandLift.FLOOR_Y, -8.15)
	add_child(desk)
	AsterArt.box(desk, Vector3(7.44, .14, 1.15), Vector3(0, .91, 0), AsterArt.METAL).material_override = AsterModels.deck_finish()
	AsterArt.box(desk, Vector3(7.39, .075, .13), Vector3(0, .81, -.53), AsterArt.DARK)
	AsterArt.box(desk, Vector3(7.18, .015, .025), Vector3(0, .825, -.603), AsterArt.CYAN, true)
	AsterArt.box(desk, Vector3(7.12, .59, .42), Vector3(0, .46, .18), AsterArt.DARK)
	AsterArt.collider(desk, Vector3(7.44, .98, 1.15), Vector3(0, .49, 0), AsterArt.SOLID)
	for x: float in [-3.39, -1.21, 1.21, 3.39]:
		AsterArt.box(desk, Vector3(.22, .77, .70), Vector3(x, .41, -.04), AsterArt.METAL).material_override = AsterModels.deck_finish()
		for vent in range(3):
			AsterArt.box(desk, Vector3(.14, .022, .014), Vector3(x, .51 - vent * .066, -.400), AsterArt.PALE)
	for page in range(terminals.size()):
		var terminal := terminals[page]
		terminal.name = ["ArmoryTerminal", "BaseTerminal", "CommanderTerminal"][page]
		terminal.position = Vector3([2.46, -2.46, 0.0][page], .38, .24)
		terminal.rotation.y = PI
		desk.add_child(terminal)
		var accent: Color = [AsterArt.AMBER, Color("#81deb5"), AsterArt.CYAN][page]
		AsterModels.attach(terminal, &"wall_terminal", Vector3.ZERO, Vector3(1.02, .82, .79)).name = "station"
		AsterArt.collider(terminal, Vector3(1.70, .89, .48), Vector3(0, .91, .24), AsterArt.ACCESS | AsterArt.TARGET, terminal)
		var nameplate := AsterArt.lettering(terminal, TERMINAL_TITLES[page].to_upper(), Vector3(0, 1.48, .53), 28, accent)
		nameplate.pixel_size = .0042
		AsterArt.box(terminal, Vector3(1.55, .025, .035), Vector3(0, .61, .70), accent, true)
		for key in range(8):
			var center := Vector3((key % 4 - 1.5) * .14, .621, .53 + floori(key / 4.0) * .11)
			AsterArt.box(terminal, Vector3(.105, .025, .085), center, accent if key == 0 else AsterArt.METAL, key == 0)
	for x: float in [-3.48, -2.32, -1.16, 0.0, 1.16, 2.32, 3.48]:
		var screen := Node3D.new()
		desk.add_child(screen)
		screen.position = Vector3(x, 2.42, .41)
		screen.rotation = Vector3(-.15, PI, 0)
		AsterArt.box(screen, Vector3(1.08, .54, .12), Vector3.ZERO, AsterArt.METAL)
		AsterArt.box(screen, Vector3(.99, .45, .030), Vector3(0, 0, .069), Color("#0e2437"), true)
		AsterArt.box(screen, Vector3(.81, .009, .016), Vector3(0, .045, .089), Color("#335b71"), true)
		var label := AsterArt.lettering(screen, "", Vector3(0, .009, .088), 25, AsterArt.CYAN)
		label.pixel_size = .005
		label.line_spacing = 4.0
		_command_screens.append(label)
