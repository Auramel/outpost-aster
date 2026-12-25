extends RefCounted

# Whole GLBs, indexed from AsterBug.Kind.REAPER. The exporter already maps
# Blender forward to -Z and preserves the ground datum and Creature scale.
const FAMILIES := ["reaper", "burrower", "starbreaker", "thunderwing",
	"leviathan", "stormcaller", "scavenger"]
const DIRECTORY := "res://assets/art/models/anubis"
const Zone = AsterDamage.Zone

# Absolute reach from _look, not half the mesh AABB about its own centre.
# Union of transformed part bounds at all 96 authored frames, rounded out
# with room for interpolation. Egg travel after release belongs to the bomb.
const REACH := [
	Vector3(2.6, 3.7, 3.8), Vector3(3.1, 2.8, 3.3), Vector3(2.6, 5.0, 2.6),
	Vector3(6.0, 4.7, 3.0), Vector3(3.3, 5.5, 10.4), Vector3(3.4, 4.0, 3.4),
	Vector3(.18, .21, .52),
]
# art_source/fauna/anubis/models/*.json, pivots[].zone. Mesh names get
# numeric suffixes on import. The pivot names are stable across instances.
const ZONES := {
	"Creature": "body", "JawL": "body", "JawR": "body", "FeelerL": "body", "FeelerR": "body",
	"ElbowL": "armL", "SickleL": "armL", "ElbowR": "armR", "SickleR": "armR",
	"SpadeL": "digL", "SpadeR": "digR", "SacL": "chargeL", "SacR": "chargeR",
	"ValveL": "coverL", "ValveR": "coverR", "Howitzer": "weapon", "Core": "charge",
	"WingPrimaryL": "wingL", "WingTrailingL": "wingL", "SparPrimaryL": "wingL", "SparTrailingL": "wingL",
	"WingPrimaryR": "wingR", "WingTrailingR": "wingR", "SparPrimaryR": "wingR", "SparTrailingR": "wingR",
	"Maw": "mouth", "Palp": "repair",
}

static var _scenes: Dictionary[int, PackedScene] = {}
static var _outside: Dictionary[Material, StandardMaterial3D] = {}
static var _flight: AnimationLibrary

var _slot: int
var _player: AnimationPlayer
var _period: float
var _pivots: Dictionary[String, Node3D] = {}
var _keys: Dictionary[AsterBug.Organ, String] = {}
var _eggs: Dictionary[int, AsterBug.Organ] = {}
var _shells: Array[MeshInstance3D] = []

func build(bug: AsterBug) -> void:
	_slot = int(bug.kind) - 9
	var family: String = FAMILIES[_slot]
	if not _scenes.has(_slot):
		_scenes[_slot] = load(DIRECTORY.path_join(family + ".glb")) as PackedScene
	var model := _scenes[_slot].instantiate() as Node3D
	bug._look.add_child(model)
	var groups := {}
	for visual: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var pivot := visual.get_parent_node_3d()
		var key := String(pivot.name)
		_pivots[key] = pivot
		var mesh := visual.mesh
		if not AsterBug._surfaces.has(mesh):
			AsterBug._surfaces[mesh] = AsterBug._direct_surface(mesh)
		var piece := AsterBug.DirectPart.new()
		piece.visual = visual
		piece.surface = AsterBug._surfaces[mesh]
		piece.box = mesh.get_aabb()
		bug._parts.append(piece)
		if key == "Creature":
			bug._shell = visual
		if key == "Creature" or key.begins_with("Band"):
			_attach_shell(bug, visual)
		var zone := _zone_name(key)
		if zone == "body":
			continue # AsterBug.hit_zone resolves the armoured hull at contact.
		if not groups.has(zone):
			var visuals: Array[MeshInstance3D] = []
			groups[zone] = visuals
		groups[zone].append(visual)
	for zone: String in groups:
		var region := _region(zone)
		if region == Zone.LEG:
			bug._legs.append(_pivots[zone])
		bug._register_organ(region, _initial_hp(region, bug._balance), groups[zone])
		var organ := bug._organs[-1]
		_keys[organ] = zone
		if zone.begins_with("egg"):
			_eggs[zone.substr(3).to_int()] = organ
	_player = model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	if family == "thunderwing":
		_use_attached_eggs(family)
	_period = _player.get_animation(family).length
	_player.play(family)
	_player.pause()
	pose(0.0)

