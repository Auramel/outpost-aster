## Draw-only adapter. No new bullets, hit queries, per-shot nodes or audio.
## A successful push_projectile REPLACES one regular tracer on the same Round.
extends RefCounted

const T2 := preload("brass/t2_projectile.glb")
const T3 := preload("brass/t3_projectile.glb")
const CASE := preload("brass/t3.glb")
const CASE_FAR := preload("brass/t3_far.glb")
const CASE_RADIUS := .023
const CLOSE_SQ := 8.0 * 8.0
const CLOSE_LIMIT := 8
const CASE_NEAR_SQ := 5.5 * 5.5
const CASE_END_SQ := 22.0 * 22.0
const JOIN_RANGE := 6.0

var _tips: Array[MultiMesh] = []
var _cases: Array[MultiMesh] = []
var _round_counts := PackedInt32Array([0, 0])
var _case_counts := PackedInt32Array([0, 0])
var _quota := 0
var _near := 0

## Use the same identity root and lengths as AsterBallistics. Build at setup only.
func setup(root: Node3D, tracer: Script, max_cases: int, max_near: int,
		gauss_length: float, turret_length: float) -> void:
	assert(_tips.is_empty() and _cases.is_empty() and max_cases >= max_near and max_near > 0)
	_tips.append(_batch(root, _detailed(T2, tracer, gauss_length, .030), CLOSE_LIMIT, true, "T2Dart"))
	_tips.append(_batch(root, _detailed(T3, tracer, turret_length, .022), CLOSE_LIMIT, true, "T3Slug"))
	_cases.append(_batch(root, _patina(CASE), max_near, false, "T3Brass"))
	_cases.append(_batch(root, _patina(CASE_FAR), max_cases, false, "T3BrassFar"))

func begin_projectiles() -> void:
	_round_counts.fill(0)

## Render only. Feed the clipped _tracer_pose() and the immutable offset
## (visible muzzle at launch - physical origin). Both endpoints converge on
## the true line within 6 m. Do not retain a pose after impact or use it for hits.
static func align_t3(pose: Transform3D, muzzle_delta: Vector3,
		traveled: float, mesh_length: float) -> Transform3D:
	var size := pose.basis.get_scale()
	var tail_at := maxf(0.0, traveled - mesh_length * size.z)
	if tail_at >= JOIN_RANGE or muzzle_delta.is_zero_approx() or not muzzle_delta.is_finite():
		return pose
	var head := pose * (Vector3.FORWARD * (.5 * mesh_length))
	var tail := pose * (Vector3.BACK * (.5 * mesh_length))
	head += muzzle_delta * (1.0 - smoothstep(0.0, JOIN_RANGE, traveled))
	tail += muzzle_delta * (1.0 - smoothstep(0.0, JOIN_RANGE, tail_at))
	var axis := (head - tail).normalized()
	if axis.is_zero_approx():
		return pose
	size.z = head.distance_to(tail) / mesh_length
	var basis := Basis.looking_at(axis, Vector3.RIGHT if absf(axis.y) >= .98 else Vector3.UP)
	return Transform3D(basis.scaled_local(size), (head + tail) * .5)

## Skip zero travel in the caller, before calculating pose. Use _tracer_pose().
## If false, submit the same shot once to the usual tapered batch.
func push_projectile(gauss: bool, pose: Transform3D, color: Color, distance_sq: float) -> bool:
	if distance_sq > CLOSE_SQ or _round_counts[0] + _round_counts[1] >= CLOSE_LIMIT:
		return false
	var i := 0 if gauss else 1
	_tips[i].set_instance_transform(_round_counts[i], pose)
	_tips[i].set_instance_color(_round_counts[i], color)
	_round_counts[i] += 1
	return true

func finish_projectiles() -> void:
	for i in 2:
		_tips[i].visible_instance_count = _round_counts[i]

## Count visible active T3 cases in the legacy loop. Include that count in
## FX01 Brass.begin(legacy + reserved), then submit operator and T1 first.
func begin_cases(reserved: int, near_remaining: int) -> void:
	_case_counts.fill(0)
	_quota = clampi(reserved, 0, _cases[1].instance_count)
	_near = clampi(near_remaining, 0, _cases[0].instance_count)

func push_case(pose: Transform3D, distance_sq: float) -> bool:
	if distance_sq > CASE_END_SQ or _case_counts[0] + _case_counts[1] >= _quota:
		return false
	var i := 0 if distance_sq < CASE_NEAR_SQ and _case_counts[0] < _near else 1
	_cases[i].set_instance_transform(_case_counts[i], pose)
	_case_counts[i] += 1
	return true

func finish_cases() -> void:
	for i in 2:
		_cases[i].visible_instance_count = _case_counts[i]

static func _batch(root: Node3D, mesh: Mesh, count: int, colored: bool, label: String) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colored
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.multimesh = mm
	root.add_child(node)
	return mm

static func _patina(scene: PackedScene) -> Mesh:
	var model := scene.instantiate()
	var child := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh := child.mesh
	model.free()
	# As in FX01, make linear COLOR_0 explicit for 4.7 importers.
	var material := mesh.surface_get_material(0) as StandardMaterial3D
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = false
	return mesh

## Preserve the exact [-length/2, +length/2] endpoints of the game's tracer.
## The GLB points along local +Y. Rotate it to -Z and place its tip at the
## leading edge. Weld the tail into the same opaque, colorized draw.
static func _detailed(scene: PackedScene, tracer: Script, length: float, diameter: float) -> ArrayMesh:
	var tip := _patina(scene)
	var nose := tip.get_aabb().end.y
	var body := tip.get_aabb().size.y
	assert(length > body)
	var trail: ArrayMesh = tracer.build(length - body, diameter)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(trail.surface_get_material(0))
	var tip_pose := Transform3D(Basis(Vector3.RIGHT, -PI * .5), Vector3.FORWARD * (.5 * length - nose))
	_append(st, tip, tip_pose)
	_append(st, trail, Transform3D(Basis.IDENTITY, Vector3.BACK * (.5 * body)))
	st.index()
	return st.commit()

static func _append(st: SurfaceTool, mesh: Mesh, pose: Transform3D) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for vertex in ids:
		st.set_color(colors[vertex])
		st.add_vertex(pose * positions[vertex])
