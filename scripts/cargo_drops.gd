class_name AsterCargoDrops
extends Node3D

const Models := preload("res://scripts/fleet_models.gd")
const Config := preload("res://scripts/fleet_config.gd")
const Deck := preload("res://scripts/freight_deck.gd")
var _deck := Deck.new()
var _rig: Node3D
var _game: Node
var _warehouse: AsterSupply
var _display: Label3D
var _cruiser := Node3D.new()
var _fleet := Node3D.new()
var _hulls: Array[ShaderMaterial] = []
var _sunlight := -1.
const ORBIT_DRAW_DISTANCE := 720.0

# The cruiser and two escorts are fixed launch platforms. The remaining
# ships share one draw per material and class, including the moving screen.
const BAY := Vector3(0, -3.05, 5.2)
const GUN := Vector3(0, -2., 3.7)
const WING := [Vector3.ZERO, Vector3(-16, 1.8, 19), Vector3(16, -1.8, 19)]
const ALONG := Vector3(211, 8, 7)
const ACROSS := Vector3(-14, 12, 74)
const CENTER := Vector3(-8, -83, 111)
const DAY_FILL := Vector3(.74, .77, .82)
const NIGHT_FILL := Vector3(.19, .27, .42)
const PATROL_PERIOD := 58.
var _sortie := 0.
var _fighters: MultiMesh
var _wings: Array[Transform3D] = []
var _finishes: Dictionary[Material, Material] = {}

var _courier := Node3D.new()
var _crate: MeshInstance3D
var _jets: Array[Sprite3D] = []
var _landing: Vector3
var _release: Vector3
var _unload_at: Vector3
var _cargo_offset: Vector3
var _shipment: AsterSupply.Shipment
var _touchdown := false
var _returning := false
var audio_in_flight := false
var _departure_audio_pending := false

func setup(game: Node, station: Node3D, warehouse: AsterSupply) -> void:
	_game = game
	_warehouse = warehouse
	_build_fleet(station.global_position + Vector3(66, 390, 253))
	_release = _cruiser.to_global(BAY)
	_landing = station.to_global(AsterOutpost.WAREHOUSE_LANDING)
	add_child(_deck)
	_deck.global_position = _landing
	_deck.setup(game.balance.drone_limit)
	_courier.name = "OrbitalCargoDrone"
	add_child(_courier)
	AsterOperatorSurface.courier(_courier)
	game.daylight.add_fixtures(_deck)
	_rig = Models.build(_courier, Models.Kind.ORBITAL)
	_rig.position.y = .833 * Config.HULL_SCALE[Models.Kind.ORBITAL]
	Models.bind(_rig, Models.Kind.ORBITAL, warehouse.transport)
	for x: float in [-0.98, 0.98]:
		for z: float in [-0.62, 0.62]:
			var jet := AsterEffects.muzzle_sprite(_courier, Vector3(x, .774, z))
			jet.modulate = Color("#a7dcff")
			jet.scale = Vector3.ONE * 0.32
			_jets.append(jet)
	_crate = Deck.container(self, Vector3(.355, .171, .942), Vector3.ZERO)
	_unload_at = _landing + Deck.TRAY + _crate.position
	_cargo_offset = Vector3.UP * .157 + _crate.position
	_park_on_ship()
	# Inset display on the R5 counter, above the price-status modules.
	_display = AsterArt.lettering(station, "", Vector3(0, 1.69, -5.502), 20, AsterUI.INK)
	_display.pixel_size = 0.004
	_update_display(AsterSupply.Path.PRICE, 0)
	_warehouse.upgraded.connect(_update_display)
	_warehouse.shipment_arrived.connect(_depart)

