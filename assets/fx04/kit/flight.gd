## Display adapter for the operator's existing Round and Casing objects.
## Keep AsterBallistics' world-space root at identity. No random calls.
extends RefCounted

const IDS := [&"rifle", &"sniper", &"launcher", &"lmg", &"shotgun"]
const AMMO := [
	preload("ammo/rifle.glb"), preload("ammo/sniper.glb"), preload("ammo/launcher.glb"),
	preload("ammo/lmg.glb"), preload("ammo/shotgun.glb")
]
const CASES := [
	preload("ammo/lmg_case.glb"), preload("ammo/shotgun_case.glb"),
	preload("ammo/lmg_far.glb"), preload("ammo/shotgun_far.glb")
]
const LENS := [.027, .046, .204, .031, .006]
const RANGE_SQ := [36., 64., 256., 36., 36.]
const LIMIT := 12
const NEAR_CASES := 12
const TO_Y := Basis(Vector3.RIGHT, -PI * .5)
const FLIP := Basis(Vector3.RIGHT, PI)
const MUZZLE_JOIN := 2.4
const PORT_LMG := Vector3(.154, .028, -.056)
const PORT_SHOTGUN := Vector3(.0585, .0506, -.038)

var _body: Array[MultiMesh] = []
var _tails: Array[MultiMesh] = []
var _cases: Array[MultiMesh] = []
var _count := PackedInt32Array([0, 0, 0, 0, 0])
var _trail_count := PackedInt32Array([0, 0])
var _case_count := PackedInt32Array([0, 0, 0, 0])
var _drawn := 0

