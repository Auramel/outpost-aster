extends RefCounted

const COATING := preload("res://scripts/surface_sand.gdshader")
const WIND := AsterBattleDust.STORM_WIND
const PROBE := AsterArt.SOLID | AsterArt.ACCESS | AsterArt.TURRET_FIRE_COVER
const SIZE := Vector2i(96, 64)
const CORNER := Vector2(-48., -30.)
const STEP := .20
const BASE := ["CentralCourt", "TerraceDecks", "FlightDeck", "FlightPads", "FlightDeckRim",
	"CargoPad", "CommandLanding", "CommandRoofScreen", "ClinicRoofScreen", "GateApproach",
	"EastMarch", "WestMarch", "WestGallery", "R5/BridgeStructure", "R5/GateTwinStairs",
	"R5/WestGalleryReturn", "R5/RearWall"]
const VEHICLE := ["Hull", "DistantHull", "Claw", "Boom", "Parcel", "Azimuth", "Sensor"]
const ARMOR := ["Cuirass", "Helmet", "Lowerbody", "Arms", "Rank1", "Rank2", "Rank3", "Rank4", "Rank5", "Seal", "Balaclava", "ThighGuard", "LeftSleeve", "LeftGuard", "WristSeal", "Thermal"]
const MOUNT := ["fixed_head", "fixed_base", "fixed_carriage", "turret_base", "turret_head",
	"thresher_left", "thresher_right", "FixedRing", "FixedHead", "FixedElevation", "FixedRecoil"]

class Deposit:
	var material := ShaderMaterial.new()
	var parts: Array[MeshInstance3D] = []
	var level := 0.
	var applied := false

	func include(piece: MeshInstance3D) -> void:
		if piece != null and piece.material_overlay == null:
			parts.append(piece)
			if applied:
				piece.material_overlay = material

	func select(root: Node3D, names: Array) -> void:
		for piece: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			if String(piece.name) in names:
				include(piece)

	func show(amount: float) -> void:
		level = clampf(amount, 0., 1.)
		var enabled := level > .006
		if enabled:
			material.set_shader_parameter(&"load_fraction", level)
		if enabled == applied:
			return
		applied = enabled
		for part in parts:
			if not is_instance_valid(part):
				continue
			if enabled and part.material_overlay == null:
				part.material_overlay = material
			elif not enabled and part.material_overlay == material:
				part.material_overlay = null

var wires := preload("res://scripts/service_wire.gd").new()
var base: Deposit
var armor: Deposit
var weapons: Dictionary[int, Deposit] = {}
var machines: Dictionary[int, Deposit] = {}
var _known: Dictionary[int, bool] = {}
var _height := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RF)
var _roof: ImageTexture
var _index := 0
var _time := 0.
var _sample := 0.
var _scan := 0.
var _surveyed := false
var _body := false
var _hands := 0
var _access := 0.
var _drive := 0.
var _air := Vector3.ZERO

func _layer(scale: float, architecture := false) -> Deposit:
	var layer := Deposit.new()
	layer.material.shader = COATING
	layer.material.set_shader_parameter(&"upwind", -WIND.normalized())
	layer.material.set_shader_parameter(&"architecture", architecture)
	layer.material.set_shader_parameter(&"bounds", Vector4(CORNER.x, CORNER.y, SIZE.x, SIZE.y))
	layer.material.set_shader_parameter(&"grit_scale", scale)
	layer.material.set_shader_parameter(&"roof", _roof)
	return layer

func setup(game: Node3D) -> void:
	var fortress := game.get_node("RedCanyonFortress") as Node3D
	wires.setup(fortress)
	_height.fill(Color(64., 0., 0.))
	_roof = ImageTexture.create_from_image(_height)
	base = _layer(1., true)
	for path: String in BASE:
		base.include(fortress.get_node_or_null(NodePath(path)) as MeshInstance3D)
	for wall: AsterStructure in game.walls:
		for part in wall._body_visual.get_children():
			if part is MeshInstance3D:
				base.include(part)
	armor = _layer(3.)

# Highest collision surface, in world metres. Refresh in strips and retain the
# last complete texture between sweeps, including after a gate or wall changes.
func _survey(world: World3D) -> void:
	for i in 32:
		var col := _index % SIZE.x
		var row := floori(float(_index) / SIZE.x)
		var p := Vector3(CORNER.x + col + .5, 48., CORNER.y + row + .5)
		var hit := AsterArt.ray(world, p, p + Vector3.DOWN * 60., PROBE)
		_height.set_pixel(col, row, Color(-12. if hit.is_empty() else hit.position.y, 0., 0.))
		_index += 1
		if _index == SIZE.x * SIZE.y:
			_roof.update(_height)
			_index = 0

