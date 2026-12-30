class_name AsterBulbaKit
extends RefCounted

const KIND := AsterTurretTuning.Type.BULBA
const Path = AsterTurretTuning.BulbaPath
const PORTS_PER_POD := 6
const REST_DEGREES := 19.
const MIN_PITCH := deg_to_rad(45.)
const MAX_PITCH := deg_to_rad(70.)
const AIR_PITCH := deg_to_rad(60.)
const BRANCHES := {
	"pause": Path.SALVO_PAUSE,
	"range": Path.RANGE,
	"ammo": Path.CAPACITY,
	"radius": Path.BLAST_RADIUS,
	"salvo": Path.SALVO_SIZE,
}

var fixed_carriage: MeshInstance3D
var _upgrades: Dictionary[int, Dictionary] = {}
var _cassettes: Array[MeshInstance3D] = []
var _muzzles: Array[Marker3D] = []

func setup(base: Node3D, head: Node3D, carriage: Node3D) -> void:
	var magazine := Node3D.new()
	magazine.name = "Magazine"
	head.add_child(magazine)
	var parents := {"base": base, "head": head, "carriage": carriage, "magazine": magazine}
	for path: int in BRANCHES.values():
		_upgrades[path] = {}
	_cassettes.resize(2)
	for part: StringName in AsterTurretMeshes.bulba_parts():
		if part == &"fixed_base" or part == &"fixed_head":
			continue
		var tokens := String(part).split("_")
		match tokens[0]:
			"fixed":
				var piece := AsterTurretMeshes.attach(parents[tokens[1]], KIND, part)
				if part == &"fixed_carriage":
					fixed_carriage = piece
			"up":
				if not BRANCHES.has(tokens[1]):
					continue
				var path: int = BRANCHES[tokens[1]]
				var piece := AsterTurretMeshes.attach(parents[tokens[3]], KIND, part)
				_upgrades[path][piece] = tokens[2].to_int()
			"rank":
				_cassettes[tokens[2].to_int()] = AsterTurretMeshes.attach(magazine, KIND, part)
	for index in range(2 * PORTS_PER_POD):
		var marker := Marker3D.new()
		marker.name = "muzzle_%d" % index
		marker.position = AsterTurretMeshes.bulba_marker(marker.name)
		carriage.add_child(marker)
		_muzzles.append(marker)

static func port(side: float, cell: int) -> int:
	return 2 * cell + int(side < 0.0)

func muzzle(side: float, cell: int) -> Marker3D:
	return _muzzles[port(side, cell)]

# Raise the trunnions as the rear hatches swing down over the turntable.
# The guide includes clearance for the full 16 mm of axial recoil.
static func pivot(pitch: float) -> Vector3:
	var t := clampf(inverse_lerp(deg_to_rad(REST_DEGREES), MAX_PITCH, pitch), 0., 1.)
	return AsterTurretMeshes.bulba_marker(&"pitch_pivot") + Vector3.UP * (.067 + .209 * t * (2. - t))

# Yaw and pitch move the mouth of each tube. Solve the arc from that
# mouth, including the lateral offset of the selected column.
func launch_pose(head: Vector3, point: Vector3, side: float, cell: int) -> Transform3D:
	var tube := muzzle(side, cell)
	var offset := tube.position + tube.get_parent_node_3d().position
	var tip := head
	var basis := Basis.IDENTITY
	for i in 3:
		var direction := AsterBallistics.rocket_velocity(tip, point).normalized()
		var pitch := asin(direction.y)
		var yaw := Basis(Vector3.UP, atan2(-direction.x, -direction.z))
		basis = yaw * Basis(Vector3.RIGHT, pitch)
		tip = head + yaw * pivot(pitch) + basis * offset
	return Transform3D(basis, tip)

func update_rank(path: int, rank: int) -> void:
	if path == Path.AIR_MISSILES:
		return
	if path == Path.SPECIAL_AMMO:
		for index in range(_cassettes.size()):
			_cassettes[index].visible = index == rank
		return
	var stages := _upgrades[path]
	for piece: MeshInstance3D in stages:
		piece.visible = rank >= stages[piece]