static func _batch(root: Node3D, label: String, mesh: Mesh, amount: int, colored := false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.mesh = mesh
	mm.instance_count = amount
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = mm
	root.add_child(node)
	return mm

static func _load_model(scene: PackedScene) -> Mesh:
	var model := scene.instantiate()
	var part := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh := part.mesh
	model.free()
	var mat := mesh.surface_get_material(0) as StandardMaterial3D
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = false
	return mesh

func setup(root: Node3D, tracer: Script, max_cases: int) -> void:
	assert(_body.is_empty() and max_cases > 0)
	for i in AMMO.size():
		_body.append(_batch(root, "OperatorRound%d" % i, _load_model(AMMO[i]), LIMIT))
	var taper: Mesh = tracer.build(1.0, .022)
	var needle := BoxMesh.new()
	needle.size = Vector3(.030, .030, 1.)
	needle.material = taper.surface_get_material(0)
	_tails.append(_batch(root, "OperatorTail", taper, LIMIT, true))
	_tails.append(_batch(root, "OperatorNeedle", needle, LIMIT, true))
	for i in CASES.size():
		var capacity := mini(max_cases, NEAR_CASES) if i < 2 else max_cases
		_cases.append(_batch(root, "OperatorBrass%d" % i, _load_model(CASES[i]), capacity))

func begin_projectiles() -> void:
	_count.fill(0)
	_trail_count.fill(0)
	_drawn = 0

## Lip offset is optional, sampled once before motion, never a live Node.
## Reject the shift if a cover check failed. A tail can never cross the lip.
static func visible_tip(nose: Vector3, traveled: float, lip_delta: Vector3) -> Vector3:
	if traveled >= MUZZLE_JOIN or not lip_delta.is_finite():
		return nose
	return nose + lip_delta * (1.0 - smoothstep(0., MUZZLE_JOIN, traveled))

## Body is centred and +Y points to the nose. On a partial first step clip the
## visible length rather than letting the tail emerge from the shoulder stock.
static func body_pose(tip: Vector3, basis: Basis, length: float, body_length: float) -> Transform3D:
	var rotor := (basis * TO_Y).scaled_local(Vector3(1., length / body_length, 1.))
	return Transform3D(rotor, tip + basis.z * (.5 * length))

## Submit only after the parent has reserved ONE of its 256 tracer slots.
## False delegates the same shot to the legacy branch once. No new Round.
func push_projectile(id: StringName, nose: Vector3, direction: Vector3, traveled: float,
		distance_sq: float, color: Color, lip_delta := Vector3.ZERO) -> bool:
	var i := IDS.find(id)
	if i < 0 or _drawn >= LIMIT or traveled <= .001 or distance_sq > float(RANGE_SQ[i]):
		return false
	if not nose.is_finite() or not direction.is_finite() or direction.is_zero_approx():
		return false
	var d := direction.normalized()
	# The installed lip can extend along the bore. Disallow the tail behind it.
	var tip := visible_tip(nose, traveled, lip_delta)
	var seat := nose - d * traveled
	if lip_delta.is_finite():
		seat += lip_delta
	var room := maxf(.00001, (tip - seat).dot(d))
	var length := minf(room, float(LENS[i]))
	var basis := Basis.looking_at(d, Vector3.RIGHT if absf(d.y) >= .98 else Vector3.UP)
	_body[i].set_instance_transform(_count[i], body_pose(tip, basis, length, LENS[i]))
	_count[i] += 1
	_drawn += 1
	# Keep the AP needle, launcher stripe and the warm small-arms tail distinct.
	var track := int(id == &"sniper")
	var extent := 3.64 if track else 2.15 if id == &"launcher" else .6708
	var width := 1.8 if track else 2.1 if id == &"launcher" else .26 if id == &"shotgun" else .70
	var tail := minf(room, extent) - length
	if tail > .00001:
		var frame := basis.scaled_local(Vector3(width, width, tail))
		var at := tip - d * (length + .5 * tail)
		var slot := _trail_count[track]
		_tails[track].set_instance_transform(slot, Transform3D(frame, at))
		_tails[track].set_instance_color(slot, color)
		_trail_count[track] += 1
	return true

func finish_projectiles() -> void:
	for i in _body.size():
		_body[i].visible_instance_count = _count[i]
	for i in _tails.size():
		_tails[i].visible_instance_count = _trail_count[i]

func begin_cases() -> void:
	_case_count.fill(0)

## GLB coordinates. The weapon's model transform already contains its scale.
static func port(id: StringName, model: Transform3D) -> Vector3:
	if id == &"lmg":
		return model * PORT_LMG
	if id == &"shotgun":
		return model * PORT_SHOTGUN
	return Vector3.INF

static func case_visible(id: StringName, age: float) -> bool:
	return id != &"shotgun" or age >= .09

## The launch frame is sampled at the port. The shared physics pose, lifetime,
## sound and support checks remain untouched. Bare cases are oriented mouth first.
static func case_pose(id: StringName, physical: Transform3D, age: float,
		origin := Vector3.INF, eject_direction := Vector3.RIGHT) -> Transform3D:
	if id != &"lmg" and id != &"shotgun":
		return physical
	var result := Transform3D(physical.basis * FLIP, physical.origin)
	if not origin.is_finite() or age >= .18:
		return result
	var delay := .09 if id == &"shotgun" else 0.
	var elapsed := maxf(0., age - delay)
	var side := eject_direction.normalized()
	var takeoff := origin + side * (elapsed * 2.0) + Vector3.UP * (elapsed * 1.3)
	var join := smoothstep(delay, .18, age)
	result.origin = takeoff.lerp(physical.origin, join)
	var axis := Vector3.UP.cross(side).normalized()
	var size := physical.basis.x.length()
	if not axis.is_zero_approx() and size > .00001:
		var frame := Basis(side, axis, side.cross(axis))
		var turn := frame.slerp(result.basis.orthonormalized(), join)
		result.basis = turn.scaled(Vector3.ONE * size)
	return result

## True means consumed. False means pass the same pose to FX-01 Brass.push.
## A quota rejection for one of our cases is consumed, never a second attempt.
func push_case(brass: RefCounted, id: StringName, pose: Transform3D, distance_sq: float,
		resting := false) -> bool:
	if id != &"lmg" and id != &"shotgun":
		return false
	if brass._used >= brass._budget or distance_sq > brass.LIMIT_SQ:
		return true
	var close: bool = not resting and distance_sq < brass.NEAR_SQ and brass._near < mini(brass.MAX_NEAR, NEAR_CASES)
	var i := int(id == &"shotgun") + (0 if close else 2)
	if _case_count[i] >= _cases[i].instance_count:
		return true
	_cases[i].set_instance_transform(_case_count[i], pose)
	_case_count[i] += 1
	brass._used += 1
	brass._near += int(close)
	return true

func finish_cases() -> void:
	for i in _cases.size():
		_cases[i].visible_instance_count = _case_count[i]