func _build_fleet(at: Vector3) -> void:
	_fleet.name = "OrbitalFormation"
	add_child(_fleet)
	_fleet.global_position = at
	_cruiser.name = "AsterOrbitalCruiser"
	_fleet.add_child(_cruiser)
	# Rotate about the original hardpoints. The drone, shuttle and
	# orbital batteries keep the same world origins and trajectories.
	var bay := Basis.from_euler(Vector3(.24, -1.04, .29)) * BAY * 1.55
	_cruiser.transform = _station(Vector3.ZERO, Vector3(.67, -1.64, .29), 1.96)
	_cruiser.position = bay - _cruiser.basis * BAY
	_fit_orbital_hull(AsterModels.attach(_cruiser, &"orbital_cruiser", Vector3.ZERO, Vector3.ONE, false))
	for offset: Vector3 in [Vector3(-60, 18, 21), Vector3(79, 12, -11)]:
		var escort := AsterModels.attach(_fleet, &"orbital_escort", offset, Vector3.ONE * 1.34, false)
		var mount := offset + Basis.from_euler(Vector3(.11, -.82, .18)) * GUN * 1.34
		escort.rotation = Vector3(.50, -1.53, .24)
		escort.position = mount - escort.basis * GUN
		_fit_orbital_hull(escort)
	# Stagger two carrier groups in depth. Seen from the parapet the
	# nearer one trails the flagship, the outer pickets climb to port.
	_squadron(&"orbital_carrier", [
		_station(Vector3(-131, -28, 57), Vector3(.49, -2.37, 2.46), 1.53),
		_station(Vector3(188, 111, -39), Vector3(.43, -1.50, .22), 1.52),
	])
	_squadron(&"orbital_frigate", [
		_station(Vector3(256, 29, -49), Vector3(.29, -1.34, .38), 1.64),
		_station(Vector3(-233, 4, 91), Vector3(.46, -2.34, .04), 1.55),
		_station(Vector3(105, -143, -27), Vector3(.22, -1.36, -.21), 1.18),
	])
	_squadron(&"orbital_corvette", [
		_station(Vector3(226, 80, -82), Vector3(.21, -1.33, .45), 1.47),
		_station(Vector3(274, 51, -93), Vector3(.32, -1.54, 1.86), 1.55),
		_station(Vector3(-122, 121, 18), Vector3(.28, -1.81, -.12), 1.65),
		_station(Vector3(-177, 133, 10), Vector3(.28, -1.84, -.09), 1.50),
	])
	_wings.resize(3 * WING.size())
	_position_wings()
	_fighters = _squadron(&"orbital_fighter", _wings)
	# Bound the whole ellipse once, without fetching the nine transforms
	# back from the renderer each time they move.
	var extent := ALONG.abs() + ACROSS.abs() + Vector3.ONE * 36.
	_fighters.custom_aabb = AABB(CENTER - extent, extent * 2.)


func _station(offset: Vector3, angles: Vector3, size: float) -> Transform3D:
	return Transform3D(Basis.from_euler(angles).scaled(Vector3.ONE * size), offset)


func _squadron(part: StringName, formation: Array[Transform3D]) -> MultiMesh:
	AsterModels.scatter(_fleet, part, formation)
	var line := _fleet.get_node(NodePath(part)) as MultiMeshInstance3D
	# Keep the model cache intact for the hangar and menu.
	var hull := line.multimesh.mesh.duplicate() as ArrayMesh
	for i in hull.get_surface_count():
		hull.surface_set_material(i, _finish(hull.surface_get_material(i)))
	line.multimesh.mesh = hull
	return line.multimesh


func _patrol(delta: float) -> void:
	_sortie = fposmod(_sortie + delta, PATROL_PERIOD)
	if not _fleet.visible:
		return
	_position_wings()
	for i in _wings.size():
		_fighters.set_instance_transform(i, _wings[i])


func _position_wings() -> void:
	# Three flights on a low elliptical patrol, ahead of the vertical
	# supply corridor. Use the tangent for heading and bank into turns.
	for group in 3:
		var phase := TAU * (_sortie / PATROL_PERIOD + group / 3.) - 1.18
		var c := cos(phase)
		var s := sin(phase)
		var lead := CENTER + ALONG * c + ACROSS * s
		var tangent := ACROSS * c - ALONG * s
		var course := Basis.looking_at(tangent, Vector3.UP)
		var bank := -.08 - .49 * c * c
		var attitude := (course * Basis(Vector3.BACK, bank)).scaled(Vector3.ONE * 1.72)
		for index in WING.size():
			var offset: Vector3 = WING[index]
			var wingman := lead + course * offset
			_wings[group * WING.size() + index] = Transform3D(attitude, wingman)


func orbital_origin(index: int) -> Vector3:
	if index % 3 == 0:
		return _release
	var escort := _fleet.get_child(1 + index % 2) as Node3D
	return escort.to_global(GUN)

func _fit_orbital_hull(ship: MeshInstance3D) -> void:
	for i in ship.mesh.get_surface_count():
		ship.set_surface_override_material(i, _finish(ship.mesh.surface_get_material(i)))


func _finish(original: StandardMaterial3D) -> Material:
	if _finishes.has(original):
		return _finishes[original]
	if original.emission_enabled:
		var lamp := original.duplicate() as StandardMaterial3D
		lamp.disable_fog = true
		lamp.disable_receive_shadows = true
		lamp.emission_energy_multiplier = 15.0 if original.resource_name == "IceLamp" else 8.5
		_finishes[original] = lamp
	else:
		var hull := ShaderMaterial.new()
		hull.shader = preload("res://assets/art/orbital_hull.gdshader")
		hull.set_shader_parameter("tint", original.albedo_color)
		hull.set_shader_parameter("plates", original.albedo_texture)
		hull.set_shader_parameter("detail", original.normal_texture)
		hull.set_shader_parameter("grain", original.roughness_texture)
		hull.set_shader_parameter("metal", original.metallic)
		hull.set_shader_parameter("rough", original.roughness)
		hull.set_shader_parameter("relief", original.normal_scale)
		hull.set_shader_parameter("bounce", DAY_FILL)
		_hulls.append(hull)
		_finishes[original] = hull
	return _finishes[original]