static func _zone_name(key: String) -> String:
	if key.begins_with("Egg"):
		return key.to_lower()
	if key.begins_with("Tooth"):
		return "mouth"
	if key.begins_with("Band"):
		return "body"
	if key.begins_with("Rib"):
		return "Fan" + key.substr(3)
	return ZONES.get(key, key) # Fore/Mid/Hind and Fan pivots are their own zones.

static func _region(zone: String) -> int:
	if zone.begins_with("wing") or zone.begins_with("Fan"):
		return Zone.WING
	if zone.begins_with("egg") or zone.begins_with("charge"):
		return Zone.SAC
	match zone:
		"weapon": return Zone.QUILL
		"mouth": return Zone.HEAD
		"coverL", "coverR": return Zone.BACK
		"armL", "armR", "digL", "digR", "repair": return Zone.GRIP
		_: return Zone.LEG

static func _initial_hp(region: int, balance: AsterBalance) -> float:
	match region:
		Zone.WING: return balance.wing_hp
		Zone.SAC: return balance.sac_hp
		Zone.GRIP: return balance.grip_hp
		Zone.QUILL: return balance.quill_organ_hp
		Zone.LEG: return balance.leg_hp
		_: return balance.ground_hp

func _attach_shell(bug: AsterBug, visual: MeshInstance3D) -> void:
	# Leave the GLB and all mirrored parts untouched. A near camera may
	# enter a shell, while a distant one only needs the outward faces.
	var finish := visual.mesh.surface_get_material(0) as StandardMaterial3D
	if finish != null:
		if not _outside.has(finish):
			var front := finish.duplicate() as StandardMaterial3D
			front.cull_mode = BaseMaterial3D.CULL_BACK
			_outside[finish] = front
		visual.set_surface_override_material(0, _outside[finish])
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	bug._shell_parts.append(visual)
	_shells.append(visual)

func apply_shell_finish(close: bool) -> void:
	for shell in _shells:
		shell.material_override = shell.mesh.surface_get_material(0) if close else null

func _use_attached_eggs(family: String) -> void:
	# The inspection clip drops and shrinks each egg. In combat only an
	# actual release or a hit removes one. Share a copy without those tracks.
	if _flight == null:
		var flight := _player.get_animation(family).duplicate() as Animation
		for i in range(flight.get_track_count() - 1, -1, -1):
			var path := flight.track_get_path(i)
			var joint := String(path.get_name(path.get_name_count() - 1))
			if joint.begins_with("Egg"):
				flight.remove_track(i)
		_flight = AnimationLibrary.new()
		_flight.add_animation(family, flight)
	_player.remove_animation_library(&"")
	_player.add_animation_library(&"", _flight)

func pose(seconds: float) -> void:
	_player.seek(fposmod(seconds, _period), true)

func organ_key(organ: AsterBug.Organ) -> String:
	return _keys.get(organ, "body")

func disable(organ: AsterBug.Organ) -> void:
	for visual in organ.visuals:
		visual.hide()

func egg_mesh(index: int) -> Mesh:
	if not _eggs.has(index):
		return null
	return _eggs[index].visuals[0].mesh

func drop_egg(index: int) -> Vector3:
	if not _eggs.has(index):
		return Vector3.INF
	var egg := _eggs[index]
	if egg.hp <= 0.0 or not egg.visuals[0].visible:
		return Vector3.INF
	var point := egg.visuals[0].global_position
	disable(egg)
	return point

func socket(key: String) -> Vector3:
	return _pivots[key].global_position if _pivots.has(key) else Vector3.INF

func extent() -> Vector3:
	return REACH[_slot]
