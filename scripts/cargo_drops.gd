class_name AsterCargoDrops
extends Node3D

var _game: Node
var _warehouse: AsterSupply
var _extension_crates: Array[MeshInstance3D] = []
var _display: Label3D
var _cruiser := Node3D.new()
var _courier := Node3D.new()
var _crate: MeshInstance3D
var _jets: Array[Sprite3D] = []
var _landing: Vector3
var _release: Vector3
var _unload_at: Vector3
var _cargo_offset: Vector3
var _shipment: AsterSupply.Shipment
var _touchdown := false
var _return_left := 0.0

func setup(game: Node, station: Node3D, warehouse: AsterSupply) -> void:
	_game = game
	_warehouse = warehouse
	_build_cruiser(station.global_position + Vector3(16, 93, 56))
	_release = _cruiser.to_global(Vector3(0, -3.05, 5.2))
	_landing = station.to_global(AsterOutpost.WAREHOUSE_LANDING)
	_unload_at = station.to_global(Vector3(0.36, 0.37, 0.76))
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
	_display = AsterArt.lettering(station, "", Vector3(0, 1.47, 0.81), 20, AsterArt.CYAN)
	_display.pixel_size = 0.004
	_update_rack(0, 0)
	_warehouse.upgraded.connect(_update_rack)
	_warehouse.visual_rank_changed.connect(_show_rack)
	_warehouse.shipment_arrived.connect(_depart)

func _build_cruiser(at: Vector3) -> void:
	_cruiser.name = "AsterOrbitalCruiser"
	add_child(_cruiser)
	_cruiser.global_position = at
	_cruiser.rotation = Vector3(0.24, -1.04, 0.29)
	_cruiser.scale = Vector3.ONE * 1.27
	AsterModels.attach(_cruiser, &"orbital_cruiser", Vector3.ZERO, Vector3.ONE, false)

func _show_rack(path: int, rank: float) -> void:
	if path != AsterSupply.Path.CAPACITY:
		return
	for index in range(_extension_crates.size()):
		AsterTuning.reveal_piece(_extension_crates[index], clampf(rank - index, 0.0, 1.0))

func _update_rack(_path: int, _level: int) -> void:
	_display.visible = (
		_warehouse.upgrade_level(AsterSupply.Path.PRICE) > 0
		or _warehouse.upgrade_level(AsterSupply.Path.DELIVERY) > 0
		or _warehouse.upgrade_level(AsterSupply.Path.LOADING) > 0
	)
	_display.text = "ЦЕНА −%d%%  ·  ПРИЁМ %.1f с  ·  ПОГРУЗКА %.2f с" % [
		roundi(_warehouse.stat(AsterSupply.Path.PRICE) * 100.0),
		_warehouse.stat(AsterSupply.Path.DELIVERY),
		_warehouse.stat(AsterSupply.Path.LOADING),
	]

func _park_on_ship() -> void:
	_courier.global_position = _release
	_courier.hide()
	_crate.hide()

func _arrive() -> void:
	if _touchdown:
		return
	_touchdown = true
	_courier.global_position = _landing
	_courier.rotation = Vector3(0, PI, 0)
	for jet in _jets:
		jet.hide()
	_game.dust.impact(_landing)
	_game.sound.artillery(_landing, 0.54)

func _depart(_kind: int, _quantity: int) -> void:
	_arrive()
	_crate.hide()
	_shipment = null
	_return_left = AsterSupply.RETURN_TIME

func tick(delta: float) -> void:
	if _return_left > 0.0:
		_return_left = maxf(0.0, _return_left - delta)
		if _return_left > 0.0:
			_fly(1.0 - _return_left / AsterSupply.RETURN_TIME, false, delta)
			return
		_park_on_ship()
	var shipment := _warehouse.next_delivery()
	if shipment == null:
		return
	var remaining := _warehouse.time_until(shipment)
	var duration := shipment.arrival - shipment.departure
	if remaining > duration:
		return
	if _shipment != shipment:
		_shipment = shipment
		_touchdown = false
		_courier.global_position = _release
		_courier.rotation = Vector3(0, PI, 0)
		_courier.show()
		_crate.show()
	var unload_time := minf(AsterSupply.LANDING_UNLOAD_TIME, duration * 0.45)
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
