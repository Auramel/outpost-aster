class_name AsterCargoDrops
extends Node3D

var _game: Node
var _warehouse: AsterSupply
var _extension_crates: Array[MeshInstance3D] = []
var _display: Label3D
var _cruiser := Node3D.new()
var _fleet := Node3D.new()
var _hulls: Array[StandardMaterial3D] = []
var _night := false
const ORBIT_DRAW_DISTANCE := 720.0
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
	_release = _cruiser.to_global(Vector3(0, -3.05, 5.2))
	_landing = station.to_global(AsterOutpost.WAREHOUSE_LANDING)
	_unload_at = station.to_global(Vector3(0.0, 0.377, 0.54))
	_courier.name = "OrbitalCargoDrone"
	add_child(_courier)
	AsterModels.attach(_courier, &"cargo_drone", Vector3.ZERO, Vector3.ONE, false)
	for x: float in [-0.98, 0.98]:
		for z: float in [-0.62, 0.62]:
			var jet := AsterEffects.muzzle_sprite(_courier, Vector3(x, 0.18, z))
			jet.modulate = Color("#a7dcff")
			jet.scale = Vector3.ONE * 0.32
			_jets.append(jet)
	_crate = AsterModels.attach(self, &"turret_cartridge", Vector3.ZERO, Vector3(1.75, 1.42, 1.45), false)
	_cargo_offset = Vector3.UP * (0.035 - _crate.get_aabb().position.y * _crate.scale.y)
	_park_on_ship()
	for rank in range(AsterTuning.MAX_LEVEL):
		var crate := AsterModels.attach(station, &"turret_cartridge", Vector3(1.52 + (rank % 2) * 0.85, 0.15 + floori(rank / 2.0) * 0.27, -0.32))
		crate.hide()
		_extension_crates.append(crate)
	_display = AsterArt.lettering(station, "", Vector3(0, 1.345, 0.65), 20, AsterUI.INK)
	_display.pixel_size = 0.004
	_update_rack(0, 0)
	_warehouse.upgraded.connect(_update_rack)
	_warehouse.visual_rank_changed.connect(_show_rack)
	_warehouse.shipment_arrived.connect(_depart)

func _build_fleet(at: Vector3) -> void:
	_fleet.name = "OrbitalFormation"
	add_child(_fleet)
	_fleet.global_position = at
	_cruiser.name = "AsterOrbitalCruiser"
	_fleet.add_child(_cruiser)
	_cruiser.rotation = Vector3(0.24, -1.04, 0.29)
	_cruiser.scale = Vector3.ONE * 1.55
	_fit_orbital_hull(AsterModels.attach(_cruiser, &"orbital_cruiser", Vector3.ZERO, Vector3.ONE, false))
	for offset: Vector3 in [Vector3(-60, 18, 21), Vector3(79, 12, -11)]:
		var escort := AsterModels.attach(_fleet, &"orbital_escort", offset, Vector3.ONE * 1.34, false)
		escort.rotation = Vector3(.11, -.82, .18)
		_fit_orbital_hull(escort)
	var carrier := AsterModels.attach(_fleet, &"orbital_carrier", Vector3(-136, 29, -28), Vector3.ONE * 1.50, false)
	carrier.rotation = Vector3(.18, -.97, .23)
	_fit_orbital_hull(carrier)
	var distant := AsterModels.attach(_fleet, &"orbital_escort", Vector3(126, 53, -61), Vector3.ONE * 1.11, false)
	distant.rotation = Vector3(.13, -.88, .21)
	_fit_orbital_hull(distant)

func orbital_origin(index: int) -> Vector3:
	if index % 3 == 0:
		return _release
	var escort := _fleet.get_child(1 + index % 2) as Node3D
	return escort.to_global(Vector3(0, -2.0, 3.7))

func _fit_orbital_hull(ship: MeshInstance3D) -> void:
	for surface in range(ship.mesh.get_surface_count()):
		var finish := ship.mesh.surface_get_material(surface).duplicate() as StandardMaterial3D
		finish.disable_fog = true
		finish.disable_receive_shadows = true
		finish.metallic *= .63
		if not finish.emission_enabled:
			finish.emission_enabled = true
			finish.emission = finish.albedo_color.lerp(Color("#657893"), .28)
			finish.emission_energy_multiplier = .23
			_hulls.append(finish)
		ship.set_surface_override_material(surface, finish)

func _show_rack(path: int, rank: float) -> void:
	if path != AsterSupply.Path.CAPACITY:
		return
	for index in range(_extension_crates.size()):
		AsterTuning.reveal_piece(_extension_crates[index], clampf(rank - index, 0.0, 1.0))

func _update_rack(_path: int, _level: int) -> void:
	_display.visible = _warehouse.upgrade_level(AsterSupply.Path.PRICE) > 0
	_display.text = "СКИДКА %d%%" % roundi(_warehouse.stat(AsterSupply.Path.PRICE) * 100.0)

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
	_fleet.visible = _game.daylight.storm_strength < .71
	if _night != _game.daylight.dark:
		_night = _game.daylight.dark
		for hull in _hulls:
			hull.emission_energy_multiplier = .14 if _night else .23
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
		_crate.global_position = _courier.global_position + _cargo_offset
		_crate.rotation = _courier.rotation
	else:
		_arrive()
		var progress := 1.0 - remaining / unload_time
		var carried := _landing + _cargo_offset
		var slide := smoothstep(0.15, 1.0, progress)
		_crate.global_position = carried.lerp(_unload_at, slide) + Vector3.UP * sin(slide * PI) * 0.09

func _fly(progress: float, inbound: bool, delta: float) -> void:
	audio_in_flight = is_instance_valid(_courier) and _courier.visible
	if audio_in_flight and not inbound and _departure_audio_pending:
		_departure_audio_pending = false
		_game.machine_audio.play_event(_courier, AsterAudio03Bank.CARGO, &"depart")
	var approach := progress if inbound else 1.0 - progress
	var overhead := _landing + Vector3.UP * 9.8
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