static func exposure(world: World3D, at: Vector3) -> float:
	if not AsterArt.ray(world, at, at + Vector3.UP * 42., PROBE).is_empty():
		return 0.
	var source := at - WIND.normalized() * 7. + Vector3.UP * 1.65
	var edge := AsterArt.ray(world, at, source, PROBE)
	return 1. if edge.is_empty() else .1 + .6 * smoothstep(.3, 7., at.distance_to(edge.position))

static func accumulate(level: float, delta: float, strength: float, gust: float, access: float) -> float:
	return clampf(level + delta * access * (.036 * strength - .12 * gust), 0., 1.)

func _wearer(player: AsterPlayer, dt: float, strength: float, gust: float) -> void:
	if not player.alive:
		_access = 0.
		return
	var head := player.global_position + Vector3.UP * player.eye.position.y
	_access = exposure(player.get_world_3d(), head)
	while _hands < player.gloves.size():
		armor.include(player.gloves[_hands])
		_hands += 1
	if not _body and player.view.body.model != null:
		armor.select(player.view.body.model, ARMOR)
		_body = true
	armor.show(accumulate(armor.level, dt, strength, gust, _access))
	if player.tool != 1 or player.mounted:
		return
	var id := int(player.weapons.primary)
	if not weapons.has(id):
		var coating := _layer(5.)
		if id == 0:
			coating.select(player._rifle_visual, ["carbine", "BoltMesh"])
		elif is_instance_valid(player.weapon_view._model):
			coating.select(player.weapon_view._model, ["Body", "Pump", "Bolt", "Cover", "Handle"])
		weapons[id] = coating
	var current := weapons[id]
	current.show(accumulate(current.level, dt, strength, gust, _access))

func _fleet(game: Node3D, dt: float, strength: float, gust: float) -> void:
	for mount: Node3D in [] + game.turrets + game.dreadnoughts:
		if not _known.has(mount.get_instance_id()):
			base.select(mount, MOUNT)
			_known[mount.get_instance_id()] = true
	var fleet: Array = [] + game.engineering.robots + game.ammo_fleet.drones
	if game.recon and is_instance_valid(game.recon.flight) and game.recon.flight.is_inside_tree():
		fleet.append(game.recon.flight)
	for drone: Node3D in fleet:
		var id := drone.get_instance_id()
		if not machines.has(id):
			var coating := _layer(2.)
			coating.select(drone, VEHICLE)
			machines[id] = coating
		var active := machines[id]
		var open := exposure(game.get_world_3d(), drone.global_position + Vector3.UP * .72)
		active.show(accumulate(active.level, dt, strength, gust, open))
	for id: int in machines.keys():
		if not is_instance_id_valid(id):
			machines.erase(id)

static func vibration(drive: float, setting: float, access: float, aim: float) -> float:
	return .009 * clampf(drive * setting * access, 0., 1.) * (1. - clampf(aim, 0., 1.))

func tick(game: Node3D, dt: float) -> void:
	var strength: float = game.daylight.storm_strength
	var gust: float = game.dust.history.gust
	var deposit: float = game.dust.history.deposited
	var player: AsterPlayer = game.player
	_time += dt
	_scan -= dt
	if _scan <= 0.0 and (not _surveyed or _index != 0 or strength > 0.0):
		_survey(game.get_world_3d())
		if _index == 0:
			_scan = 7.
			_surveyed = true
	_sample += dt
	if _sample >= STEP:
		if strength > 0. or gust > 0. or deposit > 0. or base.applied:
			_wearer(player, _sample, strength, gust)
			_fleet(game, _sample, strength, gust)
			if _surveyed:
				base.show(deposit)
		_sample = 0.
	_drive = move_toward(_drive, clampf(strength * .31 + gust * .85, 0., 1.), dt * 2.4)
	var target := WIND * _drive * .32
	_air = _air.lerp(target, 1. - exp(-dt * 3.2))
	game.effects.squall = _air
	wires.material.set_shader_parameter(&"phase", _time)
	wires.material.set_shader_parameter(&"bend", _drive)
	player.deck_motion = vibration(_drive, AsterSettings.barrage_shake, _access, player.aim_amount) if (
			player.is_on_floor() and player.alive and not player.view.remote and not player.mounted
			and not player.view.third and not game.tuning_open and player.input_enabled) else 0.
