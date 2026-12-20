## Small near budget, cheap distant meshes. Feed from existing simulation.
## Presentation only. No rigid bodies, collision queries or audio dispatch.
extends RefCounted
const MODELS := [
	preload("brass/rifle.glb"), preload("brass/heavy.glb"),
	preload("brass/rifle_far.glb"), preload("brass/heavy_far.glb")
]
const MAX_NEAR := 12
const NEAR_SQ := 5.5 * 5.5
const LIMIT_SQ := 22.0 * 22.0
const REST_RADIUS := [0.019, 0.0235]
const WORLD_SCALE := [.68, 1.0]
var _batches: Array[MultiMesh] = []
var _counts := PackedInt32Array([0,0,0,0])
var _budget := 0
var _used := 0
var _near := 0

static func rest_height(heavy: bool) -> float:
	var i := int(heavy)
	return REST_RADIUS[i] * WORLD_SCALE[i]

static func patinated_mesh(scene: PackedScene) -> Mesh:
	var model := scene.instantiate()
	var child := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh := child.mesh
	model.free()
	# Godot 4.7 may import the GLB with COLOR_0 present but disabled on
	# the shared PBR material. The supplied patina is already linear.
	var material := mesh.surface_get_material(0) as StandardMaterial3D
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = false
	return mesh

func setup(root: Node3D, visual_budget: int) -> void:
	assert(visual_budget > 0 and _batches.is_empty())
	_budget = visual_budget
	for k in MODELS.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = patinated_mesh(MODELS[k])
		mm.instance_count = mini(_budget, MAX_NEAR) if k < 2 else _budget
		mm.visible_instance_count = 0
		var node := MultiMeshInstance3D.new()
		node.name = "BrassBatch%d" % k
		node.multimesh = mm
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(node)
		_batches.append(mm)

## Pass world poses in the batch root's space. As in AsterBallistics the root
## is identity. Feed player first, then visible wall, then settled leftovers.
func begin(occupied := 0) -> void:
	# Other weapons keep their original MultiMesh inside the same draw limit.
	_used = clampi(occupied, 0, _budget)
	_near = 0
	_counts.fill(0)

## Pose already includes the size (.68/1) and the existing fade.
func push(pose: Transform3D, heavy: bool, distance_sq: float, resting := false) -> bool:
	if _used >= _budget or distance_sq > LIMIT_SQ:
		return false
	var lod0 := not resting and distance_sq < NEAR_SQ and _near < MAX_NEAR
	var k := int(heavy) + (0 if lod0 else 2)
	_batches[k].set_instance_transform(_counts[k], pose)
	_counts[k] += 1
	_used += 1
	_near += int(lod0)
	return true

func finish() -> void:
	for i in _batches.size():
		_batches[i].visible_instance_count = _counts[i]

## Optional eye candy. Store inert transforms only, with no simulation or audio.
## Submit only after the active cases. Never exceeds the same render budget.
## Confirm support in game before remember(). Forget any removable parent.
const DEPOSITS := 32
const REST_LIFE := 19.0
const REST_SQ := 12.0 * 12.0
var _rest: Array[Transform3D] = []
var _wall := PackedByteArray()
var _styles: Array[StringName] = []
var _supports: Array[StaticBody3D] = []
var _expiry := PackedFloat64Array()
var _cursor := 0

func remember(pose: Transform3D, heavy: bool, game_time: float, support: StaticBody3D,
		style: StringName = &"") -> void:
	if _rest.size() < DEPOSITS:
		_supports.append(support)
		_rest.append(pose)
		_wall.append(int(heavy))
		_styles.append(style)
		_expiry.append(game_time + REST_LIFE)
	else:
		_supports[_cursor] = support
		_rest[_cursor] = pose
		_wall[_cursor] = int(heavy)
		_styles[_cursor] = style
		_expiry[_cursor] = game_time + REST_LIFE
	_cursor = (_cursor + 1) % DEPOSITS

func submit_rest(eye: Vector3, game_time: float, adapter: RefCounted = null) -> void:
	if _used >= _budget:
		return
	for age in _rest.size():
		var i := posmod(_cursor - age - 1, _rest.size())
		var life := _expiry[i] - game_time
		if life <= 0.0:
			continue
		# Wall sections disable their static collision when they collapse.
		var support := _supports[i]
		if not is_instance_valid(support) or support.collision_layer == 0:
			_expiry[i] = 0.0
			_styles[i] = &""
			continue
		var pose := _rest[i]
		var distance_sq := pose.origin.distance_squared_to(eye)
		if distance_sq > REST_SQ:
			continue
		var fade := smoothstep(0.0, .60, life) * (1.0 - smoothstep(100.0, REST_SQ, distance_sq))
		if fade <= .001:
			continue
		pose.basis = pose.basis.scaled(Vector3.ONE * fade)
		if adapter == null or _styles[i] == &"" or not adapter.push_case(self, _styles[i], pose, distance_sq, true):
			push(pose, bool(_wall[i]), distance_sq, true)
		if _used == _budget:
			break

func clear_rest() -> void:
	_supports.clear()
	_rest.clear()
	_expiry.clear()
	_wall.clear()
	_styles.clear()
	_cursor = 0