func _update_display(path: int, _level: int) -> void:
	if path != AsterSupply.Path.PRICE:
		return
	_display.visible = _warehouse.upgrade_level(AsterSupply.Path.PRICE) > 0
	_display.text = "СКИДКА %d%%" % roundi(_warehouse.stat(AsterSupply.Path.PRICE) * 100.0)

func fill_for_test() -> void:
	_warehouse.fill_for_test()
	_shipment = null
	_returning = false
	_touchdown = false
	_park_on_ship()

func _park_on_ship() -> void:
	audio_in_flight = false
	_departure_audio_pending = false
	_courier.global_position = _release
	_courier.hide()
	_crate.hide()

func _arrive() -> void:
	if _touchdown:
		return
	_touchdown = true
	audio_in_flight = false
	_rig.get_node("Skids").scale.y = 1.0
	_courier.global_position = _landing
	_courier.rotation = Vector3(0, PI, 0)
	for jet in _jets:
		jet.hide()
	_game.dust.impact(_landing)
	_game.machine_audio.play_event(_courier, AsterAudio03Bank.CARGO, &"touchdown")

func _depart(_kind: int, quantity: int) -> void:
	_arrive()
	if quantity > 0:
		_game.machine_audio.play_event(_courier, AsterAudio03Bank.CARGO, &"unload")
	_departure_audio_pending = true
	_crate.hide()
	_shipment = null
	_returning = true

func tick(delta: float) -> void:
	_game.depot.update_stock()
	_fleet.visible = _game.daylight.storm_strength < .71
	_patrol(delta)
	if _sunlight != _game.daylight.sunlight:
		_sunlight = _game.daylight.sunlight
		var fill := NIGHT_FILL.lerp(DAY_FILL, _sunlight)
		for hull in _hulls:
			hull.set_shader_parameter("bounce", fill)
	if not _warehouse.fleet_ready:
		audio_in_flight = false
		for jet in _jets:
			jet.hide()
		return
	if _returning:
		var remaining := _warehouse.return_left()
		if remaining > 0.00001:
			_fly(1.0 - remaining / _game.balance.orbital_return_time, false, delta)
			return
		_returning = false
		_park_on_ship()
	var shipment := _warehouse.next_delivery()
	if shipment == null:
		return
	var remaining := _warehouse.time_until(shipment)
	var duration := shipment.arrival - shipment.departure
	if not _warehouse.shipment_in_progress(shipment):
		return
	if _shipment != shipment:
		_shipment = shipment
		_touchdown = false
		_courier.global_position = _release
		_courier.rotation = Vector3(0, PI, 0)
		_courier.show()
		_crate.show()
	var unload_time := shipment.unload_time
	if remaining > unload_time:
		var progress := 1.0 - (remaining - unload_time) / (duration - unload_time)
		_fly(progress, true, delta)
		_crate.global_position = _courier.to_global(_cargo_offset)
		_crate.rotation = _courier.rotation
	else:
		_arrive()
		var progress := 1.0 - remaining / unload_time
		var carried := _landing + _cargo_offset
		var slide := smoothstep(.24, .96, progress)
		_open_clamps(smoothstep(0, .23, progress))
		_crate.global_position = carried.lerp(_unload_at, slide)
		_crate.rotation = Vector3(0, PI, 0)

func _open_clamps(amount: float) -> void:
	_rig.get_node("PortLock").position.x = -.105 * amount
	_rig.get_node("StarboardLock").position.x = .105 * amount

func _fly(progress: float, inbound: bool, delta: float) -> void:
	audio_in_flight = is_instance_valid(_courier) and _courier.visible
	if audio_in_flight and not inbound and _departure_audio_pending:
		_departure_audio_pending = false
		_game.machine_audio.play_event(_courier, AsterAudio03Bank.CARGO, &"depart")
	var approach := progress if inbound else 1.0 - progress
	_open_clamps(0.0 if inbound else smoothstep(.76, 1.0, approach))
	_rig.get_node("Skids").scale.y = lerpf(.76, 1.0, smoothstep(.57, .905, approach))
	var overhead := _landing + Vector3.UP * 14.0
	var next: Vector3
	if approach < 0.64:
		var glide := smoothstep(0.0, 1.0, approach / 0.64)
		var bend := _release.lerp(overhead, 0.64) + Vector3(6.8, 2.8, -2.7)
		next = _release.lerp(bend, glide).lerp(bend.lerp(overhead, glide), glide)
	else:
		var descent := smoothstep(0.0, 1.0, (approach - 0.64) / 0.36)
		next = overhead.lerp(_landing, descent)
	var movement := AsterArt.horizontal(next - _courier.global_position)
	var yaw := atan2(-movement.x, -movement.z) if movement.length_squared() > 0.001 else PI
	_courier.rotation.y = rotate_toward(_courier.rotation.y, yaw, delta * 3.9)
	var pitch := (0.11 if inbound else -0.14) * sin(approach * TAU * 0.78) if approach < 0.64 else 0.0
	_courier.rotation.x = move_toward(_courier.rotation.x, pitch, delta * 1.6)
	_courier.global_position = next
	for jet in _jets:
		jet.show()
