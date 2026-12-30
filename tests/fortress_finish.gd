extends SceneTree

const Finish := preload("res://scripts/fortress_finish.gd")
const Fort := preload("res://scripts/fortification_tuning.gd")
var failures := 0
var panels := 0
var materials := {}

func _initialize() -> void:
	RenderingServer.render_loop_enabled = false
	_run.call_deferred()

func _check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL ", label)

func _run() -> void:
	var game := preload("res://scenes/outpost.tscn").instantiate() as AsterOutpost
	root.add_child(game)
	current_scene = game
	game.process_mode = Node.PROCESS_MODE_DISABLED
	await physics_frame
	await physics_frame
	var fortress := game.get_node("RedCanyonFortress")
	for part: MeshInstance3D in fortress.find_children("*", "MeshInstance3D", true, false):
		if part.mesh is ArrayMesh:
			_inspect(part)
	for path in ["CentralCourt", "TerraceDecks", "R5/BridgeStructure", "Clinic • Original cut shell"]:
		var part := fortress.get_node(path) as MeshInstance3D
		_check(_has_edges(part), "plate edges on " + path)
	var walls := game.walls.duplicate()
	walls.append(game.core)
	var leaves := 0
	for wall: AsterStructure in walls:
		for part in wall._cladding:
			var start := panels
			_inspect(part)
			_check(panels > start, "coating on " + part.name)
			if wall.is_gate:
				leaves += 1
				_check(_has_edges(part), "sliding leaf " + part.name)
	_check(leaves == 4 and materials.size() == Finish.FINISH.size(), "both gates and full palette")
	var tuning := game.fortification_tuning
	_check(tuning.apply_upgrade(Fort.branch(Fort.Kind.GATE, Fort.Path.ARMOR)), "gate armour")
	_check(tuning.apply_upgrade(Fort.branch(Fort.Kind.WALL, Fort.Path.HP)), "wall strength")
	for wall: AsterStructure in game.walls:
		var expected := (Vector2(0, 1) if wall.is_gate else Vector2(1, 0)) / AsterTuning.MAX_LEVEL
		for part in wall._cladding:
			var grade: Variant = part.get_instance_shader_parameter(&"reinforcement")
			_check(grade is Vector2 and grade.is_equal_approx(expected), "independent upgrade " + part.name)
			_inspect(part, true)
	game.daylight.storm_strength = 1.
	game.dust.history.deposited = .56
	for i in 200:
		game.exposure.tick(game, .025)
	var deck := fortress.get_node("CentralCourt") as MeshInstance3D
	_check(deck.material_overlay == game.exposure.base.material, "storm over permanent finish")
	_inspect(deck, true)
	failures += await preload("res://tests/match_teardown.gd").finish(self,game)
	print("Fortress surfaces=", panels, " finishes=", materials.size(), " failures=", failures)
	quit(int(failures != 0))

func _inspect(part: MeshInstance3D, repeat := false) -> void:
	for i in part.mesh.get_surface_count():
		var base := part.mesh.surface_get_material(i)
		var active := part.get_surface_override_material(i) as ShaderMaterial
		var coated := active != null and active.shader == Finish.COATING
		var original := base != null and base.resource_name.begins_with("Oxide | ")
		_check(coated == original, "preserve material assignment on %s surface %d" % [part.name, i])
		if not coated:
			continue
		var key := active.resource_name
		if materials.has(key):
			_check(materials[key] == active, "shared " + key)
		else:
			materials[key] = active
		if not repeat:
			panels += 1

func _has_edges(part: MeshInstance3D) -> bool:
	for i in part.mesh.get_surface_count():
		if (part.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_CUSTOM0) == 0:
			continue
		var data: PackedByteArray = part.mesh.surface_get_arrays(i)[Mesh.ARRAY_CUSTOM0]
		for offset in range(0, data.size(), 8):
			if data.decode_half(offset) > .05:
				return true
	return false
