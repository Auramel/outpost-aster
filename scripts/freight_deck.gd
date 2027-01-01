extends Node3D
## The lift only presents the transfer. AsterSupply owns stock and flight timing.

const Models := preload("res://scripts/fleet_models.gd")
const TRAY := Vector3(-2.39, .112, .03)
var _stock: Array[Node3D] = []
var _braces: Array[Node3D] = []
var _next_update := 0.0

func setup(loader_count: int) -> void:
	name = "FreightDeck"
	# Carry the receiving level over the existing terrace barrier without cutting its walkway.
	for x: float in [-2.51, 2.51]:
		for z: float in [-1.96, .72]:
			var pier := AsterArt.box(self, Vector3(.195, 2.11, .26), Vector3(x, -1.19, z), AsterArt.METAL)
			pier.material_override = AsterModels.deck_finish()
			AsterArt.collider(self, Vector3(.195, 2.11, .26), pier.position, AsterArt.SOLID)
		Models.lamp(self, Vector3(x * 1.15, 0, .433), Vector3.RIGHT if x < 0 else Vector3.LEFT, 6.25)
	_deck(Vector3(6.08, .30, 4.65), Vector3(0, -.15, -.05))
	_deck(Vector3(8.42, .30, 2.48), Vector3(0, -.15, 3.50))
	for y: float in [-.20, -.082]:
		AsterArt.box(self, Vector3(8.4, .055, .028), Vector3(0, y, 4.75), AsterArt.PALE)
	for side: int in [-1, 1]:
		var edge := float(side)
		for i in range(7):
			var z := float(i) * .59 - 1.77
			AsterArt.box(self, Vector3(.088, .011, .51), Vector3(1.86 * edge, .006, z), AsterArt.PALE)
		for z in [-2.15, 2.15]:
			AsterArt.box(self, Vector3(.78, .016, .090), Vector3(1.51 * edge, .01, z), AsterArt.AMBER, true)
			AsterArt.box(self, Vector3(.13, .29, .13), Vector3(2.87 * edge, .15, z), AsterArt.DARK)
			AsterArt.box(self, Vector3(.122, .06, .12), Vector3(2.87 * edge, .33, z), AsterArt.CYAN, true)
		AsterArt.box(self, Vector3(.14, .032, 2.1), Vector3(.405 * edge, .018, 0), AsterArt.PALE)
		if side == -1:
			AsterArt.box(self, Vector3(1.7, .07, .018), Vector3(0, -.144, 4.753), AsterArt.DARK)
		for z: float in [2.26, 4.54]:
			var support := AsterArt.box(self, Vector3(.19, .23, 3.3), Vector3(edge * 2.27, -1.32, z - 1.4), AsterArt.METAL)
			support.material_override = AsterModels.deck_finish()
			support.rotation.x = .79
	AsterArt.box(self, Vector3(.90, .027, .16), Vector3(0, .018, 0), AsterArt.PALE)
	for i in loader_count:
		var port := AsterAmmoDrone.port(i)
		Models.berth(self, Vector3(port.x, .024, port.z), 1.41, .96)
		AsterArt.box(self, Vector3(.54, .02, .87), Vector3(port.x, .058, port.z), AsterArt.DARK)
	for side: int in [-1, 1]:
		var x := 2.40 * side
		# Two bays on either side leave a clear transverse rail from the belly hatch to the lift.
		for bay: int in [-1, 1]:
			var z := 1.37 * bay
			for dx in [-.48, .48]:
				AsterArt.box(self, Vector3(.084, 1.34, .94), Vector3(x + dx, .67, z), AsterArt.METAL)
			for level in range(4):
				var height := .046 + level * .41
				AsterArt.box(self, Vector3(.972, .058, 1.026), Vector3(x, height, z), AsterArt.DARK)
				if level < 3:
					_stock.append(container(self, Vector3(.79, .315, .888), Vector3(x, height + .19, z)))
			AsterArt.collider(self, Vector3(1.04, 1.34, 1.02), Vector3(x, .67, z), AsterArt.SOLID)
	for index in range(AsterTuning.MAX_LEVEL):
		_braces.append(AsterArt.box(self, Vector3(.35, .074, .034), Vector3((index - 2) * .45, -.143, 4.761), AsterArt.CYAN, true))
	AsterArt.box(self, Vector3(.932, .024, 1.31), Vector3(TRAY.x, .014, TRAY.z), AsterArt.DARK)
	for z in [-.533, .533]:
		AsterArt.box(self, Vector3(2.9, .026, .046), Vector3(-1.43, .014, z), AsterArt.AMBER)

static func container(parent: Node3D, size: Vector3, center: Vector3, walkable := true) -> MeshInstance3D:
	var crate := AsterModels.attach(parent, &"turret_cartridge")
	var bounds := crate.get_aabb()
	crate.scale = size / bounds.size
	crate.position = center - bounds.get_center() * crate.scale
	# A cartridge in a worker's hands cannot act as a moving floor.
	if walkable:
		AsterOperatorSurface.equipment(crate, true)
	return crate

func _deck(size: Vector3, center: Vector3) -> void:
	var deck := AsterArt.box(self, size, center, AsterArt.METAL)
	var paint := AsterArt.material(AsterArt.METAL).duplicate() as StandardMaterial3D
	paint.albedo_texture = AsterModels.PAINTED
	paint.albedo_color = Color("#a59a90")
	paint.normal_enabled = true
	paint.normal_texture = AsterModels.PAINTED_NORMAL
	paint.roughness_texture = AsterModels.PAINTED_ROUGHNESS
	paint.uv1_scale = Vector3(size.x, size.z, 1) * .42
	deck.material_override = paint
	var collider := AsterArt.collider(self, size, center, AsterArt.SOLID)
	collider.set_meta(AsterArt.FOOTSTEP_SURFACE, &"metal")

func tick(delta: float, warehouse: AsterSupply) -> void:
	_next_update -= delta
	if _next_update > 0.0:
		return
	_next_update = .25
	var count := ceili(warehouse.fill_fraction() * _stock.size())
	for i in _stock.size():
		_stock[i].visible = i < count
	for i in _braces.size():
		_braces[i].visible = i < warehouse.upgrade_level(AsterSupply.Path.CAPACITY)
